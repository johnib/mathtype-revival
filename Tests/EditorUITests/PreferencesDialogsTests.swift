// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
import MathCore
import MathExport
@testable import EditorUI

// #222: Preferences > Cut and Copy, Functions Recognized, Workspace; Equation Preferences >
// Load from File… / Save to File….

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

/// A controller on a private pasteboard: tests do not touch the user's clipboard.
@MainActor
private func controller(_ settings: EditorSettings) -> (EditorWindowController, NSPasteboard) {
    _ = NSApplication.shared
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    return (EditorWindowController(host: StandaloneHost(pasteboard: pb), settings: settings), pb)
}

@MainActor
private func type(_ v: EquationView, _ s: String) {
    v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func preferencesMenuHasTheDialogsAndTheFileItems() throws {
    let prefs = try #require(MainMenu.make().item(withTitle: "Preferences")?.submenu)
    #expect(prefs.items.map(\.title) == ["Cut and Copy Preferences…", "Functions Recognized…", "Workspace Preferences…",
                                         "Customize Keyboard…", "Equation Preferences", "", "Privacy…"]) // #316
    let eq = try #require(prefs.item(withTitle: "Equation Preferences")?.submenu)
    #expect(eq.items.map(\.title) == ["Load from Default Settings…", "Load from Preferences for New Equations",
                                      "Load from File…", "Save to Preferences for New Equations", "Save to File…"])
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func functionsRecognizedChangesTheListTheLayoutUses() throws {
    let settings = fresh()
    let (c, pb) = controller(settings)
    defer { pb.releaseGlobally() }
    type(c.equationView, "erfx")
    #expect(c.equationView.row.runs[0].style == .variable)
    let d = FunctionsRecognizedDialog(settings: settings)
    d.show(on: nil)
    #expect(d.names.contains("sin") && d.factoryButton.title == "Reset")
    d.newField.stringValue = "log2"
    #expect(!d.addNewFunction(), "digits are not allowed")
    d.newField.stringValue = "erf"
    #expect(d.addNewFunction() && d.names.contains("erf"))
    d.table.selectRowIndexes([d.names.firstIndex(of: "sin")!], byExtendingSelection: false)
    d.removeSelected()
    #expect(!d.names.contains("sin"))
    d.pressOK()
    #expect(settings.functionNames.contains("erf") && !settings.functionNames.contains("sin"))
    #expect(EditorSettings(defaults: settings.defaults).functionNames == settings.functionNames, "kept")
    #expect(c.equationView.row.runs.prefix(3).allSatisfy { $0.style == .function }, "erf is upright now")
    // Copy as LaTeX: a name TeX does not know is \mathrm.
    c.copyAsLaTeX(nil)
    #expect(pb.string(forType: .string) == "\\mathrm{erf}x")
    // Reset: the factory list.
    d.show(on: nil)
    d.pressFactorySettings()
    d.pressOK()
    #expect(settings.functionNames == AutoStyle.functionNames)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func cutAndCopyPreferencesPutATranslationOnTheClipboardThatPastesBack() throws {
    let settings = fresh()
    let (c, pb) = controller(settings)
    defer { pb.releaseGlobally() }
    let v = c.equationView
    type(v, "x+1")
    let d = CutCopyPreferencesDialog(settings: settings)
    d.show(on: nil)
    #expect(d.equationRadio.state == .on && d.includeDataBox.state == .on && d.includeNameBox.state == .off)
    // The radio's action (performClick on this radio ended the whole test process here).
    d.radioChanged(d.translationRadio)
    #expect(d.translationRadio.state == .on && d.equationRadio.state == .off)
    d.translatorPopup.selectItem(withTitle: "LaTeX")
    d.includeNameBox.state = .on
    d.pressOK()
    v.copy(nil)
    let text = try #require(pb.string(forType: .string))
    let lines = text.components(separatedBy: "\n")
    #expect(lines.count == 3)
    #expect(lines[0].hasPrefix("% Translator: LaTeX") && lines[1] == "x+1" && lines[2].hasPrefix("% MTRV1B64:"))
    #expect(pb.data(forType: .pdf) == nil, "the translation, not the picture")
    // Paste reads the equation back from the data line.
    v.selectAll(nil)
    v.paste(nil)
    #expect(v.state.equation.linearText == "x+1")
    // MathML, without the data.
    var p = CopyPreferences()
    p.format = .mathML
    p.includeEquationData = false
    let mml = try #require(p.text(for: Equation(root: Slot(text: "y"))))
    #expect(mml.hasPrefix("<math") && !mml.contains("MTRV1B64"))
    // The equation object: no text.
    #expect(CopyPreferences().text(for: Equation(root: Slot(text: "y"))) == nil)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func workspacePreferencesChangeTheCaretAndColors() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let v = c.equationView
    #expect(v.caretRect.width == 1)
    let d = WorkspacePreferencesDialog(settings: settings)
    d.show(on: nil)
    #expect(d.insertionPointPopup.titleOfSelectedItem == "Small")
    d.insertionPointPopup.selectItem(withTitle: "Large")
    d.emptySlotPopup.selectItem(withTitle: "Medium")
    d.selectionWell.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    d.pressOK()
    #expect(settings.workspacePreferences.insertionPoint == .large)
    #expect(settings.workspacePreferences.selectionColor == EquationColor(red: 255, green: 0, blue: 0))
    #expect(v.caretRect.width == 3 && v.caretBaseRect.height == 3)
    #expect(EditorSettings(defaults: settings.defaults).workspacePreferences.emptySlot == .medium, "kept")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func equationPreferencesSaveToAndLoadFromAFile() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    var sizes = settings.sizes
    sizes.fullPoints = 18
    settings.setSizes(sizes)
    var styles = settings.styles
    styles[.text] = StyleFont("Courier", bold: true)
    settings.setStyles(styles)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("prefs-\(UUID().uuidString).mtrprefs")
    defer { try? FileManager.default.removeItem(at: url) }
    c.savePreferencesPrompt = { url }
    c.savePreferencesToFile(nil)
    #expect(FileManager.default.fileExists(atPath: url.path))
    settings.loadFactory()
    settings.saveForNewEquations()
    #expect(settings.sizes.fullPoints == 12)
    c.openPreferencesPrompt = { url }
    c.loadPreferencesFromFile(nil)
    #expect(settings.sizes.fullPoints == 18 && settings.styles[.text] == StyleFont("Courier", bold: true))
    #expect(EditorSettings(defaults: settings.defaults).sizes.fullPoints == 18, "for new equations too")
    // Not a preferences file.
    #expect(throws: EditorSettings.PreferencesFileError.self) { try settings.loadPreferencesFile(Data("{}".utf8)) }
}
