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
        // Tab leaves the field (#581), so the keys with Tab go in directly.
        let hasTab = b.sequence.contains { $0.key == .code(KeyCodes.tab) }
        if hasTab { d.enterShortcut(b.sequence) }
        let text = hasTab ? d.assignedToLabel.stringValue : press(b.sequence.map(Keys.event(for:)), in: d)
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

// #566: Reset Selection takes the standard keys back from the command that has them.

@MainActor
private func keys(of command: EditorCommand, in settings: EditorSettings) -> [String] {
    settings.keyTable.bindings.filter { $0.command == command }.map { PaletteShortcuts.format($0.sequence) }
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func resetSelectionTakesAStandardKeyBack() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.squareRoot)
    d.enterShortcut([cmdF])
    d.assign()
    d.select(.fraction)
    #expect(d.currentKeys.isEmpty)
    d.resetSelection()
    #expect(d.currentKeys == ["⌘F"])
    #expect(d.assignedToLabel.stringValue == "⌘F was taken from Square root.")
    #expect(keys(of: .squareRoot, in: settings) == ["⌘R"])
    #expect(settings.keyCustomization.isEmpty)
    // The editor uses it.
    let c = EditorWindowController(settings: settings)
    c.window?.makeFirstResponder(c.equationView)
    #expect(c.equationView.performKeyEquivalent(with: Keys.letter("f", .command)))
    #expect(c.equationView.state.equation.root.items.first?.template?.kind == .fraction)
    // Nothing to take: no message.
    d.resetSelection()
    #expect(d.assignedToLabel.stringValue.isEmpty)
}

/// The command that loses its last key gets its own standard key, if that one is free.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theOtherCommandOfAResetGetsItsFreeStandardKey() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    func give(_ key: KeyStroke, to command: EditorCommand, inPlaceOf old: String? = nil) {
        d.select(command)
        if let old { d.selectCurrentKey(old); d.removeKey() }
        d.enterShortcut([key])
        d.assign()
    }
    give(cmdF, to: .squareRoot, inPlaceOf: "⌘R")
    d.select(.fraction)
    d.resetSelection()
    #expect(keys(of: .squareRoot, in: settings) == ["⌘R"])
    #expect(d.assignedToLabel.stringValue == "⌘F was taken from Square root. Square root has ⌘R again.")

    // Somebody else has ⌘R: it stays there.
    d.pressFactorySettings()
    give(cmdF, to: .squareRoot, inPlaceOf: "⌘R")
    give(.letter("r", .command), to: .superscript)
    d.select(.fraction)
    d.resetSelection()
    #expect(keys(of: .fraction, in: settings) == ["⌘F"] && keys(of: .squareRoot, in: settings).isEmpty)
    #expect(keys(of: .superscript, in: settings) == ["⌘E", "⌘R"])
    #expect(d.assignedToLabel.stringValue == "⌘F was taken from Square root.")

    // It has another key: the key that the user removed stays removed.
    d.pressFactorySettings()
    give(cmdF, to: .squareRoot, inPlaceOf: "⌘R")
    give(.letter("p", .command), to: .squareRoot)
    d.select(.fraction)
    d.resetSelection()
    #expect(keys(of: .squareRoot, in: settings) == ["⌘P"])
}

/// A first key that another command has alone makes the two-key shortcut dead, and the other way round.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func resetSelectionTakesTheFirstKeyOfATwoKeyShortcutBack() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    // From an older version: the dialog does not take it any more (#577).
    var k = KeyCustomization()
    k.assign([.letter("t", .command)], to: .squareRoot)
    settings.setKeyCustomization(k)
    d.select(.nthRoot)
    d.resetSelection()
    #expect(d.assignedToLabel.stringValue == "⌘T was taken from Square root.")
    var m = KeySequenceMatcher(table: settings.keyTable)
    #expect([Keys.letter("t", .command), Keys.letter("n")].map { m.feed(KeyInput($0)) } == [.pending, .command(.nthRoot)])

    d.select(.fraction)
    d.selectCurrentKey("⌘F")
    d.removeKey()
    d.select(.squareRoot)
    d.enterShortcut([cmdF, .letter("x")])
    d.assign()
    #expect(keys(of: .squareRoot, in: settings) == ["⌘R", "⌘F, X"])
    d.select(.fraction)
    d.resetSelection()
    #expect(keys(of: .squareRoot, in: settings) == ["⌘R"] && keys(of: .fraction, in: settings) == ["⌘F"])
}

