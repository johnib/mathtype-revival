// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import EditorUI

// #220: View > Show All and View > Show Nesting.

@MainActor
private func settings(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func viewMenuHasShowAllAndShowNestingAfterZoom() throws {
    let view = try #require(MainMenu.make().item(withTitle: "View")?.submenu)
    let titles = view.items.map(\.title)
    #expect(Array(titles.prefix(3)) == ["Zoom", "Show All", "Show Nesting"])
    let all = try #require(view.item(withTitle: "Show All")), nesting = try #require(view.item(withTitle: "Show Nesting"))
    #expect(all.keyEquivalent == "y" && all.keyEquivalentModifierMask == [.command, .shift])
    #expect(nesting.keyEquivalent == "n" && nesting.keyEquivalentModifierMask == [.command, .shift])
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func showModesToggleTheViewAndAreKept() throws {
    let s = settings()
    let c = EditorWindowController(settings: s)
    let menu = MainMenu.make()
    let view = try #require(menu.item(withTitle: "View")?.submenu)
    let all = try #require(view.item(withTitle: "Show All")), nesting = try #require(view.item(withTitle: "Show Nesting"))
    #expect(!c.equationView.showAll && !c.equationView.showNesting)
    _ = c.validateMenuItem(all)
    #expect(all.state == .off)
    c.toggleShowAll(all)
    c.toggleShowNesting(nesting)
    #expect(c.equationView.showAll && c.equationView.showNesting)
    _ = c.validateMenuItem(all)
    _ = c.validateMenuItem(nesting)
    #expect(all.state == .on && nesting.state == .on)
    // The next window starts with them.
    let next = EditorWindowController(settings: EditorSettings(defaults: s.defaults))
    #expect(next.equationView.showAll && next.equationView.showNesting)
    c.toggleShowAll(all)
    #expect(!c.equationView.showAll)
}

@Test(.noVisibleWindows, .ownDefaults) func workspaceFromAnOlderVersionKeepsTheDefaults() throws {
    let old = Data(#"{"parts":["smallBar"],"toolbar":false,"ruler":true}"#.utf8)
    let w = try JSONDecoder().decode(EditorSettings.Workspace.self, from: old)
    #expect(!w.toolbar && w.ruler && w.parts == [.smallBar])
    #expect(!w.showAll && !w.showNesting)
}
