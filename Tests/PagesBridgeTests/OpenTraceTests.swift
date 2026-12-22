// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import Diagnostics
@testable import PagesBridge

// #319: the open's trace: its source, its mode, a refusal's reason, the Pages version and
// variant, and its end when the editor window is key. Only closed tokens, numbers and flags.

/// One open, as the app traces it, recorded by a sink.
private func trace(_ body: (Span) -> Void) -> SpanRecord? {
    let sink = SpanLog()
    Flow.$sinkOverride.withValue(sink) { body(Flow.begin(.open)) }
    return sink.all.first { $0.name == SpanName.open.rawValue }
}

@Test(arguments: [OpenSource.hotKey, .statusMenu, .reopen, .launchHook])
func anOpenRecordsItsSource(source: OpenSource) throws {
    let r = try #require(trace { open in
        open.setOpen(source: source, appActive: false)
        open.set(.openMode, .token(OpenMode.new))
        open.endOpen(keysReplayed: 0)
    })
    #expect(r.attributes[.openSource] == .token(source))
    #expect(r.attributes[.appActive] == .bool(false))
    #expect(r.outcome == .ok)
}

@Test(arguments: OpenMode.allCases)
func anOpenRecordsItsMode(mode: OpenMode) throws {
    let r = try #require(trace { open in
        open.setOpen(source: .hotKey, appActive: true)
        open.set(.openMode, .token(mode))
        open.endOpen(keysReplayed: 3)
    })
    #expect(r.attributes[.openMode] == .token(mode))
    #expect(r.attributes[.openKeysReplayed] == .int(3))
}

@Test(arguments: OpenRefusedReason.allCases)
func aRefusedOpenRecordsItsReason(reason: OpenRefusedReason) throws {
    let r = try #require(trace { $0.refuseOpen(reason) })
    #expect(r.outcome == .refused)
    #expect(r.attributes[.openRefusedReason] == .token(reason))
}

/// The keys typed during the open: a capped count, never the keys.
@Test func keysReplayedIsACappedCount() throws {
    let r = try #require(trace { $0.endOpen(keysReplayed: 500) })
    #expect(r.attributes[.openKeysReplayed] == .int(50))
}

/// The span's duration is the time the app logs as "editor key after" (#319): both are read
/// at the key window. The thread can be preempted between the two reads (#402): the order of
/// the reads is checked, not a 1 ms window.
@Test func theOpenSpanLastsUntilTheEditorIsKey() throws {
    var logged: Duration = .zero
    var afterEnd: Duration = .zero
    let r = try #require(trace { open in
        Thread.sleep(forTimeInterval: 0.03)
        logged = open.elapsed
        Thread.sleep(forTimeInterval: 0.01) // a preemption between the log and the end
        open.endOpen(keysReplayed: 0)
        afterEnd = open.elapsed
    })
    #expect(logged >= .milliseconds(30))
    #expect(logged <= r.duration)
    #expect(r.duration <= afterEnd)
}

/// A set after the end is not recorded.
@Test func anAttributeAfterTheEndIsIgnored() throws {
    let sink = SpanLog()
    let open = Flow.$sinkOverride.withValue(sink) { Flow.begin(.open) }
    open.end()
    open.set(.openMode, .token(OpenMode.new))
    #expect(sink.all.first?.attributes.isEmpty == true)
    #expect(open.currentAttributes.isEmpty)
}

/// The Pages version is numbers only, from the app's Info.plist; the variant from its name.
@Test func pagesVersionAndVariant() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "Pages Creator Studio-\(UUID().uuidString).app")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir.appending(path: "Contents"), withIntermediateDirectories: true)
    let plist: [String: Any] = ["CFBundleShortVersionString": "16.0", "CFBundleIdentifier": "com.apple.Pages"]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        .write(to: dir.appending(path: "Contents/Info.plist"))
    #expect(Pages.version(at: dir) == AppVersion(major: 16, minor: 0, patch: 0))
    #expect(Pages.variant(at: dir) == .creatorStudio)
    #expect(Pages.variant(at: URL(fileURLWithPath: "/Applications/Pages.app")) == .pages)
    #expect(Pages.version(at: nil) == nil)
}

/// The document name read is a child span with its duration only: no attribute at all.
@Test func theDocumentNameSpanHasNoAttributes() throws {
    let sink = SpanLog()
    Flow.$sinkOverride.withValue(sink) {
        let open = Flow.begin(.open)
        open.child(.documentName).end()
        open.end()
    }
    let name = try #require(sink.all.first { $0.name == SpanName.documentName.rawValue })
    #expect(name.attributes.isEmpty)
}