/// A reset gives back what the command took: the dialog says so too.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func resetSelectionSaysWhichKeyGoesBack() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.squareRoot)
    d.enterShortcut([cmdF])
    d.assign()
    d.resetSelection()
    #expect(d.assignedToLabel.stringValue == "Full-size fraction has ⌘F again.")
    #expect(settings.keyCustomization.isEmpty)
}

// #567: the first key of a shortcut does not type a character.

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aFirstKeyThatTypesIsNotAssigned() throws {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.fraction)
    let refused: [([NSEvent], String)] = [
        ([Keys.letter("a")], "A"), ([Keys.letter("a", .shift)], "⇧A"), ([Keys.letter("a", .option)], "⌥A"),
        ([Keys.digit("1")], "1"), ([Keys.punct("+")], "+"), ([Keys.space()], "Space"),
        ([Keys.letter("a"), Keys.letter("b")], "A"), ([Keys.letter("a"), Keys.letter("b", .command)], "A"),
        ([Keys.arrow(KeyCodes.leftArrow)], "←"), ([Keys.arrow(KeyCodes.leftArrow, .option)], "⌥←"),
    ]
    for (events, key) in refused {
        _ = press(events, in: d)
        d.assign()
        #expect(d.assignedToLabel.stringValue == "\(key) cannot be the first key. Use a key with ⌘ or ⌃, or a function key.")
        #expect(settings.keyCustomization.isEmpty && !d.shortcutField.strokes.isEmpty)
    }
    // Cmd, Control, a function key, and a plain letter as the second key work, in the dialog and in the editor.
    let c = EditorWindowController(settings: settings), v = c.equationView
    c.window?.makeFirstResponder(v)
    let f1 = Keys.event(code: 122, [], chars: "\u{F704}", ignoring: "\u{F704}", extraFlags: .function)
    let f5 = Keys.function(KeyCodes.f5, .shift)
    for (events, key) in [([Keys.letter("p", .command)], "⌘P"), ([Keys.letter("p", .control)], "⌃P"), ([f1], "F1"), ([f5], "⇧F5"),
                          ([Keys.letter("t", .command), Keys.letter("a")], "⌘T, A"), ([Keys.letter("y", .control), Keys.letter("a")], "⌃Y, A")] {
        _ = press(events, in: d)
        d.assign()
        #expect(d.currentKeys.last == key)
        v.state = EditorState()
        for e in events where !v.performKeyEquivalent(with: e) { v.keyDown(with: e) }
        #expect(v.state.equation.root.items.first?.template?.kind == .fraction, "\(key)")
    }
}

/// Shift+Space is a standard key with no Cmd: its own command can get it back, no other one.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aStandardKeyWithNoCmdGoesBackToItsCommandOnly() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.zeroSpace)
    let standard = d.currentKeys
    d.selectCurrentKey("⇧Space")
    d.removeKey()
    #expect(!d.currentKeys.contains("⇧Space"))
    d.select(.fraction)
    _ = press([Keys.space(.shift)], in: d)
    d.assign()
    #expect(d.currentKeys == ["⌘F"])
    d.select(.zeroSpace)
    _ = press([Keys.space(.shift)], in: d)
    d.assign()
    #expect(Set(d.currentKeys) == Set(standard))
}

// #581: Tab and Shift+Tab go to the next and the previous control. The field recorded them, and the keyboard stayed in it.

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func tabLeavesTheKeyField() throws {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings), f = d.shortcutField
    d.show(on: nil)
    d.panel.recalculateKeyViewLoop() // AppKit does this when the panel comes on the screen
    let next = try #require(f.nextValidKeyView), previous = try #require(f.previousValidKeyView)
    let backTab = Keys.event(code: KeyCodes.tab, .shift, chars: "\u{19}", ignoring: "\u{19}")
    // Empty, with one key, and with two: what is in the field stays.
    for keys in [[], [Keys.letter("p", .command)], [Keys.letter("t", .command), Keys.letter("z")]] as [[NSEvent]] {
        for (event, target) in [(Keys.tab(), next), (backTab, previous)] {
            d.panel.makeFirstResponder(f)
            _ = press(keys, in: d)
            let strokes = f.strokes
            #expect(strokes.count == keys.count && d.panel.firstResponder === f)
            f.keyDown(with: event)
            #expect(f.strokes == strokes)
            #expect(d.panel.firstResponder !== f && (d.panel.firstResponder as? NSView)?.isDescendant(of: target) == true)
        }
    }
    // Control+Tab is a key as before.
    d.panel.makeFirstResponder(f)
    _ = press([Keys.tab(.control)], in: d)
    #expect(f.strokes == [.code(KeyCodes.tab, .control)] && d.panel.firstResponder === f)
}

