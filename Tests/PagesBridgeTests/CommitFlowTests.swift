import AppKit
import EditorUI
import MathCore
import MathExport
import Testing
@testable import PagesBridge

/// The Pages side, faked: keys are recorded, the Baseline Shift and activation succeed, the
/// caret is what the test says.
@MainActor
final class FakeKeys: KeySending {
    var sent: [KeySender.Key] = []
    var onSend: ((KeySender.Key) -> Void)?
    func send(_ key: KeySender.Key) throws {
        sent.append(key)
        onSend?(key)
    }
}

private struct FakeShifter: BaselineShifting {
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) { ("0 pt", "0 pt") }
}

@MainActor
final class FakeCaret: CaretReading {
    var caret: Caret? = Caret(location: 5, length: 0, afterPicture: true)
    func caret(pid: pid_t) -> Caret? { caret }
}

@MainActor
private struct FailingDialog: NativeEquationDialog {
    func insert(latex: String, pid: pid_t) async throws {
        throw PagesBridgeError.axElementNotFound("a closed equation dialog (Pages may not accept this LaTeX)")
    }
}

@MainActor
private struct Fake {
    let host: PagesHost
    let keys = FakeKeys()
    let caret = FakeCaret()
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))

    init(target: PagesHost.Target? = nil) {
        host = PagesHost(app: .current, editing: target == nil ? nil : Equation(root: Slot(text: "a")), target: target)
        host.keys = keys
        host.shifter = FakeShifter()
        host.caretReader = caret
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.activator = {}
        host.pasteSettle = 0
    }
}

/// What one commit sends when nothing has to be selected or deleted first.
private let commitKeys: [KeySender.Key] = [.paste, .backspace, .shiftLeft, .right]

@MainActor
private func pdf(_ text: String) throws -> EquationPDF { try PDFWriter.make(Equation(root: Slot(text: text))) }

/// #74: Cmd+S then Cmd+W at once. The close commit waits for the Update, then replaces the
/// picture Update put in (Shift+Left first), and the user's clipboard is back afterwards.
@MainActor
@Test func closeDuringUpdateReplacesTheUpdatedPictureAndKeepsTheClipboard() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.pasteboard.clearContents()
    f.pasteboard.setString("user text", forType: .string)
    let c = EditorWindowController(host: f.host)
    var updated = 0
    c.onUpdated = { _ in updated += 1 }
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.updateHost(nil)
    await Task.yield()
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(f.keys.sent == commitKeys + [.shiftLeft] + commitKeys)
    #expect(f.pasteboard.string(forType: .string) == "user text")
    #expect(f.pasteboard.data(forType: .pdf) == nil)
    #expect(updated == 0)
}

/// #76, picture clicked (object): the failed native insert already sent Backspace (the picture
/// is gone). The close must not send Backspace again: it would delete the user's character.
@MainActor
@Test func failedNativeInsertOnObjectDoesNotDeleteAgain() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    await #expect(throws: PagesBridgeError.self) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: FailingDialog())
    }
    #expect(f.keys.sent == [.backspace])
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == [.backspace] + commitKeys)
}

/// #76, after File > Update: the failed native insert already sent Shift+Left (the picture
/// is selected). A second Shift+Left would add a user character to the selection.
@MainActor
@Test func failedNativeInsertAfterUpdateDoesNotSelectAgain() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    #expect(f.host.target == .lastInsert)
    f.keys.sent = []
    await #expect(throws: PagesBridgeError.self) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: FailingDialog())
    }
    #expect(f.keys.sent == [.shiftLeft])
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == [.shiftLeft] + commitKeys)
}

/// After File > Update the user clicked elsewhere in Pages: the next commit goes in at the
/// new caret. Shift+Left there would select (and the paste replace) the user's character.
@MainActor
@Test func commitAfterTheCaretMovedInsertsAtTheCaret() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    f.keys.sent = []
    f.caret.caret = Caret(location: 12, length: 0, afterPicture: false)
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == commitKeys)
}

@MainActor
@Test func commitAfterTheUserSelectedTextInsertsAtTheCaret() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    f.keys.sent = []
    f.caret.caret = Caret(location: 5, length: 3, afterPicture: true)
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == commitKeys)
}

/// AX gives no caret: do not guess (no Shift+Left).
@MainActor
@Test func commitWithAnUnknownCaretInsertsAtTheCaret() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    f.keys.sent = []
    f.caret.caret = nil
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == commitKeys)
}

private let tspType = NSPasteboard.PasteboardType("com.apple.iWork.TSPData.12")

/// What Pages writes for Cmd+C on a text selection with our picture: the original PDF in a
/// TSPData type, and the plain text (U+FFFC for the picture).
@MainActor
private func pagesCopy(_ text: String, to pb: NSPasteboard) throws {
    let item = NSPasteboardItem()
    item.setData(try pdf("a").data, forType: tspType)
    item.setString(text, forType: .string)
    pb.clearContents()
    pb.writeObjects([item])
}

@MainActor
private func editSelection(copying text: String, selected length: Int) async throws -> PagesHost? {
    let keys = FakeKeys()
    let caret = FakeCaret()
    caret.caret = Caret(location: 9, length: length, afterPicture: nil)
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    keys.onSend = { if $0 == .copy { try? pagesCopy(text, to: pb) } }
    return try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb, caretReader: caret,
                                             isTrusted: true)
}

/// Cmd+E on "see \u{FFFC} here" selected: the close would paste over all of it. Refuse.
@MainActor
@Test func editAgainRefusesASelectionWithTextBesidesTheEquation() async throws {
    await #expect(throws: PagesBridgeError.selectionNotOnlyEquation) {
        _ = try await editSelection(copying: "see \u{FFFC} here", selected: 10)
    }
    // AX does not give the length: the copied text tells.
    await #expect(throws: PagesBridgeError.selectionNotOnlyEquation) {
        _ = try await editSelection(copying: "x\u{FFFC}", selected: 1)
    }
    // Only the picture: edit it.
    let host = try await editSelection(copying: "\u{FFFC}", selected: 1)
    #expect(host?.target == .selection)
}

/// Cmd+E twice quickly: the second press is ignored while the first edit-again read runs.
@MainActor
@Test func secondCmdEDuringAnEditAgainReadIsIgnored() async {
    let gate = EditAgainGate()
    var reads = 0
    var release: CheckedContinuation<Void, Never>?
    let read: @MainActor () async -> Void = {
        reads += 1
        await withCheckedContinuation { release = $0 }
    }
    #expect(gate.start(read))
    await Task.yield()
    #expect(gate.start(read) == false)
    await Task.yield()
    #expect(reads == 1)
    release?.resume()
    await gate.task?.value
    #expect(gate.task == nil)
    #expect(gate.start {})
    await gate.task?.value
}
