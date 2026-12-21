import AppKit
import EditorUI
import MathCore
import MathExport
import Testing
@testable import PagesBridge

/// The Pages side, faked: keys are recorded, the Baseline Shift and activation succeed.
/// Cmd+C gives what `copied` says.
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

/// The More Text Options popover never comes (#103). Records each call.
@MainActor
private final class TimeoutShifter: BaselineShifting {
    var calls: [Double] = []
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        calls.append(points)
        throw PagesBridgeError.axTimeout("More Text Options popover")
    }
}

@MainActor
private struct FailingDialog: NativeEquationDialog {
    func insert(latex: String, pid: pid_t) async throws {
        throw PagesBridgeError.axElementNotFound("a closed equation dialog (Pages may not accept this LaTeX)")
    }
}

private let tspType = NSPasteboard.PasteboardType("com.apple.iWork.TSPData.12")

/// What Pages writes for Cmd+C on a text selection: our original PDF (if a picture of ours
/// is in it) as TSPData, the rich text (U+FFFC for each picture) as flat RTFD, and plain
/// text where a picture is a space.
@MainActor
private func pagesCopy(rich: String, plain: String, pdf: Data?, to pb: NSPasteboard) {
    let item = NSPasteboardItem()
    if let pdf { item.setData(pdf, forType: tspType) }
    let s = NSAttributedString(string: rich)
    if let d = s.rtfd(from: NSRange(location: 0, length: s.length), documentAttributes: [:]) {
        item.setData(d, forType: PagesHost.flatRTFD)
    }
    item.setString(plain, forType: .string)
    pb.clearContents()
    pb.writeObjects([item])
}

/// A fake Pages document: Cmd+V puts the clipboard's picture before the caret; Cmd+C after
/// Shift+Left copies it back, unless the user moved the caret (then a letter is copied).
@MainActor
private final class Fake {
    let host: PagesHost
    let keys = FakeKeys()
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    var lastPasted: Data?
    var caretMoved = false

    init(target: PagesHost.Target? = nil) {
        host = PagesHost(app: .current, editing: target == nil ? nil : Equation(root: Slot(text: "a")), target: target)
        host.keys = keys
        host.shifter = FakeShifter()
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.activator = {}
        host.pasteSettle = 0
        host.copyTimeout = 0.2
        keys.onSend = { [unowned self] key in
            if key == .paste { lastPasted = pasteboard.data(forType: .pdf) }
            if key == .copy {
                if caretMoved {
                    pagesCopy(rich: "n", plain: "n", pdf: nil, to: pasteboard)
                } else {
                    pagesCopy(rich: "\u{FFFC}", plain: " ", pdf: lastPasted, to: pasteboard)
                }
            }
        }
    }
}

/// What one commit sends when nothing has to be selected or deleted first.
private let commitKeys: [KeySender.Key] = [.paste, .backspace, .shiftLeft, .right]
/// After File > Update: select the picture before the caret and check it (Cmd+C).
private let reselect: [KeySender.Key] = [.shiftLeft, .copy]

@MainActor
private func pdf(_ text: String) throws -> EquationPDF { try PDFWriter.make(Equation(root: Slot(text: text))) }

/// Makes editor windows: offscreen, and none may stay visible (#86).
@Suite(.noVisibleWindows) struct PagesCommitFlowTests {}

extension PagesCommitFlowTests {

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
    #expect(f.keys.sent == commitKeys + reselect + commitKeys)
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
    #expect(f.keys.sent == reselect)
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == reselect + commitKeys)
}

/// #79: after File > Update the user clicked elsewhere in Pages. Shift+Left there selects
/// the user's letter; the check sees it is not our picture, Right puts the caret back, and
/// the commit goes in at the caret (the letter stays).
@MainActor
@Test func commitAfterTheCaretMovedInsertsAtTheCaret() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    f.keys.sent = []
    f.caretMoved = true
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == reselect + [.right] + commitKeys)
}

/// Cmd+C gives nothing (Pages did not answer): do not paste over the selection.
@MainActor
@Test func commitWhenTheCheckCopyFailsInsertsAtTheCaret() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    f.keys.sent = []
    f.keys.onSend = nil
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == reselect + [.right] + commitKeys)
}

