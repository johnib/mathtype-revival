// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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
        // A name of its own: a named pasteboard is shared by every process, and two test runs at
        // once (another worktree) cleared and wrote each other's (#266).
        board = NSPasteboard(name: .init("MTRTests.\(name).\(UUID().uuidString)"))
        board.clearContents()
        controller = EditorWindowController(host: StandaloneHost(pasteboard: board),
                                            settings: EditorSettings(defaults: testDefaults(name)))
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
@Test(.noVisibleWindows, .ownDefaults) func selectAllSelectsTheWholeEquation() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    defer { e.board.releaseGlobally() }
    #expect(!e.enabled("Select All")) // empty equation
    e.type("ab")
    #expect(e.pick("Select All"))
    #expect(e.view.state.cursor.path == SlotPath())
    #expect(e.view.state.selection == 0..<2)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func cutPutsTheSelectionOnThePasteboardAndRemovesIt() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    defer { e.board.releaseGlobally() }
    e.type("ab")
    #expect(!e.enabled("Cut")) // no selection
    e.pick("Select All")
    #expect(e.pick("Cut"))
    #expect(e.view.state.equation.root.items.isEmpty)
    let pdf = try #require(e.board.data(forType: .pdf))
    #expect(PDFReader.read(pdf)?.equation.root == Slot(text: "ab"))
    #expect(e.view.state.canUndo)
}

/// A copy by the user stays in the history of a clipboard manager: no mark of nspasteboard.org (#479).
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: ["Copy", "Cut", "Copy as LaTeX", "Copy as MathML", "Close"])
func aCopyByTheUserIsNotMarked(_ command: String) throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor("\(#function) \(command)")
    defer { e.board.releaseGlobally() }
    e.type("ab")
    if command == "Close" { // no document: the close is a copy
        StandaloneHost(pasteboard: e.board).commit(try PDFWriter.make(e.view.state.equation))
    } else {
        e.pick("Select All")
        #expect(e.pick(command))
    }
    let types = (e.board.types ?? []).map(\.rawValue)
    #expect(types.contains("com.adobe.pdf") || types.contains("public.utf8-plain-text"))
    #expect(!types.contains { $0.hasPrefix("org.nspasteboard.") })
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func pasteInsertsOurEquationAtTheCaret() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    defer { e.board.releaseGlobally() }
    #expect(!e.enabled("Paste")) // empty pasteboard
    e.type("a")
    let pdf = try PDFWriter.make(Equation(root: Slot(text: "x+1")), layout: e.view.layoutEngine)
    EquationClipboard.write(pdf, to: e.board)
    #expect(e.pick("Paste"))
    #expect(e.text == "ax+1")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func pasteInsertsPlainTextAsCharacters() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    defer { e.board.releaseGlobally() }
    e.type("a")
    e.board.clearContents()
    e.board.setString("y2", forType: .string)
    #expect(e.pick("Paste"))
    #expect(e.text == "ay2")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func pasteReplacesTheSelection() throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor(#function)
    defer { e.board.releaseGlobally() }
    e.type("ab")
    e.pick("Select All")
    e.board.clearContents()
    e.board.setString("z", forType: .string)
    #expect(e.pick("Paste"))
    #expect(e.text == "z")
}

/// Cmd+C on one of our pictures in Pages: `com.adobe.pdf` is a new PDF without our metadata,
/// the original PDF rides under a Pages type (object selection: content-language resource;
/// text selection: TSPData). Paste rebuilds the equation from it (#70).
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: ["com.apple.apps.content-language.resource-0123abcd", "com.apple.iWork.TSPData.12"])
func pasteRebuildsAnEquationCopiedFromPages(pagesType: String) throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor("\(#function).\(pagesType)")
    defer { e.board.releaseGlobally() }
    e.type("a")
    let eq = Equation(root: Slot(text: "x+1"))
    let ours = try PDFWriter.make(eq, layout: e.view.layoutEngine)
    let redrawn = try #require(redrawnWithoutMetadata(ours.data))
    #expect(PDFReader.read(redrawn) == nil)

    let item = NSPasteboardItem()
    item.setData(redrawn, forType: .pdf)
    item.setData(Data("not a pdf".utf8), forType: .init("com.apple.iWork.TSPNativeData"))
    item.setData(ours.data, forType: .init(pagesType))
    e.board.clearContents()
    e.board.writeObjects([item])

    #expect(e.pick("Paste"))
    #expect(e.text == "ax+1")
}

/// The page drawn into a new PDF, like Pages' own `com.adobe.pdf`: no Info or XMP.
private func redrawnWithoutMetadata(_ data: Data) -> Data? {
    guard let provider = CGDataProvider(data: data as CFData),
          let doc = CGPDFDocument(provider), let page = doc.page(at: 1) else { return nil }
    var box = page.getBoxRect(.mediaBox)
    let out = NSMutableData()
    guard let consumer = CGDataConsumer(data: out as CFMutableData),
          let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
    ctx.beginPDFPage(nil)
    ctx.drawPDFPage(page)
    ctx.endPDFPage()
    ctx.closePDF()
    return out as Data
}

// MARK: Validation reads no content (#495)

/// A program that has promised its content: it counts how often somebody asks for it.
private final class Promise: NSObject, NSPasteboardItemDataProvider {
    var content = Data()
    var reads = 0

    func pasteboard(_ pb: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        reads += 1
        item.setData(content, forType: type)
    }

    @MainActor
    func copy(_ items: [[String]], to board: NSPasteboard) {
        board.clearContents()
        board.writeObjects(items.map { types in
            let item = NSPasteboardItem()
            item.setDataProvider(self, forTypes: types.map { .init($0) })
            return item
        })
    }
}

/// A read can wait for another device, and a menu that opens must not. The type names say if Paste is on.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: [
    ([["public.utf8-plain-text"]], true), ([["com.adobe.pdf"]], true),
    ([["com.apple.apps.content-language.resource-0123abcd"]], true), ([["com.apple.iWork.TSPData.12"]], true),
    ([["public.png"], ["com.apple.iWork.TSPData.12"]], true), ([["public.png"], ["public.utf8-plain-text"]], true),
    ([["public.png", "public.tiff"]], false), ([["public.html"]], false), ([["public.file-url"]], false),
    ([["com.apple.iWork.TSPNativeData"]], false), ([["com.apple.is-remote-clipboard"]], false),
] as [([[String]], Bool)])
func noMenuReadsTheClipboardToValidate(items: [[String]], isOn: Bool) throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor("\(#function) \(items)")
    defer { e.board.releaseGlobally() }
    let promise = Promise()
    promise.content = Data("a".utf8)
    promise.copy(items, to: e.board)
    #expect(e.enabled("Paste") == isOn)
    func update(_ menu: NSMenu) { menu.update(); menu.items.compactMap(\.submenu).forEach(update) }
    if let menu = e.app.mainMenu { update(menu) }
    #expect(promise.reads == 0)
    // The count does count: Paste itself reads.
    if isOn { e.view.paste(nil) }
    #expect((promise.reads > 0) == isOn)
}

/// The types fit and the content does not (a PDF that is not ours, an empty text): Paste is on, and it
/// changes nothing.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: ["com.adobe.pdf", "public.utf8-plain-text"])
func pasteOfContentThatDoesNotFitChangesNothing(type: String) throws {
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let e = try Editor("\(#function) \(type)")
    defer { e.board.releaseGlobally() }
    e.type("ab")
    e.pick("Select All")
    Promise().copy([[type]], to: e.board)
    let before = e.view.state
    #expect(e.pick("Paste"))
    #expect(e.view.state == before)
}
