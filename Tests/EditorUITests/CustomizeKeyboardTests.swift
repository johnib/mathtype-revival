// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
import MathCore
@testable import EditorUI

// #234: Preferences > Customize Keyboard… (DL7, DM Mac 5.x picture).

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

private let cmdOptF = [KeyStroke.code(KeyCodes.letters["f"]!, [.command, .option])]
private let cmdF = KeyStroke.letter("f", .command)

@Test(.noVisibleWindows, .ownDefaults) func customizationAddsRemovesAndOverridesBindings() throws {
    var k = KeyCustomization()
    k.assign(cmdOptF, to: .squareRoot)
    var t = KeyBindingTable.standard.customized(with: k)
    #expect(t.bindings.contains(KeyBinding(cmdOptF, .squareRoot)))
    #expect(t.bindings.contains(KeyBinding([KeyStroke.letter("r", .command)], .squareRoot)), "the old key stays")
    // A key that had another command now gives the new one only.
    k.assign([cmdF], to: .squareRoot)
    t = KeyBindingTable.standard.customized(with: k)
    #expect(t.bindings.filter { $0.sequence == [cmdF] }.map(\.command) == [.squareRoot])
    #expect(KeyCustomization.owner(of: [cmdF], in: KeyBindingTable.standard) == .fraction)
    // Remove a standard key; reset one command; reset all.
    k.remove([KeyStroke.letter("r", .command)], from: .squareRoot)
    t = KeyBindingTable.standard.customized(with: k)
    #expect(!t.bindings.contains(KeyBinding([KeyStroke.letter("r", .command)], .squareRoot)))
    k.reset(.squareRoot)
    #expect(KeyBindingTable.standard.customized(with: k).bindings.filter { $0.command == .squareRoot }
            == KeyBindingTable.standard.bindings.filter { $0.command == .squareRoot })
    #expect(k.isEmpty || KeyBindingTable.standard.customized(with: k).bindings.filter { $0.sequence == [cmdF] }.map(\.command) == [.fraction])
    // Round trip.
    k.assign(cmdOptF, to: .template(.bigOperator(.sum, .none)))
    let data = try JSONEncoder().encode(k)
    #expect(try JSONDecoder().decode(KeyCustomization.self, from: data) == k)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func everyBoundCommandHasACategoryAndAName() {
    let entries = KeyboardCommands.all
    #expect(Set(entries.map(\.command)) == Set(KeyBindingTable.standard.bindings.map(\.command)))
    #expect(entries.allSatisfy { !$0.name.isEmpty && !$0.category.isEmpty })
    #expect(entries.first { $0.command == .fraction }?.name.isEmpty == false)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func customizeKeyboardDialogAssignsAndTheEditorUsesIt() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    #expect(d.okButton.title == "Close" && d.cancelButton.isHidden && d.factoryButton.title == "Reset All")
    d.select(.squareRoot)
    #expect(d.currentKeys == ["⌘R"])
    d.enterShortcut([cmdF])
    #expect(d.assignedToLabel.stringValue.contains("Fraction") || d.assignedToLabel.stringValue.contains("fraction"))
    d.assign()
    #expect(d.currentKeys.contains("⌘F"))
    #expect(settings.keyCustomization.assigned.count == 1, "kept at once: Close has no Cancel")
    #expect(EditorSettings(defaults: settings.defaults).keyCustomization == settings.keyCustomization)
    // The editor uses the new table: Cmd+F is now a square root.
    c.window?.makeFirstResponder(c.equationView)
    let e = Keys.letter("f", .command)
    if !c.equationView.performKeyEquivalent(with: e) { c.equationView.keyDown(with: e) }
    #expect(c.equationView.state.equation.root.items.first?.template?.kind == .squareRoot)
    // Remove the selected current key; Reset All.
    d.selectCurrentKey("⌘R")
    d.removeKey()
    #expect(d.currentKeys == ["⌘F"])
    d.pressFactorySettings()
    #expect(settings.keyCustomization.isEmpty && d.currentKeys == ["⌘R"])
    d.pressOK()
}

// #507: the dialog shows what each key does now.