@MainActor
private func editSelection(rich: String, plain: String) async throws -> PagesHost? {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let data = try pdf("a").data
    keys.onSend = { if $0 == .copy { pagesCopy(rich: rich, plain: plain, pdf: data, to: pb) } }
    return try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb, isTrusted: true)
}

/// #78: Cmd+E on "see <picture> here" selected: the close would paste over all of it. Refuse.
/// Pasteboards as Pages 27 writes them (checked on screen).
@MainActor
@Test func editAgainRefusesASelectionWithTextBesidesTheEquation() async throws {
    await #expect(throws: PagesBridgeError.selectionNotOnlyEquation) {
        _ = try await editSelection(rich: "see \u{FFFC} here", plain: "see   here")
    }
    // Pages drops the pictures at the ends of the plain text ("d" for picture, d, picture).
    await #expect(throws: PagesBridgeError.selectionNotOnlyEquation) {
        _ = try await editSelection(rich: "\u{FFFC}d\u{FFFC}", plain: "d")
    }
    // Only the picture (plain text: a space): edit it.
    let host = try await editSelection(rich: "\u{FFFC}", plain: " ")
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

// MARK: Empty equation on close (#85)

/// Update, then empty the equation and close: Shift+Left and Cmd+C find the updated picture,
/// Backspace deletes it, and the user's clipboard is back.
@MainActor
@Test func emptyCloseAfterUpdateDeletesTheUpdatedPicture() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.pasteboard.clearContents()
    f.pasteboard.setString("user text", forType: .string)
    let c = EditorWindowController(host: f.host)
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.updateHost(nil)
    await c.commitTask?.value
    c.equationView.load(.init())
    c.window?.performClose(nil)
    await c.commitTask?.value
    #expect(f.keys.sent == commitKeys + reselect + [.backspace])
    #expect(f.host.target == .caret)
    #expect(f.pasteboard.string(forType: .string) == "user text")
}

/// The caret moved after Update: the picture before the caret is not ours, nothing is deleted.
@MainActor
@Test func emptyCloseAfterTheCaretMovedDeletesNothing() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    f.caretMoved = true
    try await f.host.removeEquation()
    #expect(f.keys.sent == commitKeys + reselect + [.right])
    #expect(f.host.target == .caret)
}

/// Edit again (picture selected as text or as an object): Backspace deletes it. A new
/// equation that never went in sends nothing.
@MainActor
@Test func emptyCloseOfAnEditedEquationDeletesIt() async throws {
    for target in [PagesHost.Target.selection, .object] {
        let f = Fake(target: target)
        defer { f.pasteboard.releaseGlobally() }
        try await f.host.removeEquation()
        #expect(f.keys.sent == [.backspace], "\(target)")
        #expect(f.host.target == .caret)
    }
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.removeEquation()
    #expect(f.keys.sent.isEmpty)
}

/// #103: the picture is in, but its Baseline Shift could not be set. The error says so (not
/// "could not be put in"), Right leaves the caret after the picture (a key typed next must
/// not replace it), and no other shift is set (the caret reset would hit whatever is
/// selected). The next commit replaces that picture.
@MainActor
@Test func failedBaselineShiftReportsThePictureIsInAndMovesTheCaretAfterIt() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let shifter = TimeoutShifter()
    f.host.shifter = shifter
    let p = try pdf("x")
    await #expect(throws: PagesBridgeError.baselineNotSet("timeout waiting for More Text Options popover")) {
        try await f.host.commit(p)
    }
    #expect(f.keys.sent == commitKeys)
    #expect(shifter.calls == [-p.descent])
    #expect(f.host.target == .lastInsert)
    f.keys.sent = []
    f.host.shifter = FakeShifter()
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == reselect + commitKeys)
}

@Test func baselineShifterSeesAGearScrolledOutOfTheInspector() {
    let inspector = CGRect(x: 995, y: 244, width: 270, height: 680)
    #expect(BaselineShifter.isVisible(CGRect(x: 1170, y: 353, width: 80, height: 26), in: inspector))
    #expect(!BaselineShifter.isVisible(CGRect(x: 1170, y: 230, width: 80, height: 26), in: inspector))
    #expect(!BaselineShifter.isVisible(CGRect(x: 1170, y: 100, width: 80, height: 26), in: inspector))
    #expect(!BaselineShifter.isVisible(.zero, in: inspector))
}
}
