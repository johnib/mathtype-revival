// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import PagesBridge
import EditorUI
import MathCore

/// A fake dialog driver: records what the editor looked like during the insert, then
/// succeeds or fails.
@MainActor
private final class FakeInserter: NativeEquationInserter {
    let error: Error?
    var inserted: [Equation] = []
    var editorEquationDuringInsert: Equation?
    var commitRunningDuringInsert: Bool?
    var dialogOpenDuringInsert: Bool?
    var isThereDuringInsert: Bool?
    weak var editor: EditorWindowController?

    init(failingWith error: Error? = nil) { self.error = error }

    func insertNative(_ equation: Equation) async throws {
        editorEquationDuringInsert = editor?.equationView.state.equation
        commitRunningDuringInsert = editor?.commitTask != nil
        dialogOpenDuringInsert = editor?.openDialog != nil
        isThereDuringInsert = editor?.isThere
        if let error { throw error }
        inserted.append(equation)
    }
}

@MainActor
private func editorWithEquation() -> (EditorWindowController, NSPasteboard, () -> Int) {
    _ = NSApplication.shared
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    let c = EditorWindowController(host: StandaloneHost(pasteboard: pb))
    var closes = 0
    c.onClose = { _ in closes += 1 }
    c.showWindow(nil)
    c.equationView.insertText("x+1", replacementRange: NSRange(location: NSNotFound, length: 0))
    return (c, pb, { closes })
}

/// Makes editor windows: offscreen, and none may stay visible (#86).
@Suite(.noVisibleWindows, .noRealTime) struct NativeInsertFlowTests {}

extension NativeInsertFlowTests {

/// #64: a failed native insert must leave the equation in the editor, and the editor open.
@MainActor
@Test func failedNativeInsertKeepsTheEquation() async throws {
    let (c, pb, closes) = editorWithEquation()
    defer { pb.releaseGlobally() }
    let shown = NoVisibleWindows.presenter.shown.filter { $0 === c.window }.count
    let before = c.equationView.state.equation
    let fake = FakeInserter(failingWith: PagesBridgeError.axElementNotFound(.insertEquationDialog))
    fake.editor = c
    await #expect(throws: PagesBridgeError.self) { try await NativeInsertFlow.run(c, inserter: fake) }
    #expect(c.equationView.state.equation == before)
    #expect(closes() == 0)
    #expect(c.isOpen && c.isThere)
    #expect(fake.isThereDuringInsert == false, "a Cmd+E waits, and does not bring it back")
    // The editor came back on the screen.
    #expect(NoVisibleWindows.presenter.shown.filter { $0 === c.window }.count == shown + 1)
    #expect(fake.editorEquationDuringInsert == before)
    // Nothing was committed as a picture either.
    #expect(pb.data(forType: .pdf) == nil)
}

@MainActor
@Test func nativeInsertClosesTheEditorWithoutAPictureAfterSuccess() async throws {
    let (c, pb, closes) = editorWithEquation()
    defer { pb.releaseGlobally() }
    let before = c.equationView.state.equation
    let fake = FakeInserter()
    fake.editor = c
    try await NativeInsertFlow.run(c, inserter: fake)
    #expect(fake.inserted == [before])
    #expect(closes() == 1)
    #expect(!c.isOpen)
    await c.commitTask?.value
    #expect(pb.data(forType: .pdf) == nil) // closed without the picture commit
}

/// A Cmd+E during the native insert started an edit-again at once: its Cmd+C went into Pages
/// while the insert typed into Pages' Insert > Equation dialog. Cmd+E waits for the editor's
/// running commit (AppDelegate.hotKeyPressed); the native insert is one now.
@MainActor
@Test func theNativeInsertIsARunningCommitThatCmdEWaitsFor() async throws {
    for failing in [false, true] {
        let (c, pb, _) = editorWithEquation()
        defer { pb.releaseGlobally() }
        let fake = FakeInserter(failingWith: failing ? PagesBridgeError.pagesShowsDialog : nil)
        fake.editor = c
        try? await NativeInsertFlow.run(c, inserter: fake)
        #expect(fake.commitRunningDuringInsert == true)
        #expect(c.commitTask == nil) // over: the next Cmd+E, Update or close does not wait
        if c.isOpen { c.closeWithoutCommit() }
    }
}
}

extension NativeInsertFlowTests {

/// #499: a TeX entry that is still open goes with the equation; one that cannot be read stops the insert.
@MainActor
@Test func nativeInsertTakesAnOpenTeXEntry() async throws {
    let (c, pb, closes) = editorWithEquation()
    defer { pb.releaseGlobally() }
    c.equationView.workspacePreferences.allowTeXEntry = true
    func type(_ s: String) { c.equationView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    let fake = FakeInserter()
    type("\\frac{a}")
    try await NativeInsertFlow.run(c, inserter: fake)
    #expect(fake.inserted.isEmpty && c.isOpen && closes() == 0 && c.equationView.texEntry == "\\frac{a}")
    type("{b}")
    try await NativeInsertFlow.run(c, inserter: fake)
    #expect(fake.inserted.map(\.linearText) == ["x+1(a)/(b)"])
    #expect(!c.isOpen)
}
}

extension NativeInsertFlowTests {

/// #579: the editor hides for the insert. A Define panel stayed over Pages, and with Fast Insert it can have the keyboard that
/// Pages needs.
@MainActor
@Test(arguments: [false, true], [false, true]) func nativeInsertClosesAnOpenDefinePanel(fastInsert: Bool, failing: Bool) async {
    _ = NSApplication.shared
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let c = EditorWindowController(host: StandaloneHost(pasteboard: pb), keepsHostInFront: fastInsert)
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.defineSizes(nil)
    var applied = 0
    c.openDialog?.onApplied = { applied += 1 }
    let fake = FakeInserter(failingWith: failing ? PagesBridgeError.pagesShowsDialog : nil)
    fake.editor = c
    try? await NativeInsertFlow.run(c, inserter: fake)
    #expect(fake.dialogOpenDuringInsert == false && applied == 0)
    #expect(c.isOpen == failing && c.openDialog == nil)
    if c.isOpen { c.closeWithoutCommit() }
}
}
