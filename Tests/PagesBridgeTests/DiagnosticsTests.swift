// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import Diagnostics
import PagesBridge

/// #309: the front app goes into the log as pages, self or other, never as a bundle ID.
@Test func theFrontAppIsLoggedAsATokenNotItsBundleID() {
    #expect(FrontApp.of(bundleID: Pages.bundleID, pages: Pages.bundleID, me: "dev.example.me") == .pages)
    #expect(FrontApp.of(bundleID: "dev.example.me", pages: Pages.bundleID, me: "dev.example.me") == .`self`)
    #expect(FrontApp.of(bundleID: "com.apple.Safari", pages: Pages.bundleID, me: "dev.example.me") == .other)
    #expect(FrontApp.of(bundleID: nil, pages: Pages.bundleID, me: "dev.example.me") == .none)

    let lines = Lines()
    let marker = "diag-test-\(UUID().uuidString)"
    Diag.$observer.withValue({ _, _, line in lines.append(line) }) {
        Diag.log(.hotkey, .notice, marker,
                 fields: ["front": .token(FrontApp.of(bundleID: "com.apple.Safari", pages: Pages.bundleID))])
    }
    let mine = lines.all.filter { $0.hasPrefix(marker) }
    #expect(mine == ["\(marker) front=other"])
    #expect(!mine.joined().contains("com.apple.Safari"))
}

/// Fields are typed: numbers, flags and our tokens, as `key=value` after the message.
@Test func fieldsAreRenderedAfterTheMessage() {
    #expect(Diag.render("commit", fields: [:]) == "commit")
    #expect(Diag.render("commit", fields: ["ms": .int(42), "ok": .bool(true), "ratio": .double(0.5),
                                           "front": .token(FrontApp.pages)])
            == "commit ms=42 ok=true ratio=0.5 front=pages")
}

/// An app opened from Finder or by Homebrew has no one reading stderr: a copy only for a
/// terminal, or when the `MTRLogToStderr` default asks for it.
@Test func stderrGetsACopyOnlyForATerminalOrWhenAsked() {
    #expect(Diag.writesToStderr(isTTY: true, asked: false))
    #expect(Diag.writesToStderr(isTTY: false, asked: true))
    #expect(!Diag.writesToStderr(isTTY: false, asked: false))
}

@Test func theLogHasTheCategoriesOfThePlan() {
    #expect(Diag.Category.allCases.map(\.rawValue)
            == ["app", "hotkey", "open", "commit", "native", "keyhold", "ax", "baseline", "editor",
                "diagnostics", "telemetry"])
    #expect(!Diag.subsystem.isEmpty)
}

final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func append(_ l: String) { lock.withLock { lines.append(l) } }
    var all: [String] { lock.withLock { lines } }
}
