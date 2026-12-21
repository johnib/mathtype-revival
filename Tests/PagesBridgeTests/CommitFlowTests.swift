import AppKit
import Carbon.HIToolbox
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
    /// Sees every key, also when a test replaces `onSend`.
    var observer: ((KeySender.Key) -> Void)?
    func send(_ key: KeySender.Key) throws {
        sent.append(key)
        observer?(key)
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
private final class FailingDialog: NativeEquationDialog {
    var cancels = 0
    func insert(latex: String, pid: pid_t) async throws {
        throw PagesBridgeError.axElementNotFound("a closed equation dialog (Pages may not accept this LaTeX)")
    }
    func cancel(pid: pid_t) { cancels += 1 }
}

private let objectType = NSPasteboard.PasteboardType(PagesSelection.objectTypePrefix + "0123abcd")

/// What Pages writes for Cmd+C on a clicked picture: the original PDF in a resource type.
@MainActor
private func pagesObjectCopy(_ pdf: Data, to pb: NSPasteboard) {
    pb.clearContents()
    pb.setData(pdf, forType: objectType)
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
    let hold = FakeHold()
    let selection = FakeSelection()
    /// What Cmd+C copies, when set (else the picture before the caret).
    var onCopy: (() -> Void)?

    init(target: PagesHost.Target? = nil) {
        host = PagesHost(app: .current, editing: target == nil ? nil : Equation(root: Slot(text: "a")), target: target)
        host.keys = keys
        host.shifter = FakeShifter()
        host.keyboardHold = hold
        host.selection = selection
        host.keysTimeout = 0.2
        hold.keys = keys
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.activator = {}
        host.pasteSettle = 0
        host.copyTimeout = 0.2
        keys.observer = { [selection] in selection.keySent($0) }
        keys.onSend = { [unowned self] key in
            if key == .paste { lastPasted = pasteboard.data(forType: .pdf) }
            if key == .copy {
                if let onCopy {
                    onCopy()
                } else if caretMoved {
                    pagesCopy(rich: "n", plain: "n", pdf: nil, to: pasteboard)
                } else {
                    pagesCopy(rich: "\u{FFFC}", plain: " ", pdf: lastPasted, to: pasteboard)
                }
            }
        }
    }
}

/// Pages' selection as Edit > Copy shows it: Shift+Left selects, the other keys leave a
/// caret. A key is handled only after `lag` reads (Pages busy), or never (`stuck`).
@MainActor
final class FakeSelection: SelectionReading {
    var selected = false
    var lag = 0
    var stuck: KeySender.Key?
    private var pending: (value: Bool, reads: Int)?
    func keySent(_ key: KeySender.Key) {
        let value: Bool
        switch key {
        case .shiftLeft: value = true
        case .paste, .backspace, .right: value = false
        default: return
        }
        if key == stuck { pending = nil; return }
        pending = (value, lag)
        settle()
    }
    private func settle() {
        guard let p = pending else { return }
        if p.reads <= 0 { selected = p.value; pending = nil } else { pending = (p.value, p.reads - 1) }
    }
    func hasSelection(pid: pid_t) -> Bool? {
        settle()
        return selected
    }
}

/// Records each Baseline Shift and whether Pages had a selection then.
@MainActor
final class RecordingShifter: BaselineShifting {
    let selection: FakeSelection
    var calls: [(points: Double, selected: Bool)] = []
    init(_ selection: FakeSelection) { self.selection = selection }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        calls.append((points, selection.selected))
        return ("0 pt", "0 pt")
    }
}

/// Records when the keyboard was held and released, counted in keys sent.
@MainActor
final class FakeHold: KeyboardHolding {
    weak var keys: FakeKeys?
    var events: [String] = []
    func hold() { events.append("hold@\(keys?.sent.count ?? -1)") }
    func release() { events.append("release@\(keys?.sent.count ?? -1)") }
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
    let original = try pdf("a").data
    f.onCopy = { pagesObjectCopy(original, to: f.pasteboard) }
    await #expect(throws: PagesBridgeError.self) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: FailingDialog())
    }
    #expect(f.keys.sent == [.copy, .backspace])
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == [.copy, .backspace] + commitKeys)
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

/// #97: edit again on a clicked picture. Before Backspace, Cmd+C must give that picture
/// (an object selection with our equation).
@MainActor
@Test func closeOnTheClickedPictureDeletesItFirst() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    let original = try pdf("a").data
    f.onCopy = { pagesObjectCopy(original, to: f.pasteboard) }
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == [.copy, .backspace] + commitKeys)
}

