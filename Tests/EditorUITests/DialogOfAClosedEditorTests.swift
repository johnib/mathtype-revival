// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #565: a Define panel is a window of its own beside the editor. It stayed open when the editor closed, and its OK
// changed the next equation.

/// The dialogs that belong to an editor.
private let actions: [Selector] = [
    #selector(EditorWindowController.defineStyles(_:)), #selector(EditorWindowController.defineSizes(_:)),
    #selector(EditorWindowController.defineSpacing(_:)), #selector(EditorWindowController.otherStyle(_:)),
    #selector(EditorWindowController.otherSize(_:)), #selector(EditorWindowController.otherZoom(_:)),
    #selector(EditorWindowController.cutCopyPreferences(_:)), #selector(EditorWindowController.functionsRecognized(_:)),
    #selector(EditorWindowController.workspacePreferences(_:)), #selector(EditorWindowController.editColorMenu(_:)),
    #selector(EditorWindowController.customizeKeyboard(_:)),
]

@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: actions, [false, true])
func anEditorThatClosesTakesItsDialogWithIt(action: Selector, fastInsert: Bool) throws {
    let settings = EditorSettings(defaults: testDefaults(#function))
    let c = EditorWindowController(host: StandaloneHost(), settings: settings, keepsHostInFront: fastInsert)
    c.showWindow(nil)
    _ = c.perform(action, with: nil)
    let dialog = try #require(c.openDialog)
    var closed = 0, applied = 0
    let own = dialog.onClose
    dialog.onClose = { closed += 1; own?() }
    dialog.onApplied = { applied += 1 }
    c.closeWithoutCommit()
    #expect(!c.isOpen && c.openDialog == nil)
    #expect(closed == 1, "\(dialog.panel.title) stays")
    #expect(applied == 0, "a close is a Cancel")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aValueInAnOpenDefinePanelIsDroppedWithTheEditor() async throws {
    let settings = EditorSettings(defaults: testDefaults(#function))
    let c = EditorWindowController(host: StandaloneHost(), settings: settings)
    c.showWindow(nil)
    c.equationView.load(Equation(root: Slot(text: "x")))
    c.defineSizes(nil)
    let panel = try #require(c.openDialog as? DefineSizesDialog)
    panel.fields[.full]?.stringValue = "24"
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(!c.isOpen && c.openDialog == nil)
    #expect(settings.sizes.fullPoints == 12 && settings.equationSizes.full == 12)
    // The next editor opens its own.
    let next = EditorWindowController(host: StandaloneHost(), settings: settings)
    next.showWindow(nil)
    next.defineSizes(nil)
    #expect((next.openDialog as? DefineSizesDialog)?.fields[.full]?.stringValue == "12")
    next.closeWithoutCommit()
}

/// An editor that stays open because its TeX is not complete keeps its panel.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aCloseThatIsRefusedKeepsTheDialog() {
    let settings = EditorSettings(defaults: testDefaults(#function))
    var p = settings.workspacePreferences
    p.allowTeXEntry = true
    settings.setWorkspacePreferences(p)
    let c = EditorWindowController(host: StandaloneHost(), settings: settings)
    c.showWindow(nil)
    c.defineSizes(nil)
    c.equationView.insertText("\\", replacementRange: NSRange(location: NSNotFound, length: 0))
    for ch in "frac{a" { c.equationView.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    c.window?.performClose(nil)
    #expect(c.isOpen && c.openDialog != nil)
    c.closeWithoutCommit()
    #expect(c.openDialog == nil)
}

// #579: the editor hides and does not close. A Define panel stayed on the screen, over Pages.

/// An editor with an equation and an open Define Sizes, in which 24 is typed.
@MainActor
private func editorWithAPanel(_ host: any EquationHost, fastInsert: Bool, _ name: String = #function) throws -> (EditorWindowController, DefineSizesDialog) {
    let c = EditorWindowController(host: host, settings: EditorSettings(defaults: testDefaults(name)), keepsHostInFront: fastInsert)
    c.showWindow(nil)
    c.equationView.load(Equation(root: Slot(text: "x")))
    c.defineSizes(nil)
    let panel = try #require(c.openDialog as? DefineSizesDialog)
    panel.fields[.full]?.stringValue = "24"
    return (c, panel)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: [false, true])
func aParkedEditorTakesItsDialogWithIt(fastInsert: Bool) throws {
    let (c, panel) = try editorWithAPanel(StandaloneHost(), fastInsert: fastInsert)
    var applied = 0
    panel.onApplied = { applied += 1 }
    c.park()
    #expect(c.isParked && c.openDialog == nil && applied == 0 && c.settings.sizes.fullPoints == 12)
    // Back with its equation and no panel.
    c.showWindow(nil)
    #expect(c.openDialog == nil && c.equationView.state.equation.linearText == "x")
    c.closeWithoutCommit()
}

/// Close and Return: the panel is away before the insert starts, and it does not come back with an editor whose insert failed.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: [false, true])
func thePanelIsAwayDuringTheInsertOfAClose(fastInsert: Bool) async throws {
    let host = GatedHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let (c, _) = try editorWithAPanel(host, fastInsert: fastInsert)
    c.window?.performClose(nil)
    #expect(c.openDialog == nil && host.started == 0)
    while host.started == 0 { await Task.yield() }
    host.releaseAll()
    await c.commitTask?.value

    let failing = CommitFlowTests.FailingHost()
    defer { failing.copyPasteboard.releaseGlobally() }
    let (f, _) = try editorWithAPanel(failing, fastInsert: fastInsert)
    f.window?.performClose(nil)
    await f.commitTask?.value
    #expect(f.isOpen && f.openDialog == nil && f.settings.sizes.fullPoints == 12)
    f.closeWithoutCommit()
}

/// Update: the editor stays, and so does the panel with what the user typed.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: [false, true])
func anUpdateKeepsThePanel(fastInsert: Bool) async throws {
    let host = GatedHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let (c, panel) = try editorWithAPanel(host, fastInsert: fastInsert)
    c.updateHost(nil)
    while host.started == 0 { await Task.yield() }
    #expect(c.isOpen && c.openDialog === panel)
    host.releaseAll()
    await c.commitTask?.value
    #expect(c.isOpen && c.openDialog === panel && panel.fields[.full]?.stringValue == "24")
    panel.pressOK()
    #expect(c.settings.sizes.fullPoints == 24)
    c.closeWithoutCommit()
}
