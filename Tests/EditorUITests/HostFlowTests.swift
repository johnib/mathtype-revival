// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport
import Testing
@testable import EditorUI

@MainActor
final class RecordingHost: EquationHost {
    var commits: [EquationPDF] = []
    /// Commits and removals, in order.
    var events: [String] = []
    var removals: Int { events.filter { $0 == "remove" }.count }
    var loaded: Equation?
    var returnTitle: String { "Close and Return to Test" }
    let copyPasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    func load() -> Equation? { loaded }
    func commit(_ pdf: EquationPDF) async throws { commits.append(pdf); events.append("commit") }
    func removeEquation() async throws { events.append("remove") }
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
    #expect(host.removals == 0)
    #expect(PDFReader.read(try #require(host.commits.first).data)?.equation == c.withDefinitions(c.equationView.state.equation))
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

// MARK: Empty equation on close (#85)

@MainActor
private func clear(_ c: EditorWindowController) {
    c.equationView.selectAll(nil)
    c.equationView.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
    #expect(c.equationView.state.equation.root.items.isEmpty)
}

/// MathType deletes an equation whose window closes empty: after File > Update put a picture
/// in, emptying the equation and closing takes that picture out.
@MainActor
@Test func emptyingAfterUpdateAndClosingRemovesTheUpdatedPicture() async {
    let host = RecordingHost()
    let c = EditorWindowController(host: host)
    c.showWindow(nil)
    type("ab", in: c)
    c.updateHost(nil)
    await c.commitTask?.value
    #expect(host.events == ["commit"])
    clear(c)
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(host.events == ["commit", "remove"])
    #expect(!c.isOpen)
}

/// A close right after Update (still running): the removal waits for the Update.
@MainActor
@Test func emptyCloseDuringUpdateRemovesAfterTheUpdate() async {
    let host = RecordingHost()
    let c = EditorWindowController(host: host)
    c.showWindow(nil)
    type("ab", in: c)
    c.updateHost(nil)
    clear(c)
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(host.events == ["commit", "remove"])
}

/// Edit again, then empty the equation and close: the equation goes (the host removes it).
@MainActor
@Test func emptyingAnEquationOpenedForEditingRemovesIt() async {
    let host = RecordingHost()
    host.loaded = Equation(root: Slot(text: "a=b"))
    let c = EditorWindowController(host: host)
    c.showWindow(nil)
    clear(c)
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(host.events == ["remove"])
}

/// The native Pages equation went in: the close neither commits a picture nor removes one.
@MainActor
@Test func closeWithoutCommitNeitherCommitsNorRemoves() async {
    let host = RecordingHost()
    let c = EditorWindowController(host: host)
    var closed = 0
    c.onClose = { _ in closed += 1 }
    c.showWindow(nil)
    type("ab", in: c)
    c.updateHost(nil)
    await c.commitTask?.value
    c.equationView.load(.init())
    c.closeWithoutCommit()
    await c.commitTask?.value
    #expect(closed == 1)
    #expect(host.events == ["commit"])
}

/// A failed removal is reported like a failed commit.
@MainActor
@Test func failedRemovalIsReported() async {
    final class FailingHost: EquationHost {
        struct Failure: Error {}
        var returnTitle: String { "Close" }
        func load() -> Equation? { Equation(root: Slot(text: "x")) }
        func commit(_ pdf: EquationPDF) async throws {}
        func removeEquation() async throws { throw Failure() }
    }
    let c = EditorWindowController(host: FailingHost())
    var errors = 0
    c.onCommitError = { _, _ in errors += 1 }
    c.showWindow(nil)
    clear(c)
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(errors == 1)
}
}
