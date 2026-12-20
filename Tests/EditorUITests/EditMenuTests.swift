import AppKit
import MathCore
import MathExport
import Testing
@testable import EditorUI

/// Edit > Cut, Paste and Select All act on the equation (#66).
@MainActor
private struct Editor {
    let app = NSApplication.shared
    let board: NSPasteboard
    let controller: EditorWindowController
    let edit: NSMenu

    init(_ name: String) throws {
        app.mainMenu = MainMenu.make()
        board = NSPasteboard(name: .init("MTRTests.\(name)"))
        board.clearContents()
        let suite = "MTRTests.\(name)"
        UserDefaults().removePersistentDomain(forName: suite)
        controller = EditorWindowController(host: StandaloneHost(pasteboard: board),
                                            settings: EditorSettings(defaults: UserDefaults(suiteName: suite)!))
        edit = try #require(app.mainMenu?.item(withTitle: "Edit")?.submenu)
    }

    var view: EquationView { controller.equationView }
    var text: String { String(String.UnicodeScalarView(view.state.equation.root.items.compactMap { $0.char?.scalar })) }

    func type(_ s: String) { view.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }

    func enabled(_ title: String) -> Bool {
        edit.update()
        return edit.item(withTitle: title)?.isEnabled == true
    }

    /// Picks the item the way the menu does. False when it is disabled.
    @discardableResult
    func pick(_ title: String) -> Bool {
        guard enabled(title), let item = edit.item(withTitle: title), let a = item.action else { return false }
        return app.sendAction(a, to: item.target, from: item)
    }
}

@MainActor
@Test func selectAllSelectsTheWholeEquation() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    #expect(!e.enabled("Select All")) // empty equation
    e.type("ab")
    #expect(e.pick("Select All"))
    #expect(e.view.state.cursor.path == SlotPath())
    #expect(e.view.state.selection == 0..<2)
}

@MainActor
@Test func cutPutsTheSelectionOnThePasteboardAndRemovesIt() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    e.type("ab")
    #expect(!e.enabled("Cut")) // no selection
    e.pick("Select All")
    #expect(e.pick("Cut"))
    #expect(e.view.state.equation.root.items.isEmpty)
    let pdf = try #require(e.board.data(forType: .pdf))
    #expect(PDFReader.read(pdf)?.equation.root == Slot(text: "ab"))
    #expect(e.view.state.canUndo)
}

@MainActor
@Test func pasteInsertsOurEquationAtTheCaret() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    #expect(!e.enabled("Paste")) // empty pasteboard
    e.type("a")
    let pdf = try PDFWriter.make(Equation(root: Slot(text: "x+1")), layout: e.view.layoutEngine)
    EquationClipboard.write(pdf, to: e.board)
    #expect(e.pick("Paste"))
    #expect(e.text == "ax+1")
}

@MainActor
@Test func pasteInsertsPlainTextAsCharacters() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    e.type("a")
    e.board.clearContents()
    e.board.setString("y2", forType: .string)
    #expect(e.pick("Paste"))
    #expect(e.text == "ay2")
}

@MainActor
@Test func pasteReplacesTheSelection() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    e.type("ab")
    e.pick("Select All")
    e.board.clearContents()
    e.board.setString("z", forType: .string)
    #expect(e.pick("Paste"))
    #expect(e.text == "z")
}