/// Tab goes back to Next slot, and Tab after ⌘K to its symbol, with Reset Selection.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func resetSelectionBringsTabBack() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    for (command, key) in [(EditorCommand.nextSlot, "Tab"), (.previousSlot, "⇧Tab"), (.symbol("\u{21A6}", style: nil), "⌘K, Tab")] {
        d.select(command)
        d.selectCurrentKey(key)
        d.removeKey()
        #expect(d.currentKeys.isEmpty, "\(key)")
        d.resetSelection()
        #expect(d.currentKeys == [key])
    }
}

/// What an older version saved: a letter types again, other keys go on as they are.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aLetterThatAnOlderVersionAssignedTypesAgain() {
    let settings = fresh()
    var k = KeyCustomization()
    k.assign([.letter("a")], to: .fraction)
    k.assign([.letter("b", .option)], to: .fraction)
    k.assign([.char("+")], to: .fraction)
    k.assign([.letter("c"), .letter("d")], to: .fraction)
    k.assign([.code(KeyCodes.rightArrow, .option)], to: .superscript)
    k.assign([.char("\u{F704}")], to: .subscript) // F1 of an older version
    k.assign([.letter("p", .command)], to: .squareRoot)
    settings.setKeyCustomization(k)
    #expect(keys(of: .fraction, in: settings) == ["⌘F"])
    #expect(keys(of: .superscript, in: settings) == ["⌘E", "⌥→"] && keys(of: .squareRoot, in: settings) == ["⌘R", "⌘P"])
    let c = EditorWindowController(settings: settings), v = c.equationView
    c.window?.makeFirstResponder(v)
    for e in [Keys.letter("a"), Keys.punct("+"), Keys.letter("c")] { v.keyDown(with: e) }
    #expect(v.state.equation.linearText == "a+c")
    v.keyDown(with: Keys.event(code: 122, [], chars: "\u{F704}", ignoring: "\u{F704}", extraFlags: .function))
    #expect(v.state.equation.linearText == "a+c_()")
}

// #577: a key alone would stop each two-key shortcut that starts with it.

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theFirstKeyOfATwoKeyShortcutIsNotAssignedAlone() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.squareRoot)
    func refused(_ keys: [KeyStroke], _ text: String) {
        let before = settings.keyCustomization
        d.enterShortcut(keys)
        d.assign()
        #expect(d.assignedToLabel.stringValue == text)
        #expect(settings.keyCustomization == before && d.shortcutField.strokes == keys, "\(text)")
    }
    // Each first key of the app.
    for first in KeyBindingTable.standard.prefixes {
        let before = settings.keyCustomization
        d.enterShortcut([first])
        d.assign()
        #expect(settings.keyCustomization == before, "\(first)")
    }
    refused([KeyBindingTable.templatePrefix], "⌘T is the first key of other shortcuts, such as ⌘T, ⇧F. Use a different key.")
    refused([.letter("g", .command)], "⌘G is Greek letter (then a letter). Use a different key.")
    refused([.letter("b", .command)], "⌘B is Vector-Matrix (then one key). Use a different key.")

    // A two-key shortcut that the user made, also of the same command.
    d.enterShortcut([.letter("y", .control), .letter("a")])
    d.assign()
    #expect(d.currentKeys == ["⌘R", "⌃Y, A"])
    refused([.letter("y", .control)], "⌃Y is the first key of other shortcuts, such as ⌃Y, A. Use a different key.")
    // It is free again without that shortcut.
    d.selectCurrentKey("⌃Y, A")
    d.removeKey()
    d.enterShortcut([.letter("y", .control)])
    d.assign()
    #expect(d.currentKeys == ["⌘R", "⌃Y"])

    // The other direction: the first key is a shortcut alone, of the app or of the user.
    refused([.letter("y", .control), .letter("a")], "⌃Y alone is Square root. Use a different first key.")
    refused([cmdF, .letter("a")], "⌘F alone is Full-size fraction. Use a different first key.")
}

