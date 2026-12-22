// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
import MathCore
import MathExport
@testable import EditorUI

// #249: Workspace Preferences > Allow TeX language entry from the keyboard.

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

@MainActor
private func type(_ v: EquationView, _ s: String) {
    for ch in s { v.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func texEntryStartsWithBackslashAndEndsWithReturn() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let v = c.equationView
    // Off (the default): a backslash is a character.
    type(v, "\\")
    #expect(v.state.equation.linearText == "\\" && v.texEntry == nil)
    v.state = EditorState()
    var w = settings.workspacePreferences
    w.allowTeXEntry = true
    settings.setWorkspacePreferences(w)
    type(v, "x+")
    type(v, "\\frac{a}{b}")
    #expect(v.texEntry == "\\frac{a}{b}", "collected, not inserted yet")
    #expect(c.statusText.contains("TeX: \\frac{a}{b}"))
    #expect(v.state.equation.linearText == "x+")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(v.texEntry == nil)
    #expect(v.state.equation.linearText == "x+(a)/(b)")
    // Delete takes back a character; Escape cancels.
    type(v, "\\al")
    v.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
    #expect(v.texEntry == "\\a")
    v.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(v.texEntry == nil && v.state.equation.linearText == "x+(a)/(b)")
    // One undo step takes the whole entry back.
    type(v, "\\alpha")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(v.state.equation.linearText.hasSuffix("α"))
    v.undo(nil)
    #expect(v.state.equation.linearText == "x+(a)/(b)")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func pastedTeXIsReadWhenTeXEntryIsOn() throws {
    let settings = fresh()
    _ = NSApplication.shared
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let c = EditorWindowController(host: StandaloneHost(pasteboard: pb), settings: settings)
    pb.clearContents()
    pb.setString("x^2", forType: .string)
    c.equationView.paste(nil)
    #expect(c.equationView.state.equation.linearText == "x^2", "off: the characters")
    var w = settings.workspacePreferences
    w.allowTeXEntry = true
    settings.setWorkspacePreferences(w)
    c.equationView.state = EditorState()
    c.equationView.paste(nil)
    #expect(c.equationView.state.equation.linearText == "x^(2)")
    let d = WorkspacePreferencesDialog(settings: settings)
    d.show(on: nil)
    #expect(d.texEntryBox.title == "Allow TeX language entry from the keyboard" && d.texEntryBox.state == .on)
    d.pressCancel()
}

/// #305: TeX that ends with a sum, integral or product leaves the insertion point at the end of
/// its operand, as inserting the template does; Cmd+E (superscript) then raises the operand's
/// last character, not the whole operator.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func texEntryEndingWithABigOperatorLeavesTheCaretInItsOperand() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let v = c.equationView
    var w = settings.workspacePreferences
    w.allowTeXEntry = true
    settings.setWorkspacePreferences(w)
    type(v, "\\sum_{i=1}^{n} i")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(v.state.cursor.path == SlotPath([.init(item: 0, slot: 0)]))
    #expect(v.state.cursor.index == 1)
    v.perform(EditorCommand.superscript)
    type(v, "2")
    let sum = try #require(v.state.equation.root.items.first?.template)
    #expect(sum.slots[0].linearText == "i^(2)")
    #expect(v.state.equation.root.items.count == 1, "nothing after the operator")
    // TeX that ends with something else keeps the caret after it.
    v.state = EditorState()
    type(v, "\\frac{a}{b}")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(v.state.cursor.path == .root && v.state.cursor.index == 1)
}

// #499: a TeX entry that is still open when the equation leaves the editor.

