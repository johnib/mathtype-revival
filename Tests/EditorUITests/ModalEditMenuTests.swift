import AppKit
import Testing
@testable import EditorUI

// #265: while a modal dialog is up, Edit > Select All, Cut, Copy, Paste, Undo with its keys go
// to the dialog's text field, not to the equation.

@MainActor
@Test func editMenuReachesTheFieldOfAModalDialog() throws {
    let app = NSApplication.shared
    let saved = app.mainMenu
    defer { app.mainMenu = saved }
    let menu = MainMenu.make()
    app.mainMenu = menu
    let c = EditorWindowController()
    c.equationView.insertText("xy", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.bindMenuTargets(in: menu)

    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
    let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 180, height: 22))
    field.stringValue = "#000000"
    panel.contentView!.addSubview(field)
    let edit = try #require(menu.item(withTitle: "Edit")?.submenu)
    let selectAll = try #require(edit.items.first { $0.action == #selector(NSText.selectAll(_:)) })
    // A modal session, as NSAlert.runModal starts one; begin/end does not block the test.
    let session = app.beginModalSession(for: panel)
    defer { app.endModalSession(session); panel.orderOut(nil) }
    _ = app.runModalSession(session)
    panel.makeKey()
    panel.makeFirstResponder(field)
    field.currentEditor()?.selectedRange = NSRange(location: 3, length: 0)
    #expect(app.modalWindow === panel)
    edit.update()
    #expect(selectAll.isEnabled, "Select All is enabled for the dialog's field")
    // What Cmd+A does: the main menu's key equivalent.
    #expect(menu.performKeyEquivalent(with: Keys.letter("a", .command)))
    let selected = field.currentEditor()?.selectedRange
    #expect(selected == NSRange(location: 0, length: 7), "Cmd+A selects the field's text: \(String(describing: selected))")
    #expect(c.equationView.state.selection == nil, "the equation is not selected")
    // Cut and Copy are on for the field's selection (not run here: they write the user's
    // clipboard); the items that act on the equation stay off while the dialog is up.
    edit.update()
    for action in [#selector(NSText.cut(_:)), #selector(NSText.copy(_:))] {
        let item = try #require(edit.items.first { $0.action == action })
        #expect(item.isEnabled, "\(action)")
    }
    let format = try #require(menu.item(withTitle: "Format")?.submenu)
    format.update()
    let alignLeft = try #require(format.items.first { $0.action == #selector(EquationView.alignLeft(_:)) })
    #expect(!alignLeft.isEnabled, "Format acts on the equation: off while the dialog is up")
    let file = try #require(menu.item(withTitle: "File")?.submenu)
    file.update()
    #expect(file.item(withTitle: MainMenu.updateTitle)?.isEnabled == false)
    // Undo goes to the dialog: Cmd+Z after typing in the field does not touch the equation.
    _ = menu.performKeyEquivalent(with: Keys.letter("z", .command))
    #expect(c.equationView.state.equation.linearText == "xy")
}