/// An older version could save ⌘T alone. Another command does not get it.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aFirstKeyThatAnOlderVersionAssignedAloneIsNotAssignedAgain() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    var k = KeyCustomization()
    k.assign([KeyBindingTable.templatePrefix], to: .squareRoot)
    settings.setKeyCustomization(k)
    d.show(on: nil)
    d.select(.fraction)
    d.enterShortcut([KeyBindingTable.templatePrefix])
    d.assign()
    #expect(d.currentKeys == ["⌘F"])
}

// #635: the menu takes these keys also after a first key.

@MainActor
private func menuKeys() -> [(event: NSEvent, name: String)] {
    KeyInput.menuLetters.sorted().map { (Keys.letter($0, .command), "⌘\($0.uppercased())") } + [(Keys.punct(",", .command), "⌘,")]
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aMenuKeyIsNotTheSecondKeyOfAShortcut() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.squareRoot)
    // After a first key of the app, ⌘G, ⌘B, and a new first key.
    for first in [Keys.letter("t", .command), Keys.letter("g", .command), Keys.letter("b", .command), Keys.letter("y", .control)] {
        for (event, name) in menuKeys() {
            let alone = press([event], in: d)
            d.assign()
            let refusal = d.assignedToLabel.stringValue
            #expect(refusal.hasPrefix("\(name) is always ") && refusal.hasSuffix(". Use a different key."), "\(refusal)")
            #expect(press([first, event], in: d) == alone, "\(name)")
            d.assign()
            #expect(d.assignedToLabel.stringValue == refusal && settings.keyCustomization.isEmpty && d.shortcutField.strokes.count == 2)
        }
    }
    _ = press([Keys.letter("t", .command), Keys.letter("w", .command)], in: d)
    d.assign()
    #expect(d.assignedToLabel.stringValue == "⌘W is always Close and Return (menu). Use a different key.")
    // The same letters with no Cmd, or with Shift too, and another menu key work, in the dialog and in the editor.
    let c = EditorWindowController(settings: settings), v = c.equationView
    c.window?.makeFirstResponder(v)
    for second in [Keys.letter("w"), Keys.letter("w", [.command, .shift]), Keys.digit("2", .command)] {
        let events = [Keys.letter("t", .command), second]
        _ = press(events, in: d)
        d.assign()
        #expect(d.shortcutField.strokes.isEmpty)
        v.state = EditorState()
        for e in events where !v.performKeyEquivalent(with: e) { v.keyDown(with: e) }
        #expect(v.state.equation.root.items.first?.template?.kind == .squareRoot, "\(second)")
    }
}

/// What an older version saved does not show, and its first key is free again.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aSavedShortcutWithAMenuKeyIsNotInTheList() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    var k = KeyCustomization()
    k.assign([KeyBindingTable.templatePrefix, .letter("w", .command)], to: .squareRoot)
    k.assign([.letter("y", .control), .letter("q", .command)], to: .squareRoot)
    k.assign([KeyBindingTable.templatePrefix, .char(",", .command)], to: .squareRoot)
    k.assign([.letter("s", .command)], to: .squareRoot)
    k.assign([.letter("p", .command)], to: .squareRoot)
    settings.setKeyCustomization(k)
    d.show(on: nil)
    d.select(.squareRoot)
    #expect(d.currentKeys == ["⌘R", "⌘P"])
    // The menu gets the key, and nothing waits for a second one.
    let c = EditorWindowController(settings: settings), v = c.equationView
    c.window?.makeFirstResponder(v)
    #expect(v.performKeyEquivalent(with: Keys.letter("t", .command)) && !v.performKeyEquivalent(with: Keys.letter("w", .command)))
    #expect(v.keys.pendingPrefixDescription == nil && v.state.equation.root.isEmpty)
    _ = press([Keys.letter("y", .control)], in: d)
    d.assign()
    #expect(d.currentKeys == ["⌘R", "⌘P", "⌃Y"])
    d.resetSelection()
    #expect(settings.keyCustomization.isEmpty)
}

