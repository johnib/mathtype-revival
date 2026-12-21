import AppKit
import Foundation
import Testing
import MathCore
@testable import EditorUI

// #249: Workspace Preferences > Allow TeX language entry from the keyboard.

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    let suite = "MTRTests.\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    return EditorSettings(defaults: UserDefaults(suiteName: suite)!)
}

@MainActor
private func type(_ v: EquationView, _ s: String) {
    for ch in s { v.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
}

@MainActor
@Test func texEntryStartsWithBackslashAndEndsWithReturn() throws {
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
@Test func pastedTeXIsReadWhenTeXEntryIsOn() throws {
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