@MainActor
private final class TeXHost: EquationHost {
    var committed: [Equation] = []
    var removed = 0
    var returnTitle: String { "Close and Return to Test" }
    let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    func load() -> Equation? { nil }
    func commit(_ pdf: EquationPDF) async throws { committed.append(try #require(PDFReader.read(pdf.data)).equation) }
    func removeEquation() async throws { removed += 1 }
}

/// An open editor that takes TeX, with `typed` in it.
@MainActor
private func editorTakingTeX(_ typed: String, name: String = #function) -> (EditorWindowController, TeXHost) {
    let settings = fresh(name)
    var w = settings.workspacePreferences
    w.allowTeXEntry = true
    settings.setWorkspacePreferences(w)
    let host = TeXHost()
    let c = EditorWindowController(host: host, settings: settings)
    c.showWindow(nil)
    type(c.equationView, typed)
    return (c, host)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: [("\\frac{a}{b}", "(a)/(b)"), ("x=\\alpha", "x=α")])
func closeTakesACompleteTeXEntry(_ typed: String, _ expected: String) async {
    let (c, host) = editorTakingTeX(typed)
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(host.committed.map(\.linearText) == [expected])
    #expect(host.removed == 0, "the picture was taken out of the document")
    #expect(!c.isOpen)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func updateTakesACompleteTeXEntry() async {
    let (c, host) = editorTakingTeX("\\frac{a}{b}")
    let update = NSMenuItem(title: "Update", action: #selector(EditorWindowController.updateHost(_:)), keyEquivalent: "s")
    #expect(c.validateMenuItem(update), "the TeX entry is something to put in")
    c.updateHost(nil)
    await c.commitTask?.value
    #expect(host.committed.map(\.linearText) == ["(a)/(b)"])
    #expect(c.isOpen && c.equationView.texEntry == nil)
    c.window?.performClose(nil)
    await c.commitTask?.value
}

/// TeX that would not come back as typed keeps the editor open: nothing goes to the document, nothing is
/// lost, and the status bar says why and what to do.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: [("\\frac{a", "not complete"), ("\\foo", "\\foo is not known")])
func closeWithTeXThatCannotBeReadKeepsTheEditorOpen(_ typed: String, _ says: String) async {
    let (c, host) = editorTakingTeX("x" + typed)
    for _ in 0..<2 { // the second close is the same: no TeX is dropped because the user presses again
        c.window?.performClose(nil)
        await c.commitTask?.value
        #expect(c.isOpen && c.equationView.texEntry == typed)
        #expect(c.statusLabel.stringValue.contains(says) && c.statusLabel.stringValue.contains("Esc"))
        #expect(c.statusLabel.stringValue.hasSuffix(typed), "the TeX is still to be seen")
    }
    c.updateHost(nil)
    await c.commitTask?.value
    #expect(host.committed.isEmpty && host.removed == 0)
    // The next key ends the message.
    type(c.equationView, "a")
    #expect(c.statusLabel.stringValue.contains("TeX: \(typed)a") && !c.statusLabel.stringValue.contains("Esc"))
    c.equationView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(host.committed.map(\.linearText) == ["x"] && !c.isOpen)
}

/// An equation that has no room for the TeX: the entry stays.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aTeXEntryThatDoesNotFitIsNotDropped() {
    let (c, _) = editorTakingTeX("")
    let v = c.equationView
    while v.perform(EditCommand.insertTemplate(.squareRoot)) {}
    type(v, "\\sqrt{a}")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(v.texEntry == "\\sqrt{a}")
    c.window?.performClose(nil)
    #expect(c.isOpen && c.statusLabel.stringValue.contains("no room"))
    v.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    v.load(.init())
    c.window?.performClose(nil)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func copyTakesAnOpenTeXEntry() throws {
    func copied(_ typed: String, _ copy: (EditorWindowController) -> Void) -> (NSPasteboard, EditorWindowController) {
        let (c, host) = editorTakingTeX(typed)
        copy(c)
        return (host.copyPasteboard, c)
    }
    let (picture, c) = copied("x=\\alpha") { $0.equationView.copy(nil) }
    #expect(PDFReader.read(try #require(picture.data(forType: .pdf)))?.equation.linearText == "x=α")
    #expect(c.equationView.texEntry == nil)
    #expect(copied("x=\\alpha") { $0.copyAsLaTeX(nil) }.0.string(forType: .string)?.contains("\\alpha") == true)
    #expect(copied("x=\\alpha") { $0.copyAsMathML(nil) }.0.string(forType: .string)?.contains("α") == true)
    // TeX that cannot be read stays, and nothing is copied.
    let (nothing, open) = copied("x=\\frac{a") { $0.equationView.copy(nil); $0.copyAsLaTeX(nil); $0.copyAsMathML(nil) }
    #expect(nothing.types?.isEmpty != false && open.equationView.texEntry == "\\frac{a")
    // Only a TeX entry: the menu items are on.
    let (only, _) = editorTakingTeX("\\alpha")
    let latex = NSMenuItem(title: "", action: #selector(EditorWindowController.copyAsLaTeX(_:)), keyEquivalent: "")
    let copy = NSMenuItem(title: "", action: #selector(EquationView.copy(_:)), keyEquivalent: "")
    #expect(only.validateMenuItem(latex) && only.equationView.validateMenuItem(copy))
}

/// #545: TeX with more lines keeps them when it is pasted into an open entry, so that a comment ends where its line ends.
/// In one line a % is a percent sign, typed or pasted, and it stays one when the other part brings a second line.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aPasteIntoTheTeXEntryKeepsItsLines() throws {
    let (c, host) = editorTakingTeX("\\alpha ")
    let v = c.equationView
    func paste(_ s: String) {
        host.copyPasteboard.clearContents()
        host.copyPasteboard.setString(s, forType: .string)
        v.paste(nil)
    }
    func result() -> String {
        v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        defer { v.state = EditorState() }
        return v.state.equation.linearText
    }
    paste("+b % the sum\r\n+c % and c\n")
    #expect(v.texEntry == "\\alpha +b % the sum\n+c % and c\n")
    // The status bar has one line: a new line shows as a sign, and Delete takes it back like each other character.
    #expect(c.statusText.contains("TeX: \\alpha +b % the sum↵+c % and c↵"), "\(c.statusText)")
    v.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
    #expect(v.texEntry == "\\alpha +b % the sum\n+c % and c" && c.statusText.contains("+c % and c") && !c.statusText.contains("c↵"))
    paste("\n")
    type(v, "+d")
    #expect(result() == "α+b+c+d")
    // One line, with the new line at its end.
    type(v, "\\beta ")
    paste("50% of x\n")
    type(v, "+1")
    #expect(v.texEntry == "\\beta 50% of x +1" && result() == "β50%ofx+1")
    type(v, "\\beta 50%+20\\%")
    paste("a % c\n+b")
    #expect(v.texEntry == "\\beta 50\\%+20\\%a % c\n+b" && result() == "β50%+20%a+b", "typed first")
    type(v, "\\beta ")
    paste("a % c\n+b")
    paste("+50% x")
    #expect(result() == "βa+b+50%x", "one line after more")
}

/// Cmd+V, Cmd+Z and Cmd+A work on the TeX entry, not on the equation behind it.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func pasteUndoAndSelectAllWorkOnTheOpenTeXEntry() throws {
    let (c, host) = editorTakingTeX("x=\\frac{a}")
    let v = c.equationView, pb = host.copyPasteboard
    pb.clearContents()
    pb.setString("{\\beta\nc}", forType: .string)
    v.paste(nil)
    #expect(v.texEntry == "\\frac{a}{\\beta\nc}" && v.state.equation.linearText == "x=")
    v.undo(nil)
    #expect(v.texEntry == nil && v.state.equation.linearText == "x=", "the entry goes, the equation stays")
    let redo = NSMenuItem(title: "", action: #selector(EquationView.redo(_:)), keyEquivalent: "")
    #expect(v.validateMenuItem(redo))
    v.redo(nil)
    #expect(v.texEntry == "\\frac{a}{\\beta\nc}")
    // An equation cannot go into TeX: the TeX goes in first, then the equation.
    EquationClipboard.write(try PDFWriter.make(Equation(root: Slot(text: "z"))), to: pb)
    v.paste(nil)
    #expect(v.texEntry == nil && v.state.equation.linearText == "x=(a)/(βc)z")
    type(v, "+\\pi")
    #expect(!v.validateMenuItem(NSMenuItem(title: "", action: #selector(EquationView.cut(_:)), keyEquivalent: "")))
    v.selectAll(nil)
    #expect(v.texEntry == nil && v.state.selection == 0..<6)
    // After another change there is no TeX to bring back.
    type(v, "\\pi")
    v.undo(nil)
    type(v, "q")
    #expect(!v.validateMenuItem(redo))
}

// #547: a command from the toolbar or a menu while a TeX entry is open.

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aToolbarPickEndsTheTeXEntryFirst() throws {
    let (c, _) = editorTakingTeX("x+\\alpha")
    let v = c.equationView
    let toolbar = try #require(c.paletteToolbar)
    let fraction = try #require(PaletteCatalog.allItems.first { $0.action == .command(.fraction) })
    let expression = try #require(PaletteCatalog.allItems.first { if case .expression = $0.action { true } else { false } })
    toolbar.onPick?(fraction)
    #expect(v.texEntry == nil && v.state.equation.linearText == "x+α()/()")
    type(v, "a")
    #expect(v.state.equation.linearText == "x+α(a)/()", "the insertion point is in the fraction")
    // The TeX and the command are two undo steps.
    v.undo(nil)
    v.undo(nil)
    #expect(v.state.equation.linearText == "x+α")
    v.undo(nil)
    #expect(v.state.equation.linearText == "x+")
    v.redo(nil)
    v.redo(nil)
    #expect(v.state.equation.linearText == "x+α()/()")
    // A cell of the tabbed bar.
    v.load(.init())
    type(v, "\\beta")
    toolbar.onPick?(expression)
    #expect(v.texEntry == nil && v.state.equation.linearText.hasPrefix("β") && v.state.equation.root.items.count > 1)
}

/// The commands of the menus, as the menu items send them.
@MainActor
private let menuCommands: [(String, (EditorWindowController) -> Void)] = {
    func item(_ tag: Int) -> NSMenuItem {
        let i = NSMenuItem()
        i.tag = tag
        return i
    }
    return [
        ("Style", { $0.equationView.setStyleFromMenu(item(1)) }), ("Style > Other", { $0.otherStyle(nil) }),
        ("Size", { $0.equationView.setSizeFromMenu(item(1)) }), ("Size > Other", { $0.otherSize(nil) }),
        ("Smaller", { $0.equationView.makeSmaller(nil) }), ("Larger", { $0.equationView.makeLarger(nil) }),
        ("Reset Smaller/Larger", { $0.equationView.resetSmallerLarger(nil) }),
        ("Color", { $0.equationView.setColorFromMenu(item(1)) }), ("Color > Other", { $0.equationView.otherColor(nil) }),
        ("Align Left", { $0.equationView.alignLeft(nil) }), ("Align At Top", { $0.equationView.alignAtTop(nil) }),
        ("Add Row", { $0.equationView.addRowAbove(nil) }), ("Change Matrix", { $0.equationView.changeMatrix(nil) }),
        ("Line Spacing", { $0.equationView.lineSpacing(nil) }), ("Fence Alignment", { $0.equationView.fenceAlignment(nil) }),
        ("Inline Equation", { $0.equationView.toggleInlineEquation(nil) }), ("Reset Nudge", { $0.equationView.resetNudge(nil) }),
    ]
}()

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func eachMenuCommandEndsTheTeXEntryFirst() {
    for (name, run) in menuCommands {
        let (c, _) = editorTakingTeX("\\frac{a}{b}")
        let v = c.equationView
        var dialogs: [String] = []
        v.colorPrompt = { _ in dialogs.append(v.state.equation.linearText); return nil }
        v.fenceAlignmentPrompt = { _, _ in dialogs.append(v.state.equation.linearText); return nil }
        run(c)
        #expect(v.texEntry == nil && v.state.equation.linearText == "(a)/(b)", "\(name)")
        #expect(dialogs.allSatisfy { $0 == "(a)/(b)" }, "\(name): the dialog comes after the TeX")
        c.openDialog?.pressCancel()

        // TeX that is not complete: as at a close. Nothing changes, no dialog, and the status bar says why.
        v.load(.init())
        dialogs = []
        type(v, "\\frac{a")
        let before = v.state
        run(c)
        #expect(v.texEntry == "\\frac{a" && v.state == before && dialogs.isEmpty && c.openDialog == nil, "\(name)")
        #expect(c.statusLabel.stringValue.contains("not complete"), "\(name)")
        c.closeWithoutCommit()
    }
}

/// The color, the style and the size are for what comes next, not for the TeX.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aColorChosenInATeXEntryIsForTheNextText() {
    let (c, _) = editorTakingTeX("\\alpha")
    let v = c.equationView, red = EquationColor(red: 255, green: 0, blue: 0)
    v.applyColor(red)
    type(v, "x")
    #expect(v.state.equation.root.items.map { $0.char?.color } == [nil, red])
}

/// A tab of the toolbar changes nothing in the equation, so the TeX stays open.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aToolbarTabKeepsTheTeXEntryOpen() {
    let (c, _) = editorTakingTeX("\\frac{a")
    #expect(c.equationView.perform(EditorCommand.bringTabToFront(1)))
    #expect(c.equationView.texEntry == "\\frac{a" && c.equationView.texNote == nil)
}
