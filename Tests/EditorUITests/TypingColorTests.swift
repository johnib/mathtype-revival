// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
@testable import EditorUI

// #504: the default color and the ways to put in new text.

private let red = EquationColor(red: 255, green: 0, blue: 0)

@MainActor
private func editorInRed(_ name: String = #function) -> EditorWindowController {
    let settings = EditorSettings(defaults: testDefaults(name))
    settings.setColorMenu(settings.menuColors, defaultColor: red)
    let host = StandaloneHost(pasteboard: NSPasteboard(name: .init("mtr-test-\(UUID().uuidString)")))
    return EditorWindowController(host: host, settings: settings)
}

@MainActor
private func type(_ v: EquationView, _ s: String) {
    for ch in s { v.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
}

/// True when every character and template is red.
private func allRed(_ s: EditorState) -> Bool {
    Slot(items: s.equation.root.items).colored(red).items == s.equation.root.items && !s.equation.root.items.isEmpty
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theDefaultColorStaysAfterAClickAndAfterUndo() {
    let c = editorInRed(), v = c.equationView
    let e = NSEvent.mouseEvent(with: .leftMouseDown, location: v.convert(NSPoint(x: 100, y: 50), to: nil), modifierFlags: [],
                               timestamp: 0, windowNumber: c.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    v.mouseDown(with: e)
    #expect(c.statusText.hasSuffix("Red"))
    type(v, "a")
    v.undo(nil)
    type(v, "b")
    #expect(allRed(v.state) && v.state.equation.linearText == "b")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func symbolsExpressionsTeXAndPastedTextAreNewText() {
    let c = editorInRed(), v = c.equationView
    v.workspacePreferences.allowTeXEntry = true
    for command: EditorCommand in [.greekCharacter("α"), .symbol("∞", style: .symbol), .styledCharacter("v", .vectorMatrix), .thinSpace] {
        #expect(v.perform(command))
    }
    PaletteRouter.perform(.insert("ℝ", style: .extraMath), on: v)
    let expression = PaletteCatalog.allItems.map(\.action).first { if case .expression = $0 { true } else { false } }
    #expect(PaletteRouter.perform(expression!, on: v))
    type(v, "\\frac{a}{b}")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    v.pasteboard.clearContents()
    v.pasteboard.setString("c", forType: .string)
    v.paste(nil)
    #expect(allRed(v.state), "\(v.state.equation)")
    #expect(v.state.equation.linearText.hasSuffix("(a)/(b)c"))
}

// #540: TeX with colors.

private let blue = EquationColor(red: 0, green: 0, blue: 255)

@MainActor
private func texEditor(typing color: EquationColor?) -> EquationView {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    v.workspacePreferences.allowTeXEntry = true
    v.pasteboard = NSPasteboard(name: .init("mtr-test-\(UUID().uuidString)"))
    if let color { v.applyColor(color) }
    return v
}

@MainActor
private func pasteText(_ s: String, into v: EquationView) {
    v.pasteboard.clearContents()
    v.pasteboard.setString(s, forType: .string)
    v.paste(nil)
}

/// A color of the TeX stays. The rest is new text: it gets the typing color.
@MainActor
@Test(.noVisibleWindows, arguments: [nil, blue])
func texKeepsItsColors(_ typing: EquationColor?) {
    // In a template with a color, black is how Copy as LaTeX writes no color.
    let tex = "a{\\color[RGB]{255,0,0}\\frac{b}{{\\color[RGB]{0,0,0}c}}}{\\color{black}d}\\sqrt{e}"
    var fraction = Template(.fraction, [Slot(items: [.char(Char("b", color: red))]), Slot(text: "c")])
    fraction.color = red
    var root = Template(.squareRoot, [Slot(items: [.char(Char("e", color: typing))])])
    root.color = typing
    let expected: [Item] = [.char(Char("a", color: typing)), .template(fraction), .char(Char("d")), .template(root)]
    let typed = texEditor(typing: typing), pasted = texEditor(typing: typing)
    defer { for v in [typed, pasted] { v.pasteboard.releaseGlobally() } }
    type(typed, tex.replacingOccurrences(of: "a{", with: "\\mathrm{}a{"))
    typed.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(typed.state.equation.root.items == expected)
    pasteText(tex, into: pasted)
    #expect(pasted.state.equation.root.items == expected)
}

@MainActor
@Test(.noVisibleWindows) func copyAsLaTeXOfAColoredEquationPastesWithItsColors() {
    let v = texEditor(typing: nil)
    defer { v.pasteboard.releaseGlobally() }
    let items: [Item] = [.char(Char("y")), .char(Char("x", color: red))]
    pasteText(LaTeXWriter.latex(Equation(root: Slot(items: items))), into: v)
    #expect(v.state.equation.root.items == items)
}

/// A color that is lost is not lost in silence.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aColorThatTeXEntryDoesNotKnowGivesAMessage() {
    let c = editorInRed(), v = c.equationView
    v.workspacePreferences.allowTeXEntry = true
    type(v, "\\color{purple}x")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(v.texEntry == "\\color{purple}x" && v.state.equation.root.items.isEmpty)
    #expect(c.statusLabel.stringValue.hasPrefix("The color purple is not known. Press Return"))
    #expect(!v.completeTeXEntry(), "a close stops too")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(v.texEntry == nil && v.state.equation.linearText == "x" && allRed(v.state), "without the color")
    pasteText("\\color{purple}y", into: v)
    #expect(v.state.equation.linearText == "xy")
    #expect(c.statusLabel.stringValue.contains("without the color purple"))
    type(v, "z")
    #expect(!c.statusLabel.stringValue.contains("purple"))
    pasteText("\\color{red}y", into: v)
    #expect(!c.statusLabel.stringValue.contains("Pasted"))
}
