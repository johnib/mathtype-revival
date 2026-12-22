// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

// #354: MathType's keyboard route to the toolbar (M5 p.35, TB7; reference section 5, "Toolbar
// focus"). Cmd+F5..F9 put the keyboard in a toolbar part, Cmd+F10 then n brings tab n to the
// front, arrows move, Return inserts, Esc goes back to the equation.

private var cmdF5: NSEvent { Keys.function(KeyCodes.f5, .command) }
private var cmdF6: NSEvent { Keys.function(KeyCodes.f6, .command) }
private var cmdF7: NSEvent { Keys.function(KeyCodes.f7, .command) }
private var cmdF8: NSEvent { Keys.function(KeyCodes.f8, .command) }
private var cmdF9: NSEvent { Keys.function(KeyCodes.f9, .command) }
private var cmdF10: NSEvent { Keys.function(KeyCodes.f10, .command) }
private var returnKey: NSEvent { Keys.event(code: KeyCodes.returnKey, [], chars: "\r", ignoring: "\r") }
private var right: NSEvent { Keys.arrow(KeyCodes.rightArrow) }
private var left: NSEvent { Keys.arrow(KeyCodes.leftArrow) }
private var down: NSEvent { Keys.arrow(KeyCodes.downArrow) }
private var up: NSEvent { Keys.arrow(KeyCodes.upArrow) }

/// Sends keys as the window does: key equivalents through the views, then keyDown to the
/// first responder.
@MainActor
private func send(_ c: EditorWindowController, _ events: NSEvent...) {
    for e in events {
        if c.window!.contentView!.performKeyEquivalent(with: e) { continue }
        c.window!.firstResponder?.keyDown(with: e)
    }
}

