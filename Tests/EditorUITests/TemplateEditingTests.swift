// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathLayout
@testable import EditorUI

@MainActor
private func editor() -> (EditorWindowController, EquationView) {
    let c = EditorWindowController()
    c.window?.makeFirstResponder(c.equationView)
    return (c, c.equationView)
}

/// Sends a key event the way AppKit does: performKeyEquivalent first, then keyDown.
@MainActor
private func press(_ v: EquationView, _ e: NSEvent) {
    if !v.performKeyEquivalent(with: e) { v.keyDown(with: e) }
}

@MainActor
private func type(_ v: EquationView, _ s: String) {
    v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
}

private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }

@MainActor
@Test(.noVisibleWindows) func demoKeySequenceBuildsTheEquation() {
    let (_, v) = editor()
    // x, Cmd+E, 2, Right, +, Cmd+F, 1, Tab, 2, Right, +, Cmd+R, y
    type(v, "x"); press(v, Keys.letter("e", .command)); type(v, "2")
    v.doCommand(by: #selector(NSResponder.moveRight(_:)))
    type(v, "+"); press(v, Keys.letter("f", .command)); type(v, "1")
    press(v, Keys.tab()); type(v, "2")
    v.doCommand(by: #selector(NSResponder.moveRight(_:)))
    type(v, "+"); press(v, Keys.letter("r", .command)); type(v, "y")
    #expect(v.accessibilityValue() as? String == "x^(2)+(1)/(2)+√(y)")
    #expect(v.state.cursor == Cursor(path: path((5, 0)), index: 1))
}

/// Each M2 shortcut inserts its template (the key engine's table, through the view).
@MainActor
private let m2Shortcuts: [(String, [NSEvent], TemplateKind)] = [
    ("⌘F", [Keys.letter("f", .command)], TemplateKind.fraction),
    ("⌘T ⇧F", [Keys.letter("t", .command), Keys.letter("f", .shift)], .reducedFraction),
    ("⌘/", [Keys.punct("/", .command)], .diagonalFraction),
    ("⌘T ⌃/", [Keys.letter("t", .command), Keys.punct("/", .control)], .slashFraction),
    ("⌘R", [Keys.letter("r", .command)], .squareRoot),
    ("⌘T N", [Keys.letter("t", .command), Keys.letter("n")], .nthRoot),
    ("⌘E", [Keys.letter("e", .command)], .superscript),
    ("⌘L", [Keys.letter("l", .command)], .subscript),
    ("⌘J", [Keys.letter("j", .command)], .subSuperscript),
    ("⌘9", [Keys.digit("9", .command)], .parentheses),
    ("⌘[", [Keys.punct("[", .command)], .brackets),
    ("⌘{", [Keys.punct("{", .command)], .braces),
    ("⌘T |", [Keys.letter("t", .command), Keys.punct("|")], .absoluteValue),
]

@MainActor
@Test(.noVisibleWindows) func everyM2ShortcutInsertsItsTemplate() {
    #expect(m2Shortcuts.count == TemplateKind.simpleKinds.count)
    for (name, events, kind) in m2Shortcuts {
        let (_, v) = editor()
        type(v, "a")
        for e in events { press(v, e) }
        #expect(v.state.equation.root.items.last?.template?.kind == kind, "\(name)")
        #expect(v.state.cursor.path == path((1, 0)), "\(name): cursor in the first slot")
    }
}

@MainActor
@Test(.noVisibleWindows) func shiftTabAndArrowsMoveBetweenSlots() {
    let (_, v) = editor()
    press(v, Keys.letter("f", .command))
    type(v, "12")
    press(v, Keys.tab())
    #expect(v.state.cursor.path == path((0, 1)))
    press(v, Keys.tab(.shift))
    #expect(v.state.cursor == Cursor(path: path((0, 0)), index: 2))
    v.doCommand(by: #selector(NSResponder.moveDown(_:)))
    #expect(v.state.cursor.path == path((0, 1)))
    v.doCommand(by: #selector(NSResponder.moveUp(_:)))
    #expect(v.state.cursor.path == path((0, 0)))
}

@MainActor
@Test(.noVisibleWindows) func upAndDownKeepTheCaretX() {
    let (_, v) = editor()
    press(v, Keys.letter("f", .command))
    type(v, "1234")
    press(v, Keys.tab())
    type(v, "5678")
    v.doCommand(by: #selector(NSResponder.moveLeft(_:)))
    v.doCommand(by: #selector(NSResponder.moveLeft(_:)))
    v.doCommand(by: #selector(NSResponder.moveLeft(_:)))
    v.doCommand(by: #selector(NSResponder.moveUp(_:)))
    // Same digits widths above and below: the same gap index.
    #expect(v.state.cursor == Cursor(path: path((0, 0)), index: 1))
}

@MainActor
@Test(.noVisibleWindows) func clickPlacesTheCaretInAnySlot() throws {
    let (_, v) = editor()
    type(v, "x"); press(v, Keys.letter("e", .command)); type(v, "2")
    v.doCommand(by: #selector(NSResponder.moveRight(_:)))
    type(v, "+"); press(v, Keys.letter("f", .command)); type(v, "1"); press(v, Keys.tab()); type(v, "2")
    for target in [path((1, 0)), path((3, 0)), path((3, 1)), SlotPath.root] {
        let f = try #require(v.row.frame(for: target))
        let p = v.viewRect(CGRect(x: f.caretX[0] + 0.3, y: f.origin.y + 1, width: 0, height: 0)).origin
        #expect(v.position(at: p) == Cursor(path: target, index: 0), "\(target)")
    }
}

@MainActor
@Test(.noVisibleWindows) func caretIsAnLShapeAsWideAsTheSlot() throws {
    let (_, v) = editor()
    type(v, "x"); press(v, Keys.letter("e", .command)); type(v, "23")
    let sup = try #require(v.row.frame(for: path((1, 0))))
    let full = try #require(v.row.frame(for: .root))
    // In the superscript: short bar, base line along the superscript only.
    #expect(abs(v.caretRect.height - CGFloat(sup.ascent + sup.descent) * v.zoom) < 1e-9)
    #expect(v.caretRect.height < CGFloat(full.ascent + full.descent) * v.zoom)
    let slot = v.viewRect(sup.rect)
    #expect(abs(v.caretBaseRect.minX - slot.minX.rounded(.down)) <= 1)
    #expect(abs(v.caretBaseRect.maxX - slot.maxX.rounded(.up)) <= 1)
    #expect(v.caretBaseRect.minY == v.caretRect.minY)
}

@MainActor
@Test(.noVisibleWindows) func shiftArrowsSelectAndTypingReplaces() throws {
    let (_, v) = editor()
    press(v, Keys.letter("f", .command))
    type(v, "ab")
    v.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
    #expect(v.state.selection == 1..<2)
    #expect(v.selectionRect != nil)
    v.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
    v.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
    #expect(v.state.cursor.path == .root) // grew to the whole fraction
    // A template with a selection takes it into its first slot.
    press(v, Keys.digit("9", .command))
    #expect(v.accessibilityValue() as? String == "((ab)/())")
}

@MainActor
@Test(.noVisibleWindows) func undoAndRedoThroughTheEditMenuActions() {
    let (_, v) = editor()
    type(v, "x"); press(v, Keys.letter("e", .command)); type(v, "2")
    let item = NSMenuItem(title: "Undo", action: #selector(EquationView.undo(_:)), keyEquivalent: "z")
    #expect(v.validateMenuItem(item))
    v.undo(nil)
    #expect(v.accessibilityValue() as? String == "x^()")
    v.undo(nil)
    #expect(v.accessibilityValue() as? String == "x")
    v.redo(nil)
    v.redo(nil)
    #expect(v.accessibilityValue() as? String == "x^(2)")
    // Cmd+Z goes to the Edit menu (the view does not consume it).
    #expect(!v.performKeyEquivalent(with: Keys.letter("z", .command)))
}

@MainActor
@Test(.noVisibleWindows) func editMenuUndoReachesTheView() throws {
    let menu = MainMenu.make()
    let edit = try #require(menu.item(withTitle: "Edit")?.submenu)
    #expect(edit.item(withTitle: "Undo")?.action == #selector(EquationView.undo(_:)))
    #expect(edit.item(withTitle: "Redo")?.action == #selector(EquationView.redo(_:)))
    // #423: Redo is Cmd+Y, as in MathType 6 (docs/reference/mathtype6-mac-ui.md, Edit menu);
    // Shift+Cmd+Z stays a second key for it.
    #expect(edit.item(withTitle: "Redo")?.keyEquivalent == "y")
    #expect(edit.item(withTitle: "Redo")?.keyEquivalentModifierMask == [.command])
    let redoKeys = edit.items.filter { $0.action == #selector(EquationView.redo(_:)) }
        .map { "\($0.keyEquivalentModifierMask.rawValue)-\($0.keyEquivalent)" }
    #expect(Set(redoKeys) == ["\(NSEvent.ModifierFlags.command.rawValue)-y",
                              "\(NSEvent.ModifierFlags([.command, .shift]).rawValue)-z"])
}

/// #423: Cmd+Y redoes one step, through the main menu as the app sends it.
@MainActor
@Test(.noVisibleWindows) func cmdYRedoes() throws {
    let app = NSApplication.shared
    let saved = app.mainMenu
    defer { app.mainMenu = saved }
    let menu = MainMenu.make()
    app.mainMenu = menu
    let (c, v) = editor()
    c.bindMenuTargets(in: menu)
    type(v, "x"); press(v, Keys.letter("e", .command)); type(v, "2")
    v.undo(nil)
    v.undo(nil)
    #expect(v.accessibilityValue() as? String == "x")
    #expect(menu.performKeyEquivalent(with: Keys.letter("y", .command)))
    #expect(v.accessibilityValue() as? String == "x^()")
    // Shift+Cmd+Z: the hidden second Redo item keeps its key (a synthetic Shift event does
    // not reach menu key equivalents in a test, so its setup is checked).
    let edit = try #require(menu.item(withTitle: "Edit")?.submenu)
    let mac = try #require(edit.items.first { $0.action == #selector(EquationView.redo(_:)) && $0.keyEquivalent == "z" })
    #expect(mac.isHidden && mac.allowsKeyEquivalentWhenHidden)
    #expect(mac.keyEquivalentModifierMask == [.command, .shift])
}

@MainActor
@Test(.noVisibleWindows) func statusShowsMathLeftOfATemplate() {
    var s = EditorState()
    s.insert(text: "x")
    s.apply(.insertTemplate(.superscript))
    s.apply(.moveRight)
    #expect(StatusText.make(state: s, zoom: 2).hasPrefix("Style: Math "))
}
