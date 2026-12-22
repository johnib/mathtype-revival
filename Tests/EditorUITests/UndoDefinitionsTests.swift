// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathLayout
import Testing
@testable import EditorUI

// #637: the styles, sizes and spacing of the equation are a step of Undo and Redo. Undo took back the last typing and left
// the new sizes.

/// An open editor with "ab" typed in it.
@MainActor
private struct Definitions {
    let e: EditorDriver
    var settings: EditorSettings { e.controller.settings }
    var full: Double { settings.sizes.fullPoints }
    var status: String { e.controller.statusLabel.stringValue }

    init(_ name: String) {
        e = EditorDriver(nil, name)
        e.controller.showWindow(nil)
        e.type("ab")
    }

    func sizes(_ body: (DefineSizesDialog) -> Void) throws {
        e.controller.defineSizes(nil)
        body(try #require(e.controller.openDialog as? DefineSizesDialog))
    }

    func setFull(_ points: String, forNewEquations: Bool = true) throws {
        try sizes { d in
            d.fields[.full]!.stringValue = points
            d.forNewEquationsBox!.state = forNewEquations ? .on : .off
            d.pressOK()
        }
    }

    func isOn(_ title: String) -> Bool {
        let edit = e.menu.item(withTitle: "Edit")!.submenu!
        edit.update()
        return edit.item(withTitle: title)!.isEnabled
    }
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func undoTakesTheSizesBackBeforeTheTyping() throws {
    let d = Definitions("undoSizes"), width = d.e.view.row.width
    try d.setFull("24")
    d.e.type("c")
    #expect(d.status.contains("Full = 24"))
    d.e.cmd("z")
    #expect(d.e.text == "ab" && d.full == 24, "the typing after it is a step of its own")
    d.e.cmd("z")
    #expect(d.e.text == "ab" && d.full == 12 && d.e.view.layoutEngine.sizes.fullPoints == 12 && d.e.view.row.width == width)
    #expect(d.status.contains("Full = 12") && d.isOn("Undo") && d.isOn("Redo"))
    d.e.cmd("z")
    #expect(d.e.text == "" && d.full == 12 && !d.isOn("Undo"))
    d.e.cmd("y"); d.e.cmd("y")
    #expect(d.e.text == "ab" && d.full == 24 && d.e.view.layoutEngine.sizes.fullPoints == 24 && d.status.contains("Full = 24"))
    d.e.cmd("y")
    #expect(d.e.text == "abc" && !d.isOn("Redo"))
    // The preferences for new equations do not go back.
    d.e.cmd("z"); d.e.cmd("z")
    #expect(d.full == 12 && EditorSettings(defaults: d.settings.defaults).sizes.fullPoints == 24)
}

/// Each place that changes the look of the open equation.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func eachChangeOfTheDefinitionsIsAStep() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("undo-\(UUID().uuidString).mtrprefs")
    defer { try? FileManager.default.removeItem(at: file) }
    let other = EditorSettings(defaults: testDefaults("undoOther"))
    other.setSizes({ var t = other.sizes; t.fullPoints = 30; return t }())
    other.setSpacing([.lineSpacing: 200])
    try other.preferencesFileData().write(to: file)
    let changes: [(name: String, change: (EditorWindowController) throws -> Void)] = [
        ("Define Sizes", { $0.defineSizes(nil); let d = $0.openDialog as! DefineSizesDialog; d.fields[.sub]!.stringValue = "70"; d.pressOK() }),
        ("Define Spacing", { $0.defineSpacing(nil); let d = $0.openDialog as! DefineSpacingDialog; d.fields[.lineSpacing]!.stringValue = "180"; d.pressOK() }),
        ("Define Styles", { c in
            c.defineStyles(nil)
            let d = c.openDialog as! DefineStylesDialog
            d.modeChanged(d.advancedButton)
            d.rows[.variable]!.italic.state = .off
            d.pressOK()
        }),
        ("Load from File", { c in c.openPreferencesPrompt = { file }; c.loadPreferencesFromFile(nil) }),
        ("Load from Preferences for New Equations", { c in
            c.settings.defaults.set(other.defaults.data(forKey: EditorSettings.sizesKey), forKey: EditorSettings.sizesKey)
            c.loadPreferencesForNewEquations(nil)
        }),
        ("Functions Recognized", { $0.functionsRecognized(nil); let d = $0.openDialog as! FunctionsRecognizedDialog; d.newField.stringValue = "ab"; d.pressOK() }),
    ]
    for (name, change) in changes {
        let d = Definitions("undo \(name)"), c = d.e.controller
        func look() -> EquationLook { d.e.view.look() }
        let before = look(), eq = c.withDefinitions(d.e.state.equation)
        try change(c)
        let after = look()
        #expect(after != before, "\(name)")
        d.e.cmd("z")
        #expect(look() == before && d.e.text == "ab" && c.withDefinitions(d.e.state.equation) == eq, "\(name)")
        d.e.cmd("y")
        #expect(look() == after && d.e.text == "ab", "\(name)")
        d.e.cmd("z"); d.e.cmd("z")
        #expect(d.e.text == "" && look() == before, "\(name)")
    }
}

/// Apply, Apply and OK in one dialog are one step. Cancel with no Apply, and OK with no change, are none.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func oneUseOfADefineDialogIsOneStep() throws {
    let d = Definitions("undoApply")
    try d.sizes { dialog in
        for points in ["20", "22"] { dialog.fields[.full]!.stringValue = points; dialog.applyPressed(nil) }
        dialog.fields[.full]!.stringValue = "24"
        dialog.pressOK()
    }
    try d.sizes { $0.pressOK() }
    try d.sizes { $0.fields[.full]!.stringValue = "50"; $0.pressCancel() }
    #expect(d.full == 24)
    d.e.cmd("z")
    #expect(d.full == 12 && d.e.text == "ab")
    d.e.cmd("z")
    #expect(d.e.text == "")
    d.e.cmd("y")
    // Back to the first value in the same dialog: nothing to undo.
    try d.sizes { dialog in
        for points in ["20", "12"] { dialog.fields[.full]!.stringValue = points; dialog.applyPressed(nil) }
        dialog.pressCancel()
    }
    d.e.cmd("z")
    #expect(d.e.text == "" && d.full == 12)
    d.e.cmd("y")
    // An edit between two Apply: the panel is beside the editor. Each is a step, in the order of the user.
    try d.sizes { dialog in
        dialog.fields[.full]!.stringValue = "20"
        dialog.applyPressed(nil)
        d.e.view.insertText("c", replacementRange: NSRange(location: NSNotFound, length: 0))
        dialog.fields[.full]!.stringValue = "24"
        dialog.pressOK()
    }
    var seen: [String] = []
    for _ in 0..<4 { d.e.cmd("z"); seen.append("\(d.e.text) \(Int(d.full))") }
    #expect(seen == ["abc 20", "ab 20", "ab 12", " 12"])
}

/// A quit asks as the equation is now: not after an Undo of the only change (#612).
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func anUndoOfTheSizesIsNothingToLose() async throws {
    let d = Definitions("undoUnsaved"), c = d.e.controller
    c.updateHost(nil)
    await c.commitTask?.value
    #expect(!c.hasUnsavedEquation)
    try d.setFull("24", forNewEquations: false)
    #expect(c.hasUnsavedEquation && EditorSettings(defaults: d.settings.defaults).sizes.fullPoints == 12)
    d.e.cmd("z")
    #expect(!c.hasUnsavedEquation && d.e.text == "ab")
    // An Update between the change and its Undo.
    d.e.cmd("y")
    c.updateHost(nil)
    await c.commitTask?.value
    #expect(!c.hasUnsavedEquation)
    d.e.cmd("z")
    #expect(c.hasUnsavedEquation && d.full == 12 && d.e.text == "ab")
}

/// An opened equation brings its own sizes: that is no step.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func openingAnEquationIsNoStep() {
    var equation = Equation(root: Slot(text: "x"))
    equation.sizes = SizeDefinition(full: 18, percent: [:], increment: 1)
    let e = EditorDriver(equation)
    #expect(!e.state.canUndo)
}
