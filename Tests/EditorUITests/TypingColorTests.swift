// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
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