/// An editor with settings of its own (a tab choice is kept in the settings), off the screen.
@MainActor
private func editor(_ name: String = #function) throws -> (EditorWindowController, PaletteToolbarView) {
    let c = EditorWindowController(settings: EditorSettings(defaults: testDefaults(name)))
    c.window?.makeFirstResponder(c.equationView)
    return (c, try #require(c.paletteToolbar))
}

@MainActor
private func text(_ c: EditorWindowController) -> String? { c.equationView.accessibilityValue() as? String }

@Suite(.noVisibleWindows, .ownDefaults) struct ToolbarFocusTests {}

extension ToolbarFocusTests {

@MainActor
@Test func cmdF5FocusesTheSymbolPalettesAndReturnOpensAndInserts() throws {
    let (c, t) = try editor()
    send(c, cmdF5)
    #expect(c.window?.firstResponder === t)
    #expect(t.keyboardFocus == .init(part: .symbolPalettes, index: 0))
    send(c, right)
    #expect(t.keyboardFocus == .init(part: .symbolPalettes, index: 1))
    send(c, returnKey) // opens the palette under the focus
    let popup = try #require(t.openPopup)
    #expect(popup.palette == PaletteCatalog.symbolPalettes[1])
    #expect(popup.focusedIndex == 0)
    send(c, right, returnKey)
    #expect(t.openPopup == nil)
    // The same equation as a click on that cell.
    let (clicked, clickedToolbar) = try editor()
    clickedToolbar.onPick?(PaletteCatalog.symbolPalettes[1].items[1])
    #expect(text(c) == text(clicked))
    #expect(text(c)?.isEmpty == false)
    #expect(c.window?.firstResponder === c.equationView)
    #expect(t.keyboardFocus == nil)
}

@MainActor
@Test func popupArrowsMoveByRowsAndEscapeGoesBackToTheButton() throws {
    let (c, t) = try editor()
    send(c, cmdF6, returnKey)
    let popup = try #require(t.openPopup)
    let columns = PaletteCatalog.templatePalettes[0].columns
    send(c, down)
    #expect(popup.focusedIndex == columns)
    send(c, up, left) // left from the first cell stays there
    #expect(popup.focusedIndex == 0)
    send(c, Keys.escape())
    #expect(t.openPopup == nil)
    #expect(c.window?.firstResponder === t)
    #expect(t.keyboardFocus == .init(part: .templatePalettes, index: 0))
    send(c, Keys.escape())
    #expect(c.window?.firstResponder === c.equationView)
    #expect(t.keyboardFocus == nil)
    #expect(text(c) == "")
}

@MainActor
@Test func cmdF7SmallBarReturnInsertsTheFocusedCell() throws {
    let (c, t) = try editor()
    send(c, cmdF7, right, right)
    #expect(t.keyboardFocus == .init(part: .smallBar, index: 2))
    send(c, returnKey)
    #expect(text(c) == "∞") // small bar: π θ ∞ …
    #expect(c.window?.firstResponder === c.equationView)
}

@MainActor
@Test func arrowsWrapInAPartAndUpDownChangeThePart() throws {
    let (c, t) = try editor()
    send(c, cmdF7, left)
    #expect(t.keyboardFocus == .init(part: .smallBar, index: PaletteCatalog.smallBar.count - 1))
    send(c, right)
    #expect(t.keyboardFocus == .init(part: .smallBar, index: 0))
    send(c, up)
    #expect(t.keyboardFocus?.part == .templatePalettes)
    send(c, down, down)
    #expect(t.keyboardFocus?.part == .largeTabbedBar)
}

@MainActor
@Test func cmdF8AndCmdF9FocusTheTabbedBars() throws {
    let (c, t) = try editor()
    send(c, cmdF8)
    #expect(t.keyboardFocus == .init(part: .largeTabbedBar, index: 0))
    send(c, cmdF9)
    #expect(t.keyboardFocus == .init(part: .smallTabbedBar, index: 0))
    #expect(c.window?.firstResponder === t)
}

@MainActor
@Test func cmdF10ThenADigitBringsThatTabToTheFront() throws {
    let (c, t) = try editor()
    send(c, cmdF10, Keys.digit("4"))
    #expect(t.selectedTab == 3)
    #expect(c.window?.firstResponder === c.equationView)
    // From the toolbar too, and the focus stays in the tabbed bar of the new tab.
    send(c, cmdF8, cmdF10, Keys.digit("2"))
    #expect(t.selectedTab == 1)
    #expect(t.keyboardFocus == .init(part: .largeTabbedBar, index: 0))
}

@MainActor
@Test func aHiddenPartTakesNoFocus() throws {
    let (c, t) = try editor()
    t.parts.remove(.smallBar)
    send(c, cmdF7)
    #expect(t.keyboardFocus == nil)
    #expect(c.window?.firstResponder === c.equationView)
}

@MainActor
@Test func typingInTheToolbarGoesBackToTheEquation() throws {
    let (c, t) = try editor()
    send(c, cmdF7, Keys.letter("x"))
    #expect(t.keyboardFocus == nil)
    #expect(c.window?.firstResponder === c.equationView)
    #expect(text(c) == "x")
}

@MainActor
@Test func theFocusedItemNameIsInTheStatusBar() throws {
    let (c, _) = try editor()
    send(c, cmdF7, right)
    #expect(c.statusLabel.stringValue == PaletteShortcuts.label(for: PaletteCatalog.smallBar[1]))
}

@Test func toolbarKeysAreInTheBindingTable() {
    let table = KeyBindingTable.standard
    func command(_ strokes: [KeyStroke]) -> EditorCommand? { table.bindings.first { $0.sequence == strokes }?.command }
    #expect(command([.code(KeyCodes.f5, .command)]) == .focusToolbar(.symbolPalettes))
    #expect(command([.code(KeyCodes.f9, .command)]) == .focusToolbar(.smallTabbedBar))
    #expect(command([.code(KeyCodes.f10, .command), .digit("9")]) == .bringTabToFront(8))
}

}