@Test(.noVisibleWindows, .ownDefaults) func noStandardShortcutHasAMenuKey() {
    for b in KeyBindingTable.standard.bindings {
        for stroke in b.sequence {
            #expect(!stroke.isMenuCommand, "\(PaletteShortcuts.format(b.sequence))")
        }
    }
}

// #580: the key field shows that it has the keyboard.

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theKeyFieldHasAFocusRing() throws {
    let d = CustomizeKeyboardDialog(settings: fresh()), f = d.shortcutField
    d.show(on: nil)
    #expect(f.acceptsFirstResponder && f.focusRingType != .none)
    #expect(f.focusRingMaskBounds == f.bounds, "AppKit draws no ring around an empty mask")
    // The mask covers the field: AppKit draws the ring around what this draws.
    let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(f.bounds.width), pixelsHigh: Int(f.bounds.height),
                                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    f.drawFocusRingMask()
    for (x, y) in [(1, 1), (image.pixelsWide - 2, image.pixelsHigh - 2), (image.pixelsWide / 2, image.pixelsHigh / 2)] {
        #expect(image.colorAt(x: x, y: y)?.alphaComponent == 1)
    }
}

// #548: 0.2.1 kept the place of a key, with no version.

/// The data of 0.2.1 for keys (code, modifiers) that run `command`.
private func dataOf021(_ keys: [[(UInt16, KeyStroke.Modifiers)]], command: String = "squareRoot", removed: String = "") -> Data {
    let assigned = keys.map { sequence in
        let strokes = sequence.map { #"{"code":\#($0.0),"modifiers":\#($0.1.rawValue)}"# }.joined(separator: ",")
        return #"{"command":"\#(command)","strokes":[\#(strokes)]}"#
    }
    return Data(#"{"assigned":[\#(assigned.joined(separator: ","))],"removed":[\#(removed)]}"#.utf8)
}

@MainActor
private func settingsOf021(_ data: Data, _ name: String = #function) -> EditorSettings {
    let settings = fresh(name)
    settings.defaults.set(data, forKey: EditorSettings.keyCustomizationKey)
    return settings
}

@MainActor
private func result(of keys: [(UInt16, KeyStroke.Modifiers)], on layout: KeyLayout, in settings: EditorSettings) -> KeySequenceMatcher.Result {
    var m = KeySequenceMatcher(table: settings.keyTable)
    return keys.map { m.feed(Layouts.press($0.0, $0.1, on: layout)) }.last!
}

/// Control+Shift+A of a French keyboard, where A is at the place of Q.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func anOwnShortcutOf021StaysOnItsKey() throws {
    let french = try Layouts.named("French")
    let settings = settingsOf021(dataOf021([[(12, [.control, .shift])]]))
    KeyLayout.$testLayout.withValue(french) {
        #expect(result(of: [(12, [.control, .shift])], on: french, in: settings) == .command(.squareRoot))
        #expect(result(of: [(0, [.control, .shift])], on: french, in: settings) == .unmatched)
        #expect(settings.keyTable.bindings.filter { $0.command == .squareRoot }.map { PaletteShortcuts.format($0.sequence) } == ["⌘R", "⌃⇧A"])
    }
    // One time only: another layout later does not move the letter again.
    let kept = settings.defaults.data(forKey: EditorSettings.keyCustomizationKey)
    KeyLayout.$testLayout.withValue(.us) {
        #expect(result(of: [(0, [.control, .shift])], on: .us, in: settings) == .command(.squareRoot))
    }
    #expect(settings.defaults.data(forKey: EditorSettings.keyCustomizationKey) == kept)
}

/// Each key of each layout, alone and as a second key, runs the command that it ran in 0.2.1.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: Layouts.checked + Layouts.others)
func eachOwnShortcutOf021StaysOnItsKeyOnTheLayout(_ name: String) throws {
    let layout = try Layouts.named(name)
    var moved: [String] = []
    for code in layout.keys.keys.sorted() {
        let none: KeyStroke.Modifiers = []
        let sequences: [[(UInt16, KeyStroke.Modifiers)]] = [
            [(code, [.control, .shift])], [(17, .command), (code, none)], [(17, .command), (code, .shift)],
        ]
        let k = try JSONDecoder().decode(KeyCustomization.self, from: dataOf021(sequences)).converted(on: layout)
        var m = KeySequenceMatcher(table: .standard.customized(with: k))
        if m.feed(Layouts.press(code, [.control, .shift], on: layout)) != .command(.squareRoot) { moved.append("⌃⇧\(code)") }
        // Cmd+T is the key that has the letter T, as for the shortcuts of the app.
        let t = try #require(Layouts.input(for: KeyBindingTable.templatePrefix, on: layout))
        for shift in [none, .shift] {
            _ = m.feed(t)
            if m.feed(Layouts.press(code, shift, on: layout)) != .command(.squareRoot) { moved.append("⌘T,\(shift.symbols)\(code)") }
        }
    }
    #expect(moved.isEmpty)
}

/// U.S. users: the same keys as before, also the signs and a removed key.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: ["US", "ABC", "built in"])
func theOwnShortcutsOf021DoNotChangeOnAUSKeyboard(_ name: String) throws {
    let layout = try name == "built in" ? .us : Layouts.named(name)
    let removed = #"{"command":"fraction","strokes":[{"code":3,"modifiers":8}]}"#
    let keys: [[(UInt16, KeyStroke.Modifiers)]] = (0...126).flatMap { [[($0, .command)], [(17, .command), ($0, .shift)]] }
    let data = dataOf021(keys, removed: removed)
    let old = try JSONDecoder().decode(KeyCustomization.self, from: data)
    let settings = settingsOf021(data)
    KeyLayout.$testLayout.withValue(layout) {
        #expect(settings.keyCustomization.assigned == old.assigned && settings.keyCustomization.removed == old.removed)
    }
}

/// The form of 0.2.1, which reads what this version writes: no crash, and the same fields.
private struct KeyCustomization021: Codable {
    struct Stored: Codable { var command: String; var strokes: [Stroke] }
    struct Stroke: Codable { var code: UInt16?; var character: String?; var modifiers: UInt8 }
    var assigned: [Stored], removed: [Stored]
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func ownShortcutsGoToAnOlderAndComeFromANewerVersion() throws {
    let settings = settingsOf021(dataOf021([[(12, .command)]]))
    let key = EditorSettings.keyCustomizationKey
    _ = settings.keyCustomization
    let old = try JSONDecoder().decode(KeyCustomization021.self, from: try #require(settings.defaults.data(forKey: key)))
    #expect(old.assigned.first?.strokes.first?.code == 12 && old.removed.isEmpty)
    // A newer version: read if it has the form of this one, else no own shortcuts. Never converted.
    settings.defaults.set(Data(#"{"version":3,"assigned":[{"command":"squareRoot","strokes":[{"code":12,"modifiers":5}],"new":1}],"removed":[]}"#.utf8), forKey: key)
    KeyLayout.$testLayout.withValue(try Layouts.named("French")) {
        #expect(settings.keyCustomization.assigned.first?.strokes.first?.code == 12)
    }
    settings.defaults.set(Data(#"{"version":3,"assigned":{"squareRoot":"A"}}"#.utf8), forKey: key)
    #expect(settings.keyCustomization.isEmpty)
    // What this version writes has its own version.
    var k = KeyCustomization()
    k.version = 3
    k.assign([cmdF], to: .squareRoot)
    settings.setKeyCustomization(k)
    #expect(settings.keyCustomization.version == KeyCustomization.currentVersion)
}

// #638: Esc closes this dialog as each other one. In the key field it is a key.

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func escClosesTheDialogButNotInTheKeyField() throws {
    let esc = Keys.event(code: KeyCodes.escape, [], chars: "\u{1b}", ignoring: "\u{1b}")
    /// The dialog of an editor with `focus` on one of its views, after a press of Esc as the window gets it. True: closed.
    func closes(_ focus: (CustomizeKeyboardDialog) -> NSView?) throws -> (Bool, CustomizeKeyboardDialog) {
        let c = EditorWindowController(settings: fresh())
        c.customizeKeyboard(nil)
        let d = try #require(c.openDialog as? CustomizeKeyboardDialog)
        d.select(.squareRoot)
        #expect(d.panel.makeFirstResponder(focus(d)))
        d.panel.sendEvent(esc)
        return (c.openDialog == nil, d)
    }
    #expect(try closes { $0.table }.0, "the list")
    #expect(try closes { _ in nil }.0, "nothing")
    #expect(try closes { $0.currentKeysPopup }.0, "another control")
    let (closed, d) = try closes { $0.shortcutField }
    #expect(!closed && d.shortcutField.strokes == [.code(KeyCodes.escape)])
    // Tab leaves the field, and then Esc closes.
    d.panel.recalculateKeyViewLoop()
    d.panel.sendEvent(Keys.tab())
    #expect(d.panel.firstResponder !== d.shortcutField)
    var isClosed = false
    d.onClose = { isClosed = true }
    // Not another key, and not Esc with Cmd.
    for e in [Keys.letter("a"), Keys.event(code: KeyCodes.escape, .command, chars: "\u{1b}", ignoring: "\u{1b}")] {
        d.panel.sendEvent(e)
        #expect(!isClosed)
    }
    d.panel.sendEvent(esc)
    #expect(isClosed)
    #expect(d.settings.keyCustomization.isEmpty)
}

// #640: Esc after a first key cancels it, with any modifier.

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func escIsNotTheSecondKeyOfAShortcut() {
    let settings = fresh(), d = CustomizeKeyboardDialog(settings: settings)
    d.show(on: nil)
    d.select(.squareRoot)
    func esc(_ m: KeyStroke.Modifiers) -> NSEvent { Keys.event(code: KeyCodes.escape, m, chars: "\u{1b}", ignoring: "\u{1b}") }
    for first in [Keys.letter("t", .command), Keys.letter("g", .command), Keys.letter("b", .command), Keys.letter("y", .control)] {
        for (modifiers, name) in [([], "Esc"), (.command, "⌘Esc"), (.option, "⌥Esc")] as [(KeyStroke.Modifiers, String)] {
            #expect(press([first, esc(modifiers)], in: d) == "Assigned to: Cancel the shortcut")
            d.assign()
            #expect(d.assignedToLabel.stringValue == "\(name) cancels a shortcut after its first key. Use a different second key.")
            #expect(settings.keyCustomization.isEmpty && d.shortcutField.strokes.count == 2)
        }
    }
    // What an older version saved is not in the list, and its first key is free again.
    var k = KeyCustomization()
    k.assign([KeyBindingTable.templatePrefix, .code(KeyCodes.escape)], to: .squareRoot)
    k.assign([.letter("y", .control), .char("\u{1b}", .command)], to: .squareRoot)
    settings.setKeyCustomization(k)
    d.select(.squareRoot)
    #expect(d.currentKeys == ["⌘R"])
    _ = press([Keys.letter("y", .control)], in: d)
    d.assign()
    #expect(d.currentKeys == ["⌘R", "⌃Y"])
}

/// The dialog refuses a second key exactly when the editor cannot take it: each key with each modifier, on four layouts.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theDialogTakesEachSecondKeyThatWorksAndNoOther() throws {
    let menu = MainMenu.make(), first = KeyStroke.letter("y", .control)
    for name in ["U.S.", "German", "French", "Hebrew"] {
        let layout = name == "U.S." ? KeyLayout.us : try Layouts.named(name)
        let start = try #require(Layouts.input(for: first, on: layout))
        var refused = 0
        for code in UInt16(0)..<128 {
            for m in UInt8(0)..<16 {
                let modifiers = KeyStroke.Modifiers(rawValue: m), typed = code == KeyCodes.escape ? "\u{1b}" : ""
                let second = layout.keys[code] != nil ? Layouts.press(code, modifiers, on: layout)
                    : KeyInput(keyCode: code, modifiers: modifiers, characters: typed, charactersIgnoringModifiers: typed, layout: layout)
                let strokes = KeyBindingTable.standard.strokes(for: [start, second])
                var table = KeyBindingTable.standard // as if it was assigned
                table.bindings.append(KeyBinding(strokes, .squareRoot))
                var matcher = KeySequenceMatcher(table: table)
                let works = [start, second].map { matcher.feed($0) } == [.pending, .command(.squareRoot)]
                let isRefused = KeyBindingTable.standard.use(of: strokes, menu: menu)?.blocksAssign == true
                #expect(works != isRefused, "\(name) \(code) \(m) \(PaletteShortcuts.format(strokes))")
                if isRefused { refused += 1 }
            }
        }
        #expect(refused >= 16 + 12, "\(name): Esc, and the menu keys")
    }
}
