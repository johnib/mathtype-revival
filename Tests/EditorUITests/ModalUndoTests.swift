import AppKit
import Foundation
import Testing
@testable import EditorUI

// #382: in a dialog (an alert run modally), one Cmd+Z undid every edit since the dialog opened.
// A text field's editor keeps its edits in the field's own undo manager (AppKit's
// NSCellUndoManager), not the window's. An undo manager closes its group at the end of each
// event only in its run loop modes, [.default] by default; a modal session runs in
// .modalPanel, so the group never closed and every edit went into it.

/// A real text field and its field editor, edited with the run loop in the modal mode, as in
/// a dialog: two edits, each followed by one pass of the run loop (one event each), then one
/// undo. The window is never shown. (A real `NSApp.beginModalSession` in the test process ends
/// the whole EditorUITests run, so the run loop runs in the modal mode directly.)
@MainActor
private func undoOnceAfterTwoEdits() throws -> (afterUndo: String, editorUsesWindowUM: Bool) {
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60),
                        styleMask: [.titled], backing: .buffered, defer: false)
    let field = NSTextField(string: "#000000")
    field.frame = NSRect(x: 10, y: 10, width: 150, height: 22)
    panel.contentView?.addSubview(field)
    ModalUndo.install()
    ModalUndo.modalWindow = { panel }
    defer { ModalUndo.modalWindow = { NSApp?.modalWindow } }
    #expect(panel.makeFirstResponder(field))
    let editor = try #require(panel.firstResponder as? NSTextView, "the field editor")
    func pass() { RunLoop.current.run(mode: .modalPanel, before: Date().addingTimeInterval(0.02)) }
    pass()
    // Edit 1: type.
    editor.selectAll(nil)
    editor.insertText("abc", replacementRange: editor.selectedRange())
    pass()
    // Edit 2: delete it all (as Cmd+A, Cmd+X does, without the clipboard).
    editor.selectAll(nil)
    editor.delete(nil)
    pass()
    #expect(editor.string == "")
    let um = try #require(editor.undoManager)
    um.undo()
    return (editor.string, um === panel.undoManager)
}

@MainActor
@Test(.noVisibleWindows) func oneUndoInADialogFieldUndoesOnlyTheLastEdit() throws {
    let r = try undoOnceAfterTwoEdits()
    #expect(r.afterUndo == "abc", "the delete is undone, not the typing too")
    #expect(!r.editorUsesWindowUM, "the field has an undo manager of its own")
}

/// Text views in dialogs (Report a Bug) use the window's undo manager: it gets the modal mode too.
@MainActor
@Test(.noVisibleWindows) func theDialogWindowsUndoManagerClosesGroupsInTheModalMode() throws {
    let alert = AppAlert.make()
    #expect(alert.window.undoManager?.runLoopModes.contains(.modalPanel) == true)
}