/// #97: the user selected some text in Pages while the editor was open. Backspace would
/// delete it: send no key, and say so (the editor comes back with the equation, #75).
@MainActor
@Test func closeAfterTheUserSelectedTextDoesNotDeleteIt() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.onCopy = { pagesCopy(rich: "word", plain: "word", pdf: nil, to: f.pasteboard) }
    await #expect(throws: PagesBridgeError.selectionChanged) { try await f.host.commit(pdf("b")) }
    #expect(f.keys.sent == [.copy])
    #expect(f.host.target == .caret)
}

/// #97: the user clicked into the text (a caret, nothing selected): Cmd+C copies nothing.
/// The equation goes in at the caret, nothing is deleted.
@MainActor
@Test func closeAfterTheUserClickedIntoTheTextInsertsAtTheCaret() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.onCopy = {}
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == [.copy] + commitKeys)
}

/// #97: another picture (not ours, or another equation) is selected: do not delete it.
@MainActor
@Test func closeWithAnotherPictureSelectedDoesNotDeleteIt() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    let other = try pdf("zz").data
    f.onCopy = { pagesObjectCopy(other, to: f.pasteboard) }
    await #expect(throws: PagesBridgeError.selectionChanged) { try await f.host.commit(pdf("b")) }
    #expect(f.keys.sent == [.copy])
}

/// #98: the fallback failed after the Insert > Equation dialog opened: cancel the dialog,
/// so it does not stay open in Pages (and the next paste does not go into it).
@MainActor
@Test func failedNativeInsertCancelsTheDialog() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let dialog = FailingDialog()
    await #expect(throws: PagesBridgeError.self) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: dialog)
    }
    #expect(dialog.cancels == 1)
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
    // #109: Right, then Backspace from the caret: Backspace on a selected picture made Pages'
    // smart delete take the space before it too.
    #expect(f.keys.sent == commitKeys + reselect + [.right, .backspace])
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
        let original = try pdf("a").data
        f.onCopy = { pagesObjectCopy(original, to: f.pasteboard) }
        try await f.host.removeEquation()
        // A clicked picture is checked first (#97).
        #expect(f.keys.sent == (target == .object ? [.copy, .backspace] : [.right, .backspace]), "\(target)")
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
    await #expect(throws: PagesBridgeError.insertedButNotFinished("its baseline could not be set (timeout waiting for More Text Options popover)")) {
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

/// #97 with an empty equation: the clicked picture is no longer selected (a caret). Nothing
/// is deleted.
@MainActor
@Test func emptyCloseAfterTheClickedPictureWasDeselectedDeletesNothing() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.onCopy = {}
    try await f.host.removeEquation()
    #expect(f.keys.sent == [.copy])
}

/// A Baseline Shift that fails on the n-th call.
private struct FailingShifter: BaselineShifting {
    let failOn: Int
    let calls: Counter
    final class Counter { var n = 0 }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        calls.n += 1
        if calls.n == failOn { throw PagesBridgeError.axTimeout("More Text Options popover") }
        return ("0 pt", "0 pt")
    }
}

/// #99: the picture went in, then a Baseline Shift step failed (the user typed and closed the
/// popover). The error must say the equation is in, not that it could not be put in.
@MainActor
@Test func failureAfterThePasteSaysTheEquationIsIn() async throws {
    for step in [1, 2] {
        let f = Fake()
        defer { f.pasteboard.releaseGlobally() }
        f.host.shifter = FailingShifter(failOn: step, calls: .init())
        await #expect(throws: PagesBridgeError.self) {
            do { try await f.host.commit(pdf("x")) } catch {
                guard case PagesBridgeError.insertedButNotFinished = error else {
                    Issue.record("step \(step): \(error)"); throw error
                }
                throw error
            }
        }
        #expect(f.host.target == .lastInsert)
    }
}

/// #96: keys the user types while a commit runs went in between ours (text too low, or
/// lost). The keyboard is held from before the first key to after the last one, also when
/// the commit fails.
@MainActor
@Test func commitHoldsTheUsersKeysWhileItTypes() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    #expect(f.hold.events == ["hold@0", "release@\(commitKeys.count)"])
    f.hold.events = []
    f.keys.sent = []
    f.host.shifter = FailingShifter(failOn: 1, calls: .init())
    await #expect(throws: PagesBridgeError.self) { try await f.host.commit(pdf("y")) }
    #expect(f.hold.events.first == "hold@0")
    #expect(f.hold.events.last == "release@\(f.keys.sent.count)")
    #expect(f.hold.events.count == 2)
}

