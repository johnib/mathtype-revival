// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
@testable import EditorUI

// #526: a change in Preferences > Functions Recognized does not change an equation that was made before.

private final class OpenHost: EquationHost {
    let equation: Equation?
    init(_ equation: Equation?) { self.equation = equation }
    var returnTitle: String { "Close and Return to Test" }
    let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    func load() -> Equation? { equation }
    func commit(_ pdf: EquationPDF) async throws {}
}

@MainActor
private func open(_ equation: Equation?, _ settings: EditorSettings) -> EditorWindowController {
    EditorWindowController(host: OpenHost(equation), settings: settings)
}

@MainActor
private func type(_ c: EditorWindowController, _ s: String) {
    c.equationView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
}

@MainActor
private func picture(_ c: EditorWindowController) throws -> (pdf: EquationPDF, equation: Equation) {
    guard case .made(let pdf) = c.currentPicture() else { throw CocoaError(.featureUnsupported) }
    return (pdf, try #require(PDFReader.read(pdf.data)).equation)
}

@MainActor
private func latex(_ c: EditorWindowController) -> String {
    c.copyAsLaTeX(nil)
    return c.host.copyPasteboard.string(forType: .string) ?? ""
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func anOldEquationKeepsItsFunctionNames() throws {
    let settings = EditorSettings(defaults: testDefaults("names526"))
    let names = settings.functionNames
    settings.setFunctionNames(names + ["erf"])
    let first = open(nil, settings)
    type(first, "erfx+sinx+minmodx")
    let made = try picture(first), text = latex(first)

    // One name less and one more, one that the equation has in italic letters.
    settings.setFunctionNames(names + ["minmod"])
    let again = open(made.equation, settings)
    let now = try picture(again)
    #expect(now.pdf.size == made.pdf.size && now.equation == made.equation)
    #expect(latex(again) == text)
    type(again, "+cosx+erfx")
    #expect(latex(again) == text + "+\\cos x+\\mathrm{erf}x", "the rest of the list works in it")

    // A new equation has the new list, and so has the old one when the user asks for it.
    let new = open(nil, settings)
    type(new, "erfx+minmodx")
    #expect(latex(new) == "erfx+\\mathrm{minmod}x")
    let asked = open(made.equation, settings)
    asked.loadPreferencesForNewEquations(nil)
    #expect(latex(asked) != text)
}

/// The dialog shows the list of the app. In the open equation it changes only the names that the user changed.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func functionsRecognizedChangesInTheOpenEquationWhatTheUserChanged() throws {
    let settings = EditorSettings(defaults: testDefaults("names526b"))
    let first = open(nil, settings)
    type(first, "erfx+sinx")
    let made = try picture(first).equation
    settings.setFunctionNames(settings.functionNames.filter { $0 != "sin" } + ["erf"])

    let c = open(made, settings)
    let old = latex(c)
    let d = FunctionsRecognizedDialog(settings: settings)
    d.show(on: nil)
    #expect(d.names.contains("erf") && !d.names.contains("sin"))
    d.pressOK()
    #expect(latex(c) == old, "OK with no change")
    settings.setFunctionNames(settings.functionNamesForNewEquations + ["sup", "zeta"])
    #expect(latex(c) == old && settings.functionNames.contains("zeta") && !settings.functionNames.contains("erf"))
    settings.setFunctionNames(settings.functionNamesForNewEquations.filter { $0 != "erf" })
    settings.setFunctionNames(settings.functionNamesForNewEquations + ["erf"])
    #expect(latex(c) == "\\mathrm{erf}x+\\sin x", "added now, by the user")
}

/// An equation from 0.2.1 or older has no names: the list of the app, as before.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func anEquationWithNoNamesUsesTheListOfTheApp() throws {
    let settings = EditorSettings(defaults: testDefaults("names526c"))
    settings.setFunctionNames(settings.functionNames + ["erf"])
    #expect(latex(open(Equation(root: Slot(text: "erfx")), settings)) == "\\mathrm{erf}x")
}

/// A paste into an empty editor and its undo (#515, #525) take the names too.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func pasteAndUndoTakeTheFunctionNames() throws {
    let settings = EditorSettings(defaults: testDefaults("names526d"))
    let first = open(nil, settings)
    type(first, "erfx")
    first.equationView.copy(nil)
    settings.setFunctionNames(settings.functionNames + ["erf"])
    let c = open(nil, settings)
    c.equationView.pasteboard = first.host.copyPasteboard
    c.equationView.paste(nil)
    #expect(latex(c) == "erfx")
    c.equationView.undo(nil)
    type(c, "erfx")
    #expect(latex(c) == "\\mathrm{erf}x")
}
