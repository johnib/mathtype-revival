// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import Diagnostics
@testable import EditorUI

// #322: editor feature use: picks counted per palette (catalogue IDs only), shortcuts and
// undos as counts, exports by format, and which preference changed (a value only for on/off
// switches). Never an item name, the order of picks, or a dialog's text.

/// Keeps what it is given.
private final class Spy: TelemetrySink, @unchecked Sendable {
    private let lock = NSLock()
    private var events: [TelemetryRecord] = []
    var isEnabled: Bool { true }
    func deliver(_ records: [TelemetryRecord]) { lock.withLock { events += records } }
    func record(_ span: SpanRecord) {}
    var all: [TelemetryRecord] { lock.withLock { events } }
}

@Suite(.noVisibleWindows, .ownDefaults) struct FeatureUseTests {}

extension FeatureUseTests {

@Test func onlyTheCataloguesPaletteIDsCanBeCounted() {
    let ids = (PaletteCatalog.symbolPalettes + PaletteCatalog.templatePalettes).map(\.id) + ["small_bar", "tabbed_bar"]
    for id in ids { #expect(TelemetryAttribute.palettePicks(for: id) != nil, "\(id) has no picks attribute") }
    let picks = TelemetryAttribute.allCases.filter(\.isPalettePicks)
    #expect(Set(picks.map { String($0.rawValue.dropFirst(TelemetryAttribute.palettePicksPrefix.count)) }) == Set(ids))
    #expect(TelemetryAttribute.palettePicks(for: "x+y") == nil)
    // Only picks attributes count as picks.
    let usage = EditorUsage(openedAt: Date())
    usage.pick(.editorOutcome)
    #expect(usage.closedAttributes(.commit)[.editorOutcome] == .token(EditorOutcome.commit))
}

@Test func freeTextDialogsNeverSendAValue() {
    for key in [PrefsKey.functionsRecognized, .customizeKeyboard, .defineStyles, .zoom] {
        #expect(FeatureUse.attributes(key, value: true) == [.prefsKey: .token(key)], "\(key)")
    }
    #expect(FeatureUse.attributes(.fastInsert, value: true) == [.prefsKey: .token(PrefsKey.fastInsert), .prefsValue: .bool(true)])
}

/// Counts only: the same picks in another order give the same event, and no item name.
@Test func theClosedEventHasNoItemNamesAndNoOrder() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let a = EditorUsage(openedAt: start), b = EditorUsage(openedAt: start)
    let greek = TelemetryAttribute.palettePicks(for: "greekLower")!, fences = TelemetryAttribute.palettePicks(for: "fences")!
    for p in [greek, fences, greek] { a.pick(p) }
    for p in [fences, greek, greek] { b.pick(p) }
    a.shortcut(); b.shortcut(); a.undo(); b.undo()
    let end = start.addingTimeInterval(42)
    let attrs = a.closedAttributes(.commit, now: end)
    #expect(attrs == b.closedAttributes(.commit, now: end))
    #expect(attrs[greek] == .int(2))
    #expect(attrs[fences] == .int(1))
    #expect(attrs[.editorOpenSeconds] == .token(SecondsBucket.under60))
    #expect(attrs[.editorShortcutCount] == .int(1))
    #expect(attrs[.editorUndoCount] == .int(1))
    let names = PaletteCatalog.allItems.map(\.name)
    let text = attrs.values.map { "\($0)" }.joined()
    #expect(!names.contains { !$0.isEmpty && text.contains($0) })
    for (k, v) in attrs where k.isPalettePicks { guard case .int = v else { Issue.record("\(k) is not a count"); continue } }
}

@Test func countsAreCappedAt50() {
    let u = EditorUsage(openedAt: Date())
    for _ in 0..<80 { u.shortcut(); u.pick(TelemetryAttribute.palettePicks(for: "sums")!) }
    let a = u.closedAttributes(.noCommit)
    #expect(a[.editorShortcutCount] == .int(50))
    #expect(a[TelemetryAttribute.palettePicks(for: "sums")!] == .int(50))
}

/// The whole path: toolbar picks and a key in a window, then its close.
@MainActor
@Test func anEditorWindowReportsItsUseWhenItCloses() throws {
    let sink = Spy()
    try Telemetry.$sinkOverride.withValue(sink) {
        let c = EditorWindowController(host: StandaloneHost(), settings: EditorSettings(defaults: testDefaults(#function)))
        c.showWindow(nil)
        let toolbar = try #require(c.paletteToolbar)
        toolbar.barCells[0].pick() // the small bar
        toolbar.barCells[1].pick()
        c.copyAsLaTeX(nil)
        c.closeWithoutCommit()
    }
    Telemetry.flush()
    let closed = try #require(sink.all.first { $0.event == .editorClosed })
    #expect(closed.attributes[.editorOutcome] == .token(EditorOutcome.standalone))
    #expect(closed.attributes[TelemetryAttribute.palettePicks(for: "small_bar")!] == .int(2))
    #expect(sink.all.contains { $0.event == .exportCopied && $0.attributes[.exportFormat] == .token(ExportFormat.latex) })
}

@MainActor
@Test func outcomesFollowTheHostAndThePicture() {
    #expect(EditorWindowController.outcome(standalone: true, commits: true, picture: .empty) == .standalone)
    #expect(EditorWindowController.outcome(standalone: false, commits: false, picture: .empty) == .noCommit)
    #expect(EditorWindowController.outcome(standalone: false, commits: true, picture: .empty) == .emptyRemove)
}

}
