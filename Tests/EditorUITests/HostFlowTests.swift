import AppKit
import MathCore
import MathExport
import Testing
@testable import EditorUI

@MainActor
final class RecordingHost: EquationHost {
    var commits: [EquationPDF] = []
    var loaded: Equation?
    var returnTitle: String { "Close and Return to Test" }
    let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    func load() -> Equation? { loaded }
    func commit(_ pdf: EquationPDF) async throws { commits.append(pdf) }
}

@MainActor
private func type(_ s: String, in c: EditorWindowController) {
    c.equationView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
}

/// Makes editor windows: offscreen, and none may stay visible (#86).
@Suite(.noVisibleWindows) struct HostFlowTests {}

extension HostFlowTests {

@MainActor
@Test func closeCommitsTheEquation() async throws {
    let host = RecordingHost()
    let c = EditorWindowController(host: host)
    var closed = false
    c.onClose = { _ in closed = true }
    c.showWindow(nil)
    type("x+1", in: c)
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(closed)
    #expect(host.commits.count == 1)
    #expect(PDFReader.read(try #require(host.commits.first).data)?.equation == c.equationView.state.equation)
}

@MainActor
@Test func closeWithEmptyEquationCommitsNothing() async {
    let host = RecordingHost()
    let c = EditorWindowController(host: host)
    c.showWindow(nil)
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(c.commitTask == nil)
    #expect(host.commits.isEmpty)
    #expect(!c.isOpen)
}

@MainActor
@Test func updateCommitsAndKeepsTheWindowOpen() async {
    let host = RecordingHost()
    let c = EditorWindowController(host: host)
    var updated = 0
    c.onUpdated = { _ in updated += 1 }
    c.showWindow(nil)
    type("y", in: c)
    c.updateHost(nil)
    await c.commitTask?.value
    #expect(host.commits.count == 1)
    #expect(updated == 1)
    #expect(c.isOpen)
}

@MainActor
@Test func editorLoadsTheHostEquation() {
    let host = RecordingHost()
    host.loaded = Equation(root: Slot(text: "a=b"))
    let c = EditorWindowController(host: host)
    #expect(c.equationView.state.equation == host.loaded)
}

@MainActor
@Test func copyGoesToTheHostPasteboardNotToCommit() throws {
    let host = RecordingHost()
    defer { host.copyPasteboard.releaseGlobally() }
    let c = EditorWindowController(host: host)
    type("z", in: c)
    c.equationView.copy(nil)
    #expect(host.commits.isEmpty)
    #expect(host.copyPasteboard.data(forType: .pdf) != nil)
}

@MainActor
@Test func fileMenuHasUpdateOnCommandS() throws {
    let file = try #require(MainMenu.make().item(withTitle: "File")?.submenu)
    let item = try #require(file.item(withTitle: MainMenu.updateTitle))
    #expect(item.keyEquivalent == "s")
    #expect(item.keyEquivalentModifierMask == [.command])
    #expect(item.action == #selector(EditorWindowController.updateHost(_:)))
}

@MainActor
@Test func closeItemTakesTheHostTitle() throws {
    let app = NSApplication.shared // NSApp is nil until this runs (CI runs this test first).
    let saved = app.mainMenu
    defer { app.mainMenu = saved }
    app.mainMenu = MainMenu.make()
    let c = EditorWindowController(host: RecordingHost())
    c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
    let file = try #require(app.mainMenu?.item(withTitle: "File")?.submenu)
    #expect(file.items.first?.title == "Close and Return to Test")
}
}