/// #96: the same for the empty-equation removal and the native insert.
@MainActor
@Test func removalAndNativeInsertHoldTheUsersKeys() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.removeEquation()
    #expect(f.hold.events == ["hold@0", "release@2"])
    f.hold.events = []
    await #expect(throws: PagesBridgeError.self) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: FailingDialog())
    }
    #expect(f.hold.events.count == 2)
}

/// The tap's choice per event: ours pass; the user's key presses are kept; their key-ups
/// and modifier changes are dropped; other events pass.
@Test func keyboardHoldKeepsOnlyTheUsersKeyPresses() {
    #expect(holdDecision(type: .keyDown, ours: true) == .pass)
    #expect(holdDecision(type: .keyUp, ours: true) == .pass)
    #expect(holdDecision(type: .keyDown, ours: false) == .keep)
    #expect(holdDecision(type: .keyUp, ours: false) == .drop)
    #expect(holdDecision(type: .flagsChanged, ours: false) == .drop)
    #expect(holdDecision(type: .leftMouseDown, ours: false) == .pass)
}

/// #96 on screen: while we send Shift+Left, the event's own string follows the session's
/// Shift ("a" read as "A"). The key is translated with the event's own modifiers.
@MainActor
@Test func heldKeysIgnoreOurShift() throws {
    guard let layout = HeldKey.currentLayout() else { return } // no keyboard layout (CI)
    let src = CGEventSource(stateID: .privateState)
    let a = try #require(CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_A), keyDown: true))
    a.keyboardSetUnicodeString(stringLength: 1, unicodeString: Array("A".utf16))
    a.flags = []
    let lower = HeldKey.translate(CGKeyCode(kVK_ANSI_A), flags: [], layout: layout)
    #expect(HeldKey(a, layout: layout).text == lower)
    #expect(lower != "A")
    a.flags = .maskShift
    #expect(HeldKey(a, layout: layout).text == HeldKey.translate(CGKeyCode(kVK_ANSI_A), flags: .maskShift, layout: layout))
}

/// A held key is kept as its characters (exact, with Shift as typed), a shortcut or arrow
/// as its key and modifiers.
@Test func heldKeysKeepTheirCharacters() throws {
    let src = CGEventSource(stateID: .privateState)
    let a = try #require(CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true))
    a.keyboardSetUnicodeString(stringLength: 1, unicodeString: Array("A".utf16))
    a.flags = .maskShift
    #expect(HeldKey(a).text == "A")
    let cmdV = try #require(CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true))
    cmdV.keyboardSetUnicodeString(stringLength: 1, unicodeString: Array("v".utf16))
    cmdV.flags = .maskCommand
    #expect(HeldKey(cmdV) == HeldKey(text: nil, keyCode: 9, flags: CGEventFlags.maskCommand.rawValue))
    let left = try #require(CGEvent(keyboardEventSource: src, virtualKey: 123, keyDown: true))
    left.keyboardSetUnicodeString(stringLength: 1, unicodeString: [0xF702])
    #expect(HeldKey(left).text == nil)
}

/// #114: Pages is slow to handle the keys. The shift goes on the picture only once Shift+Left
/// is handled (not on the caret before it), and the reset to 0 only once Right is handled
/// (not on the still selected picture, which would lose its shift).
@MainActor
@Test func baselineStepsWaitForPagesToHandleTheKeys() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.selection.lag = 5
    f.host.keysTimeout = 10 // the lag is in reads; a loaded CI machine reads slowly
    let shifter = RecordingShifter(f.selection)
    f.host.shifter = shifter
    let p = try pdf("x")
    try await f.host.commit(p)
    #expect(shifter.calls.map(\.points) == [-p.descent, 0])
    #expect(shifter.calls.map(\.selected) == [true, false])
}

/// #114: Pages never handles Right (the picture stays selected). The reset is not sent: it
/// would take the picture's shift away. The error says the picture is in.
@MainActor
@Test func noResetWhileThePictureIsStillSelected() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.selection.stuck = .right
    let shifter = RecordingShifter(f.selection)
    f.host.shifter = shifter
    let p = try pdf("x")
    await #expect {
        try await f.host.commit(p)
    } throws: { error in
        guard case PagesBridgeError.insertedButNotFinished(let why) = error else { return false }
        return why.contains("could not be reset")
    }
    #expect(shifter.calls.map(\.points) == [-p.descent])
    #expect(f.host.target == .lastInsert)
}

