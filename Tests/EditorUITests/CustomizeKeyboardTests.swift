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