/// A key press in "Enter new shortcut key(s)", as a person does it.
@MainActor
private func press(_ events: [NSEvent], in d: CustomizeKeyboardDialog) -> String {
    d.shortcutField.set([])
    for e in events { d.shortcutField.keyDown(with: e) }
    return d.assignedToLabel.stringValue
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theDialogShowsTheCommandOfEachStandardKey() {
    let d = CustomizeKeyboardDialog(settings: fresh())
    d.show(on: nil)
    for b in KeyBindingTable.standard.bindings {
        let text = press(b.sequence.map(Keys.event(for:)), in: d)
        #expect(d.shortcutField.strokes == b.sequence, "\(PaletteShortcuts.format(b.sequence))")
        #expect(text == "Assigned to: \(d.entries.first { $0.command == b.command }!.name)", "\(PaletteShortcuts.format(b.sequence))")
    }
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theDialogShowsFirstKeysAndMenuKeys() {
    let d = CustomizeKeyboardDialog(settings: fresh())
    d.show(on: nil)
    let expected: [([NSEvent], String)] = [
        ([Keys.letter("t", .command)], "the first key of other shortcuts"),
        ([Keys.letter("m", .control)], "the first key of other shortcuts"),
        ([Keys.letter("g", .command)], "Greek letter (then a letter)"),
        ([Keys.letter("g", .command), Keys.letter("a")], "Greek letter α"),
        ([Keys.letter("b", .command)], "Vector-Matrix (then one key)"),
        ([Keys.letter("b", .command), Keys.letter("x")], "Vector-Matrix (then one key)"),
        ([Keys.letter("w", .command)], "Close and Return (menu)"),
        ([Keys.letter("s", .command)], "Update (menu)"),
        ([Keys.digit("2", .command)], "200% (menu)"),
        ([Keys.letter("k", [.command, .option])], "Symbol Palettes (menu)"),
        ([Keys.letter("z", [.command, .shift])], "Redo (menu)"),
        ([Keys.punct(",", .command)], "a command of the menu"),
        ([Keys.letter("f", .command), Keys.letter("x")], "Full-size fraction, by ⌘F alone"),
        ([Keys.letter("p", .command)], "(none)"),
        ([Keys.letter("t", .command), Keys.letter("z")], "(none)"),
    ]
    for (events, text) in expected { #expect(press(events, in: d) == "Assigned to: \(text)") }
    #expect(press([], in: d).isEmpty)
}

/// Assign moves a sign key from its old command to the new one.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func assignOfASignKeyTakesItFromTheOldCommand() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.squareRoot)
    _ = press([Keys.punct("/", .command)], in: d)
    d.assign()
    #expect(d.currentKeys == ["⌘R", "⌘/"])
    d.select(.diagonalFraction)
    #expect(d.currentKeys.isEmpty)
    let c = EditorWindowController(settings: settings)
    c.window?.makeFirstResponder(c.equationView)
    #expect(c.equationView.performKeyEquivalent(with: Keys.punct("/", .command)))
    #expect(c.equationView.state.equation.root.items.first?.template?.kind == .squareRoot)
    d.pressFactorySettings()
    #expect(d.currentKeys == ["⌘/"])
}

/// A key that the editor never gets cannot be assigned: the dialog says why.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func keysThatNeverReachTheEditorAreNotAssigned() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.squareRoot)
    for (events, text) in [([Keys.letter("w", .command)], "⌘W is always Close and Return (menu). Use a different key."),
                           ([Keys.letter("s", .command), Keys.letter("x")], "⌘S is always Update (menu). Use a different key."),
                           ([Keys.letter("f", .command), Keys.letter("x")], "⌘F alone is Full-size fraction. Use a different first key.")] {
        _ = press(events, in: d)
        d.assign()
        #expect(d.assignedToLabel.stringValue == text)
        #expect(settings.keyCustomization.isEmpty && !d.shortcutField.strokes.isEmpty)
    }
    // Other keys of the menu, and a letter after ⌘G or ⌘B, are free to take: they reach the editor.
    let c = EditorWindowController(settings: settings), v = c.equationView
    c.window?.makeFirstResponder(v)
    for events in [[Keys.digit("2", .command)], [Keys.letter("g", .command), Keys.letter("a")], [Keys.letter("b", .command), Keys.letter("x")]] {
        _ = press(events, in: d)
        d.assign()
        #expect(d.shortcutField.strokes.isEmpty)
        v.state = EditorState()
        for e in events where !v.performKeyEquivalent(with: e) { v.keyDown(with: e) }
        #expect(v.state.equation.root.items.first?.template?.kind == .squareRoot, "\(events)")
    }
}

/// The field records the key as the layout gives it: Cmd+/ and Cmd+Q of a Hebrew keyboard.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theDialogFollowsTheKeyboardLayout() throws {
    let hebrew = try Layouts.named("Hebrew"), german = try Layouts.named("German")
    let d = CustomizeKeyboardDialog(settings: fresh())
    d.show(on: nil)
    KeyLayout.$testLayout.withValue(hebrew) {
        #expect(press([Layouts.event(44, .command, on: hebrew)], in: d) == "Assigned to: Full-size diagonal fraction")
        #expect(press([Layouts.event(12, .command, on: hebrew)], in: d).hasPrefix("Assigned to: Quit"))
    }
    KeyLayout.$testLayout.withValue(german) {
        // The key that types z, at the place of Y.
        #expect(press([Layouts.event(16, .command, on: german)], in: d) == "Assigned to: Undo (menu)")
        #expect(press([Layouts.event(23, [.command, .option], on: german)], in: d) == "Assigned to: Brackets")
    }
}

/// The tooltips and the status bar show the user's keys, also after a change with the editor open.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func tooltipsShowTheUsersKeys() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let toolbar = try #require(c.paletteToolbar)
    let cell = try #require((toolbar.barCells + toolbar.tabCells).first { $0.item.action == .command(.fraction) })
    #expect(cell.toolTip?.hasSuffix("⌘F") == true)
    var k = KeyCustomization()
    k.remove([cmdF], from: .fraction)
    k.assign([.letter("p", .command)], to: .fraction)
    settings.setKeyCustomization(k)
    #expect(cell.toolTip?.hasSuffix("⌘P") == true, "\(cell.toolTip ?? "")")
    #expect(cell.accessibilityHelp() == cell.toolTip)
    toolbar.onHover?(cell.item)
    #expect(c.statusLabel.stringValue.hasSuffix("⌘P"))
    // A new editor, and a palette that opens.
    let next = try #require(EditorWindowController(settings: settings).paletteToolbar)
    #expect(next.shortcuts.bindings.contains(KeyBinding([.letter("p", .command)], .fraction)))
    let palette = try #require(PaletteCatalog.templatePalettes.first { $0.items.contains { $0.action == .command(.fraction) } })
    let popup = PalettePopup(palette: palette, shortcuts: next.shortcuts, onPick: { _ in }, onHover: { _ in })
    #expect(popup.cells.first { $0.item.action == .command(.fraction) }?.toolTip?.hasSuffix("⌘P") == true)
}