/// #123: Cmd+E with a plain caret right after our equation. Like MathType, that is a new
/// equation at the caret: only a selected (clicked) picture is edited again. No Shift+Left.
@MainActor
@Test func cmdEWithACaretAfterAnEquationOpensANewOne() async throws {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let data = try pdf("a").data
    var selected = false
    keys.onSend = { key in
        if key == .shiftLeft { selected = true }
        // Nothing selected: Cmd+C copies nothing. After Shift+Left: the picture.
        if key == .copy, selected { pagesCopy(rich: "\u{FFFC}", plain: " ", pdf: data, to: pb) }
    }
    let host = try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb, isTrusted: true,
                                                 copyTimeout: 0.2)
    #expect(host == nil)
    #expect(keys.sent == [.copy])
}

@MainActor
private func keyDown(_ code: Int, _ text: String, _ flags: CGEventFlags = []) throws -> CGEvent {
    let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                 virtualKey: CGKeyCode(code), keyDown: true))
    e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
    e.flags = flags
    return e
}

/// #113: Cmd+Z or Cmd+S typed during a commit were typed again into Pages after it (undoing
/// our insert, or saving). Shortcuts are dropped, with one beep; text keys still go in.
@MainActor
@Test func heldShortcutsAreDroppedWithABeep() throws {
    let hold = KeyboardHold()
    var beeps = 0
    var replayed: [HeldKey] = []
    hold.beep = { beeps += 1 }
    hold.replay = { replayed = $0 }
    hold.take(try keyDown(kVK_ANSI_A, "a"))
    hold.take(try keyDown(kVK_ANSI_Z, "z", .maskCommand))
    hold.take(try keyDown(kVK_ANSI_S, "s", .maskControl))
    hold.take(try keyDown(kVK_ANSI_B, "b"))
    hold.release()
    #expect(replayed.map(\.text) == ["a", "b"])
    #expect(beeps == 1)
    // Nothing dropped: no beep.
    hold.take(try keyDown(kVK_ANSI_C, "c"))
    hold.release()
    #expect(beeps == 1)
}

/// #113: a dead key (Option+E, then E: é on the US layout) came back without the accent.
/// The held keys go through the layout's dead-key state, so they come back composed.
@MainActor
@Test func heldDeadKeysComeBackComposed() throws {
    guard let layout = HeldKey.currentLayout() else { return } // no keyboard layout (CI)
    guard HeldKey.translate(CGKeyCode(kVK_ANSI_E), flags: [], layout: layout) == "e" else { return } // not US
    let hold = KeyboardHold()
    var replayed: [HeldKey] = []
    hold.replay = { replayed = $0 }
    hold.use(layout: layout)
    hold.take(try keyDown(kVK_ANSI_X, "x"))
    hold.take(try keyDown(kVK_ANSI_E, "\u{B4}", .maskAlternate)) // dead acute
    hold.take(try keyDown(kVK_ANSI_E, "e"))
    hold.release()
    #expect(replayed.map(\.text) == ["x", "\u{E9}"])
    // A dead key left at the end comes back as the accent itself.
    hold.use(layout: layout)
    hold.take(try keyDown(kVK_ANSI_E, "\u{B4}", .maskAlternate))
    hold.release()
    #expect(replayed.map(\.text) == ["\u{B4}"])
}

// MARK: Pages-safe LaTeX (#130)

@MainActor
private final class RecordingDialog: NativeEquationDialog {
    var latex: [String] = []
    func insert(latex: String, pid: pid_t) async throws { self.latex.append(latex) }
    func cancel(pid: pid_t) {}
}

/// The fallback gives Pages the Pages-safe LaTeX: ⟦x⟧ as two brackets, not \llbracket.
@MainActor
@Test func nativeInsertTypesPagesSafeLaTeX() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let dialog = RecordingDialog()
    let e = Equation(root: Slot(items: [.char(Char("\u{27E6}")), .char(Char("x")), .char(Char("\u{27E7}"))]))
    try await f.host.insertNativeEquation(e, dialog: dialog)
    #expect(dialog.latex == ["[\\![ x]\\!]"])
}

/// Something Pages cannot take: refuse before touching Pages (no keys, no dialog), and say what.
@MainActor
@Test func nativeInsertRefusesUnsupportedLaTeXUpFront() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let dialog = RecordingDialog()
    let e = Equation(root: Slot(items: [.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))]))
    await #expect(throws: PagesBridgeError.unsupportedInPagesEquation(["frac"])) {
        try await f.host.insertNativeEquation(e, dialog: dialog, unsupported: ["frac"])
    }
    #expect(dialog.latex.isEmpty)
    #expect(f.keys.sent.isEmpty)
    #expect(PagesBridgeError.unsupportedInPagesEquation(["frac"]).description.contains("\\frac"))
}
