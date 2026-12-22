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
    d.select(.squareRoot)
    d.enterShortcut([.letter("t", .command)])
    d.assign()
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
