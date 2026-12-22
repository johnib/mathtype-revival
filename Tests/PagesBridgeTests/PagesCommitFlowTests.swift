// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import EditorUI
import MathCore
import MathExport
import Diagnostics
import Testing
@testable import PagesBridge

/// The Pages side, faked: keys are recorded, the Baseline Shift and activation succeed.
/// Cmd+C gives what `copied` says.
@MainActor
final class FakeKeys: KeySending {
    /// The keys, with the host's text-order moves (Control+B/F, #376) written as arrows.
    var sent: [KeySender.Key] = []
    /// The keys as posted.
    var posted: [KeySender.Key] = []
    var onSend: ((KeySender.Key) -> Void)?
    /// Sees every key, also when a test replaces `onSend`.
    var observer: ((KeySender.Key) -> Void)?
    init() { NoRealTime.check() }
    func send(_ posted: KeySender.Key) throws {
        self.posted.append(posted)
        guard let key = try PagesKeys.read(posted)?.asArrow else { return } // Pages does nothing with it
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
/// Times out on the picture's shift (the reset to 0 before the paste works).
private final class TimeoutShifter: BaselineShifting {
    var calls: [Double] = []
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        calls.append(points)
        if points == 0 { return ("0 pt", "0 pt") }
        throw PagesBridgeError.axTimeout(.moreTextOptionsPopover)
    }
}

@MainActor
private final class FailingDialog: NativeEquationDialog {
    var cancels = 0
    func insert(latex: String, pid: pid_t) async throws {
        throw PagesBridgeError.axElementNotFound(.closedEquationDialog)
    }
    func cancel(pid: pid_t) { cancels += 1 }
}

private let objectType = NSPasteboard.PasteboardType(PagesSelection.objectTypePrefix + "0123abcd")

/// What Pages writes for Cmd+C on a clicked picture: the original PDF in a resource type.
@MainActor
func pagesObjectCopy(_ pdf: Data, to pb: NSPasteboard) {
    SteppedPasteboard.copy(to: pb, [{ pb.setData(pdf, forType: objectType) }])
}

private let tspType = NSPasteboard.PasteboardType("com.apple.iWork.TSPData.12")

/// On each copy in Pages, also of text only.
let pagesType = NSPasteboard.PasteboardType("com.apple.iWork.TSPNativeData")

/// What Pages writes for Cmd+C on a text selection: our original PDF (if a picture of ours
/// is in it) as TSPData, the rich text (U+FFFC for each picture) as flat RTFD, and plain
/// text where a picture is a space. `atOnce`: a copy that the user made before. `attributes`: of the rich text.
@MainActor
func pagesCopy(rich: String, plain: String, pdf: Data?, to pb: NSPasteboard, atOnce: Bool = false,
               attributes: [NSAttributedString.Key: Any] = [:]) {
    var rest: [(NSPasteboard.PasteboardType, Data)] = []
    if let pdf { rest.append((tspType, pdf)) }
    if let d = pagesRichText(rich, pdf, attributes) { rest.append((PagesHost.flatRTFD, d)) }
    rest.append((.string, Data(plain.utf8)))
    SteppedPasteboard.copy(to: pb, [{ pb.setData(Data(), forType: pagesType) },
                                    { for (type, data) in rest { pb.setData(data, forType: type) } }])
    if atOnce { SteppedPasteboard.finish(pb) }
}

/// Each one is made one time (#522).
@MainActor private var richTexts: [String: [Data?: Data]] = [:]

@MainActor
private func pagesRichText(_ rich: String, _ pdf: Data?, _ attributes: [NSAttributedString.Key: Any]) -> Data? {
    if attributes.isEmpty, let made = richTexts[rich]?[pdf] { return made }
    // Each U+FFFC as a real attachment, as in Pages' rich text (a bare U+FFFC does not
    // survive the RTFD round trip).
    let s = NSMutableAttributedString()
    for ch in rich.unicodeScalars { // a U+200C is one Character with the picture before it
        if ch == "\u{FFFC}" {
            let w = FileWrapper(regularFileWithContents: pdf ?? Data("%PDF-".utf8))
            w.preferredFilename = "p.pdf"
            s.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: w)))
        } else {
            s.append(NSAttributedString(string: String(ch)))
        }
    }
    s.addAttributes(attributes, range: NSRange(location: 0, length: s.length))
    let made = s.rtfd(from: NSRange(location: 0, length: s.length), documentAttributes: [:])
    if attributes.isEmpty { richTexts[rich, default: [:]][pdf] = made }
    return made
}

/// What Pages writes for objects that are not one picture in the text: our PDFs as TSPData, and no text.
@MainActor
func pagesCopyOfObjectsNotInTheText(_ pdfs: [Data], to pb: NSPasteboard) {
    SteppedPasteboard.copy(to: pb, [{ pb.setData(Data(), forType: pagesType) }, {
        for (i, pdf) in pdfs.enumerated() { pb.setData(pdf, forType: .init("com.apple.iWork.TSPData.\(20 + i)")) }
    }])
}

/// A fake Pages document: Cmd+V puts the clipboard's picture before the caret; Cmd+C after
/// Shift+Left copies it back, unless the user moved the caret (then a letter is copied).
@MainActor
private final class Fake {
    let host: PagesHost
    let keys = FakeKeys()
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    let last = LastPaste()
    var lastPasted: Data? { last.picture }
    var lastPastedRTFD: Data? { last.rtfd }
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
        ClipboardLoan.on(pasteboard).quiet = .zero
        // Edit again: the picture is selected (clicked, or as text).
        selection.selected = target == .object || target == .selection
        hold.keys = keys
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesAnswers = { _ in true }
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pagesIsFront = { true }
        host.activator = {}
        host.pasteSettle = 0
        host.copyTimeout = 0.2
        host.objectCopyTimeout = 0.3
        keys.observer = { [selection] in selection.keySent($0) }
        keys.onSend = { [unowned self] key in
            last.keySent(key, pasteboard)
            if key == .copy {
                if last.isMark {
                    last.copy(to: pasteboard)
                } else if let onCopy {
                    onCopy()
                } else if caretMoved {
                    caretMoved = false // the next look is at the new equation
                    pagesCopy(rich: "n", plain: "n", pdf: nil, to: pasteboard)
                } else {
                    last.copy(to: pasteboard)
                }
            }
        }
    }

    /// What each Cmd+C before the paste copies, in order (`p` in the text: the old picture as an
    /// object). After the paste: the new picture and its U+200B.
    func copies(_ texts: String..., old: Data) {
        var left = texts
        last.forget()
        onCopy = { [unowned self] in
            if last.equations > 0 {
                last.copy(to: pasteboard)
            } else if !left.isEmpty {
                let text = left.removeFirst()
                if text == "p" { pagesObjectCopy(old, to: pasteboard) } else { pagesCopy(rich: text, plain: "", pdf: old, to: pasteboard) }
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
    /// Each read, and the reads before the paste: a wait for a caret reads again and again.
    private(set) var reads = 0
    private(set) var readsBeforePaste: Int?
    private var pending: (value: Bool, reads: Int)?
    func keySent(_ key: KeySender.Key) {
        if key == .paste, readsBeforePaste == nil { readsBeforePaste = reads }
        let value: Bool
        switch key {
        case .shiftLeft, .shiftRight: value = true
        case .paste, .backspace, .right, .left: value = false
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
        reads += 1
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

/// Records when the keyboard was held and released, counted in keys sent. Holds nest, as in
/// KeyboardHold: only the release of the last one ends the hold (#203).
@MainActor
final class FakeHold: KeyboardHolding {
    weak var keys: FakeKeys?
    var events: [String] = []
    private var depth = 0
    func hold(keepAppKeys: Bool) {
        depth += 1
        if depth == 1 { events.append("hold@\(keys?.sent.count ?? -1)") }
    }
    func release() {
        depth = max(depth - 1, 0)
        if depth == 0 { events.append("release@\(keys?.sent.count ?? -1)") }
    }
}

/// What one commit sends at a caret: the paste of the mark, Shift+Left twice and Cmd+C (it is the selection,
/// #554), the paste over it (the picture and its U+200B), Left, Shift+Left and Cmd+C (the picture is the
/// selection, for its shift), then Right twice (after the U+200B).
private let commitKeys: [KeySender.Key] = [.paste, .shiftLeft, .shiftLeft, .copy] + overTheMark
private let overTheMark: [KeySender.Key] = [.paste, .left, .shiftLeft, .copy, .right, .right]
/// After a clicked picture is deleted: the mark, then Right, Shift+Left three times and Cmd+C on the mark and
/// what follows it (#141).
private let markWithWhatFollows: [KeySender.Key] = [.paste, .right, .shiftLeft, .shiftLeft, .shiftLeft, .copy]
/// The user's character follows: the mark is selected alone.
private let theMarkAlone: [KeySender.Key] = [.right, .left, .shiftLeft, .shiftLeft, .copy]
/// Over an old picture with its U+200B: the paste, Shift+Left twice (both, for Use Default, #231), Cmd+C (they
/// are the selection), Right, Left, Shift+Left (the picture, for its shift), then Right twice.
private let overTheOldOne: [KeySender.Key] = [.paste, .shiftLeft, .shiftLeft, .copy, .right, .left, .shiftLeft, .right, .right]
/// After File > Update: select the picture and its U+200B before the caret and check them.
private let reselect: [KeySender.Key] = [.shiftLeft, .shiftLeft, .copy]
/// After an old picture is deleted alone, with no paste after it: Shift+Right, Cmd+C on the character after it;
/// not a U+200B, so Left puts the caret back (#141).
private let lookAfter: [KeySender.Key] = [.shiftRight, .copy, .left]
/// #179: a picture selected alone as text (the first Cmd+C). Right twice, Shift+Left twice and Cmd+C
/// show what is after it, while the picture is still there. (Looking after the deletion went wrong at
/// the end of the document: the caret was back before the letter in front of the picture.)
private let lookFirst: [KeySender.Key] = [.copy, .right, .right, .shiftLeft, .shiftLeft, .copy]
/// Then the picture alone, and a look at it: nothing else is deleted or replaced.
private let theOldOneAlone: [KeySender.Key] = [.right, .shiftLeft, .copy]
/// Deletes the selected picture and its U+200B from the caret after them (#109).
private let deleteBoth: [KeySender.Key] = [.right, .backspace, .backspace]

@MainActor
private func pdf(_ text: String) throws -> EquationPDF { try PDFWriter.make(Equation(root: Slot(text: text))) }

/// Makes editor windows: offscreen, and none may stay visible (#86).
@Suite(.noVisibleWindows, .noRealTime) struct PagesCommitFlowTests {}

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
    #expect(f.keys.sent == commitKeys + reselect + overTheOldOne)
    #expect(f.pasteboard.string(forType: .string) == "user text")
    #expect(f.pasteboard.data(forType: .pdf) == nil)
    #expect(updated == 0)
    // One hold from the Update to the end of the close commit (#203).
    #expect(f.hold.events == ["hold@0", "release@\(f.keys.sent.count)"])
}

/// #203: Cmd+S, then Cmd+W while the Update commit runs. The close's hold was ignored (one was
/// on), so the Update's release typed the user's keys into Pages before the close commit, which
/// then found them instead of the Update picture and added a second equation. The keys go in
/// once, after the close commit.
@MainActor
@Test func keysHeldDuringUpdateThenCloseGoInAfterTheCloseCommit() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let hold = KeyboardHold()
    var deliveredAt: [Int] = []
    let keys = f.keys
    hold.replay = { _ in deliveredAt.append(keys.sent.count) }
    f.host.keyboardHold = hold
    let c = EditorWindowController(host: f.host)
    c.showWindow(nil)
    c.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    c.updateHost(nil)
    hold.take(try keyDown(kVK_ANSI_A, "a")) // typed right after Cmd+S
    c.window?.performClose(nil)             // Cmd+W while Update runs
    hold.take(try keyDown(kVK_ANSI_B, "b")) // typed after Cmd+W, for after the equation
    await c.commitTask?.value
    #expect(deliveredAt == [f.keys.sent.count])
    #expect(f.keys.sent == commitKeys + reselect + overTheOldOne)
}

/// #76, picture clicked (object): the failed native insert already sent Backspace (the picture
/// is gone). The close must not send Backspace again: it would delete the user's character. It looks
/// whether an Undo brought the picture back.
@MainActor
@Test func failedNativeInsertOnObjectDoesNotDeleteAgain() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("p", "n", "ab", old: try pdf("a").data)
    await #expect(throws: PagesBridgeError.self) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: FailingDialog())
    }
    #expect(f.keys.sent == [.copy, .backspace] + lookAfter)
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == [.copy, .backspace] + lookAfter + reselect + [.right] + commitKeys)
}

/// #76, after File > Update: the failed native insert already deleted the picture. The close selects
/// the user's text, sees that it is not the picture, and deletes nothing.
@MainActor
@Test func failedNativeInsertAfterUpdateDoesNotDeleteAgain() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    #expect(f.host.target == .lastInsert)
    f.keys.sent = []
    await #expect(throws: PagesBridgeError.self) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: FailingDialog())
    }
    #expect(f.keys.sent == reselect + deleteBoth)
    f.caretMoved = true // the user's letter is before the caret now
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == reselect + deleteBoth + reselect + [.right] + commitKeys)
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

/// Cmd+C gives nothing (Pages did not answer): no paste at all (a second picture), Right
/// puts the caret back, and the next close checks again.
@MainActor
@Test func commitWhenTheCheckCopyGetsNoAnswerPastesNothing() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    f.keys.sent = []
    f.keys.onSend = nil
    await #expect(throws: PagesBridgeError.noCopyAnswer) { try await f.host.commit(pdf("y")) }
    #expect(f.keys.sent == reselect + [.right])
    #expect(f.host.target == .lastInsert)
}

/// #132 for File > Update (seen on screen): right after Pages comes to the front, the check's
/// Cmd+C took over a second; with the 1 s wait the check failed and a second picture went
/// in next to the first. The check waits as long as for a clicked picture.
@MainActor
@Test func slowCheckCopyAfterUpdateStillReplacesThePicture() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.copyTimeout = 0.2
    f.host.objectCopyTimeout = 30 // the 0.6 s answer passes the short wait only (#298)
    try await f.host.commit(pdf("x"))
    f.keys.sent = []
    f.onCopy = {
        let pasted = f.lastPasted
        FreeTime.clock.after(.milliseconds(600)) {
            pagesCopy(rich: "\u{FFFC}\u{200B}", plain: " ", pdf: pasted, to: f.pasteboard)
        }
    }
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == reselect + overTheOldOne)
}

@MainActor
private func editSelection(rich: String, plain: String) async throws -> PagesHost? {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let data = try pdf("a").data
    keys.onSend = { if $0 == .copy { pagesCopy(rich: rich, plain: plain, pdf: data, to: pb) } }
    return try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb,
                                             selection: FixedSelection(selected: true), isTrusted: true)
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

/// #476: two clicked equations, or one that floats on the page. Pages copies the equation, but no rich text
/// with it, so the close could not replace it (MTR-303): the open says so. Seen on screen for two objects:
/// the editor opened one of the two.
@MainActor
@Test(arguments: [["a"], ["a", "b"]])
func editAgainRefusesObjectsThatAreNotOneEquationInTheText(_ equations: [String]) async throws {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let pdfs = try equations.map { try pdf($0).data }
    keys.onSend = { if $0 == .copy { pagesCopyOfObjectsNotInTheText(pdfs, to: pb) } }
    await #expect(throws: PagesBridgeError.selectionNotInTheText) {
        _ = try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb,
                                              selection: FixedSelection(selected: true), isTrusted: true)
    }
}

/// A way that the message for it gives: the editor pastes the equation from Pages' copy.
@MainActor
@Test func theEditorPastesAFloatingEquation() throws {
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    pagesCopyOfObjectsNotInTheText([try pdf("a").data], to: pb)
    SteppedPasteboard.finish(pb)
    #expect(PagesSelection.equationPDF(on: pb)?.contents.equation == Equation(root: Slot(text: "a")))
    let text = CommitAlert.refusedOpen(PagesBridgeError.selectionNotInTheText).info
    #expect(text.contains("copy it, click in the text where it goes, press Cmd+E and paste it into the editor"))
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
    f.copies("p", old: try pdf("a").data)
    f.last.follows = "n"
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == [.copy, .backspace] + markWithWhatFollows + theMarkAlone + overTheMark)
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
    f.selection.selected = false // Edit > Copy off: a caret
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == commitKeys)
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
    #expect(f.keys.sent == commitKeys + reselect + deleteBoth)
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
        if target == .object {
            f.copies("p", "n", old: try pdf("a").data)
        } else {
            f.copies("\u{FFFC}", "\u{FFFC}n", "\u{FFFC}", old: try pdf("a").data)
        }
        try await f.host.removeEquation()
        // The selection is looked at first (#97).
        #expect(f.keys.sent == (target == .object ? [.copy, .backspace] + lookAfter
                                : lookFirst + [.left] + theOldOneAlone + [.right, .backspace]), "\(target)")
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
    await #expect(throws: PagesBridgeError.insertedButNotFinished(stage: .baseline, cause: .axTimeout(.moreTextOptionsPopover))) {
        try await f.host.commit(p)
    }
    #expect(f.keys.sent == commitKeys)
    #expect(shifter.calls == [-p.descent]) // no reset: the mark has the default shift
    #expect(f.host.target == .lastInsert)
    f.keys.sent = []
    f.host.shifter = FakeShifter()
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == reselect + overTheOldOne)
}

@Test func baselineShifterSeesAGearScrolledOutOfTheInspector() {
    let inspector = CGRect(x: 995, y: 244, width: 270, height: 680)
    #expect(BaselineShifter.isVisible(CGRect(x: 1170, y: 353, width: 80, height: 26), in: inspector))
    #expect(!BaselineShifter.isVisible(CGRect(x: 1170, y: 230, width: 80, height: 26), in: inspector))
    #expect(!BaselineShifter.isVisible(CGRect(x: 1170, y: 100, width: 80, height: 26), in: inspector))
    #expect(!BaselineShifter.isVisible(.zero, in: inspector))
}

/// #97 with an empty equation: the clicked picture is no longer selected (a caret). Nothing
/// is deleted.
@MainActor
@Test func emptyCloseAfterTheClickedPictureWasDeselectedDeletesNothing() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.selection.selected = false // Edit > Copy off: a caret
    f.onCopy = {}
    try await f.host.removeEquation()
    #expect(f.keys.sent.isEmpty)
}

/// A Baseline Shift that fails on the n-th call.
private struct FailingShifter: BaselineShifting {
    let failOn: Int
    let calls: Counter
    final class Counter { var n = 0 }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        calls.n += 1
        if calls.n == failOn { throw PagesBridgeError.axTimeout(.moreTextOptionsPopover) }
        return ("0 pt", "0 pt")
    }
}

/// #99: the picture went in, then a Baseline Shift step failed (the user typed and closed the
/// popover). The error must say the equation is in, not that it could not be put in.
@MainActor
@Test func failureAfterThePasteSaysTheEquationIsIn() async throws {
    for step in [1] {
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
    f.copies("\u{FFFC}", "\u{FFFC}x", "\u{FFFC}", old: try pdf("a").data) // a letter after it
    try await f.host.removeEquation()
    #expect(f.hold.events == ["hold@0", "release@\(lookFirst.count + 6)"])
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
    #expect(holdDecision(type: .flagsChanged, ours: false) == .pass) // #198
    #expect(holdDecision(type: .leftMouseDown, ours: false) == .pass)
}

/// #96 on screen: while we send Shift+Left, the event's own string follows the session's
/// Shift ("a" read as "A"). The key is translated with the event's own modifiers.
@MainActor
@Test func heldKeysIgnoreOurShift() throws {
    let layout = try MacLayouts.us()
    let src = CGEventSource(stateID: .privateState)
    let a = try #require(CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_A), keyDown: true))
    a.keyboardSetUnicodeString(stringLength: 1, unicodeString: Array("A".utf16))
    a.setIntegerValueField(.eventSourceUnixProcessID, value: 0) // from the keyboard, not from a program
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
    #expect(shifter.calls.map(\.points) == [-p.descent])
    #expect(shifter.calls.map(\.selected) == [true])
}

/// #114: Pages never handles Shift+Left (no selection). The picture's shift is not sent: it
/// would go on the caret, and from it on the text typed next. #191: Pages may not have handled
/// the paste either, so the error does not say the picture is in; the next close checks.
@MainActor
@Test func noShiftWhileThePictureIsNotSelected() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.selection.stuck = .shiftLeft
    let shifter = RecordingShifter(f.selection)
    f.host.shifter = shifter
    let p = try pdf("x")
    await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await f.host.commit(p) }
    #expect(shifter.calls.isEmpty)
    #expect(f.host.target == .lastInsert)
}

/// #133: the paste is the picture and a U+200B; the shift goes on the picture only, and the
/// commit ends with the caret after the U+200B (its shift 0), not right after the picture.
/// No reset before the paste (#149: the paste does not take the caret's attributes).
@MainActor
@Test func thePasteIsThePictureAndItsZeroWidthSpace() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    var order: [String] = []
    final class OrderShifter: BaselineShifting {
        let log: (String) -> Void
        init(_ log: @escaping (String) -> Void) { self.log = log }
        func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
            log("shift \(points == 0 ? "0" : "picture")")
            return ("0 pt", "0 pt")
        }
    }
    f.host.shifter = OrderShifter { order.append($0) }
    let seen = f.keys.onSend
    f.keys.onSend = { key in
        order.append(key == .paste ? "paste" : key == .copy ? "copy" : key == .left ? "left" : key == .shiftLeft ? "shiftLeft" : "right")
        seen?(key)
    }
    try await f.host.commit(pdf("x"))
    #expect(order == ["paste", "shiftLeft", "shiftLeft", "copy", "paste", "left", "shiftLeft", "copy",
                      "shift picture", "right", "right"])
    // The pasted text is the picture and a U+200B after it.
    let rtfd = try #require(f.lastPastedRTFD)
    #expect(NSAttributedString(rtfd: rtfd, documentAttributes: nil)?.string == "\u{FFFC}\u{200B}")
}

/// #132: edit again on a clicked picture. Right after Pages comes to the front, its Cmd+C took
/// 1.2-1.3 s, more than the 1 s wait: the check took it for a caret, and the paste over the
/// still selected picture made a floating copy. The clicked picture's check waits longer.
@MainActor
@Test func slowCopyOfTheClickedPictureStillReplacesIt() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.host.copyTimeout = 0.2
    f.host.objectCopyTimeout = 30 // the 0.6 s answer passes the short wait only (#298)
    let original = try pdf("a").data
    f.copies("p", old: original)
    let copy = f.onCopy
    f.onCopy = {
        guard f.keys.sent == [.copy] else { copy?(); return }
        FreeTime.clock.after(.milliseconds(600)) {
            copy?()
        }
    }
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == [.copy, .backspace] + markWithWhatFollows + overTheMark)
}

/// #132: the picture is selected but Pages never answers Cmd+C. Nothing is pasted (a paste
/// over the selected picture makes a floating copy); the next close tries again.
@MainActor
@Test func noCopyAnswerOnTheClickedPicturePastesNothing() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.host.objectCopyTimeout = 0.3
    f.onCopy = {}
    await #expect(throws: PagesBridgeError.noCopyAnswer) { try await f.host.commit(pdf("b")) }
    #expect(f.keys.sent == [.copy])
    #expect(f.host.target == .object)
}

/// Another program writes to the clipboard after Pages copied the clicked picture. One time: the
/// picture is replaced. Each time: nothing is deleted or pasted, and the next close tries again.
@MainActor
@Test func aWriteByAnotherProgramOnTheClickedPicture() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    let original = try pdf("a").data
    var writes = Int.max
    f.onCopy = {
        if f.keys.sent.contains(.paste) {
            return f.last.copy(to: f.pasteboard)
        }
        pagesObjectCopy(original, to: f.pasteboard)
        guard writes > 0 else { return }
        writes -= 1
        f.pasteboard.clearContents()
        f.pasteboard.setString("another program", forType: .string)
    }
    await #expect(throws: PagesBridgeError.clipboardChanged) { try await f.host.commit(pdf("b")) }
    #expect(f.keys.sent == [.copy, .copy, .copy])
    #expect(f.host.target == .object)
    f.keys.sent = []
    writes = 1
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == [.copy, .copy, .backspace] + markWithWhatFollows + overTheMark)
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
    let host = try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb,
                                                 selection: FixedSelection(selected: false), isTrusted: true,
                                                 copyTimeout: 0.2)
    #expect(host == nil)
    #expect(keys.sent.isEmpty)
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
    let layout = try MacLayouts.us()
    let hold = KeyboardHold()
    var replayed: [HeldKey] = []
    hold.replay = { replayed = $0 }
    hold.use(layout: layout)
    hold.take(try keyDown(kVK_ANSI_X, "x"))
    hold.take(try keyDown(kVK_ANSI_E, "\u{B4}", .maskAlternate)) // dead acute
    hold.take(try keyDown(kVK_ANSI_E, "e"))
    hold.release()
    #expect(replayed.map(\.text) == ["x", "\u{E9}"])
    // A dead key left at the end comes back as the key itself: the next key, after the hold, composes.
    hold.use(layout: layout)
    hold.take(try keyDown(kVK_ANSI_E, "\u{B4}", .maskAlternate))
    hold.release()
    #expect(replayed == [HeldKey(text: nil, keyCode: CGKeyCode(kVK_ANSI_E), flags: CGEventFlags.maskAlternate.rawValue)])
}

/// #141: edit again on a clicked picture deleted only the picture; its U+200B stayed, and the
/// paste added another, so they piled up (N+1 after N edits). After the old picture is gone,
/// Shift+Right and Cmd+C look at the character after it: a U+200B is deleted too.
@MainActor
@Test func reEditKeepsOneZeroWidthSpace() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("p", old: try pdf("a").data) // the clicked picture
    f.last.follows = "\u{200B}"
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == [.copy, .backspace] + markWithWhatFollows + overTheMark) // the paste goes over it too
}

/// #141: the character after the old picture is the user's (an older picture without a
/// U+200B): Left puts the caret back, nothing else is deleted.
@MainActor
@Test func reEditKeepsTheUsersCharacterAfterThePicture() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("p", old: try pdf("a").data)
    f.last.follows = "x"
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == [.copy, .backspace] + markWithWhatFollows + theMarkAlone + overTheMark)
}

/// #141: edit again of a picture selected as text (one character) also drops its U+200B; an
/// empty edit removes both.
@MainActor
@Test func reEditOfATextSelectionDropsTheZeroWidthSpaceToo() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("\u{FFFC}", "\u{FFFC}\u{200B}", old: try pdf("a").data)
    try await f.host.removeEquation()
    #expect(f.keys.sent == lookFirst + deleteBoth)
}

/// #141 on screen: the look at the character after the old picture is the first Cmd+C after
/// Pages comes to the front, which can take over a second (#132). With the 1 s wait it gave
/// up, and the U+200B stayed. It waits as long as the clicked picture's check.
@MainActor
@Test func slowLookAfterTheOldPictureStillDropsItsZeroWidthSpace() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.host.copyTimeout = 0.2
    f.host.objectCopyTimeout = 30 // the 0.6 s answer passes the short wait only (#298)
    f.copies("\u{FFFC}", "\u{FFFC}\u{200B}", old: try pdf("a").data)
    let copy = f.onCopy
    f.onCopy = {
        FreeTime.clock.after(.milliseconds(600)) {
            copy?()
        }
    }
    try await f.host.removeEquation()
    #expect(f.keys.sent == lookFirst + deleteBoth)
}

/// Edit > Copy as a fixed answer.
@MainActor
private struct FixedSelection: SelectionReading {
    let selected: Bool?
    func hasSelection(pid: pid_t) -> Bool? { selected }
}

/// #143: Cmd+E on picture + U+200B selected (seen on screen) said "no equation selected": the
/// edit-again Cmd+C waited only 0.3 s while Pages was still busy. With a selection it waits
/// up to 1 s, and the picture + U+200B counts as our equation (2 characters to replace).
@MainActor
@Test func slowCopyOfPictureAndZeroWidthSpaceIsEditedAgain() async throws {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let data = try pdf("a").data
    keys.onSend = { key in
        guard key == .copy else { return }
        FreeTime.clock.after(.milliseconds(500)) {
            pagesCopy(rich: "\u{FFFC}\u{200B}", plain: " ", pdf: data, to: pb)
        }
    }
    // A 30 s wait in place of the 3 s default: a busy machine cannot push the 0.5 s answer
    // past it (#298).
    let host = try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb,
                                                 selection: FixedSelection(selected: true), isTrusted: true,
                                                 copyTimeout: 30)
    #expect(host?.target == .selection)
    #expect(host?.selectedLength == 2)
}

/// A plain caret (Edit > Copy off): a new equation at once, no Cmd+C and no wait (#136).
@MainActor
@Test func cmdEWithACaretSendsNoCopy() async throws {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let selection = FakeSelection() // a caret
    let host = try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb,
                                                 selection: selection, isTrusted: true)
    #expect(host == nil)
    #expect(keys.sent.isEmpty)
    #expect(selection.reads == 1, "one read is enough: no wait")
}

/// #137: the reset before the paste goes through `reset` (Use Default in Pages, no popover),
/// the picture shift through the popover. No fixed paste wait by default.
@MainActor
@Test(arguments: [false, true])
func useDefaultIsOnlyForAShiftThatIsThere(overTheOldOne: Bool) async throws {
    final class Recorder: BaselineShifting {
        var calls: [String] = []
        func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
            calls.append("apply \(points)")
            return ("0 pt", "0 pt")
        }
        func reset(pid: pid_t) throws -> String {
            calls.append("reset")
            return "Use Default"
        }
    }
    let f = overTheOldOne ? Fake(target: .selection) : Fake()
    defer { f.pasteboard.releaseGlobally() }
    if overTheOldOne { f.copies("\u{FFFC}\u{200B}", old: try pdf("a").data) }
    let r = Recorder()
    f.host.shifter = r
    let p = try pdf("x")
    try await f.host.commit(p)
    // The paste over the old picture takes its shift: one reset on the picture and its U+200B (#231).
    #expect(r.calls == (overTheOldOne ? ["reset"] : []) + ["apply \(-p.descent)"])
    #expect(PagesHost(app: .current).pasteSettle == 0)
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

/// #149: the paste takes the attributes of the character before the caret (seen on screen:
/// text at -7 pt before it, the picture came in at -7 after Use Default and after 0 in the
/// field). The U+200B came in at -7 too, and the text typed after it, and the next equation.
/// The picture's shift step reads what the paste brought ("before"); if it is not 0, the U+200B
/// is selected (Right, Shift+Right) and set to 0.
@MainActor
@Test func aShiftThePasteTookIsClearedFromTheZeroWidthSpace() async throws {
    final class Inherited: BaselineShifting {
        var calls: [(Double, Bool)] = []
        let selection: FakeSelection
        init(_ s: FakeSelection) { selection = s }
        func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
            calls.append((points, selection.selected))
            return (points == 0 ? "" : "-7 pt", "\(points) pt")
        }
    }
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let s = Inherited(f.selection)
    f.host.shifter = s
    let p = try pdf("x")
    try await f.host.commit(p)
    // The picture; a "before" not 0 still resets the U+200B.
    #expect(s.calls.map(\.0) == [-p.descent, 0])
    #expect(s.calls.map(\.1) == [true, true])
    #expect(f.keys.sent == commitKeys.dropLast() + [.shiftRight, .right])
}

/// The common case: the paste brought no shift; nothing more is sent, and no reset before the
/// paste either (it did nothing: the paste does not take the caret's typing attributes).
@MainActor
@Test func noShiftThePasteTookCostsNothingMore() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let shifter = RecordingShifter(f.selection)
    f.host.shifter = shifter
    let p = try pdf("x")
    try await f.host.commit(p)
    #expect(shifter.calls.map(\.points) == [-p.descent])
    #expect(f.keys.sent == commitKeys)
}

/// Edit > Copy read: no answer for the first `busy` reads (Pages busy), then `value`.
@MainActor
private final class BusySelection: SelectionReading {
    var busy: Int
    let value: Bool
    var reads = 0
    init(busy: Int, then value: Bool) { self.busy = busy; self.value = value }
    func hasSelection(pid: pid_t) -> Bool? {
        reads += 1
        if busy > 0 { busy -= 1; return nil }
        return value
    }
}

/// #169: Cmd+E with a caret while Pages is busy: the Edit > Copy read gave no answer, so the
/// open went on to a Cmd+C that waited the whole 1 s copy timeout. The read is tried again;
/// a caret opens a new equation at once, with no Cmd+C.
@MainActor
@Test func newEquationOpenReadsTheSelectionAgainInsteadOfWaitingForCmdC() async throws {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let reader = BusySelection(busy: 3, then: false)
    // A long read deadline: a loaded machine may not reach the 4th read in 0.6 s (#254). No
    // Cmd+C is what kept the open from waiting the copy timeout.
    let host = try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb, selection: reader,
                                                 isTrusted: true, copyTimeout: 1.0, selectionTimeout: 60)
    #expect(host == nil)
    #expect(!keys.sent.contains(.copy))
    #expect(reader.reads == 4)
}

/// #168: keys typed between Cmd+E and the editor window are held for the editor, shortcuts
/// too (Cmd+T starts a template there). The commit's hold still drops shortcuts (#113).
@MainActor
@Test func openHoldKeepsShortcutsForTheEditor() throws {
    let hold = KeyboardHold()
    hold.keepsShortcuts = true
    var replayed: [HeldKey] = []
    var beeps = 0
    hold.replay = { replayed = $0 }
    hold.beep = { beeps += 1 }
    hold.take(try keyDown(kVK_ANSI_Y, "y"))
    hold.take(try keyDown(kVK_ANSI_T, "t", .maskCommand))
    hold.take(try keyDown(kVK_ANSI_X, "x"))
    hold.release()
    #expect(replayed.count == 3)
    #expect(replayed.map(\.text) == ["y", nil, "x"])
    #expect(replayed[1].keyCode == CGKeyCode(kVK_ANSI_T))
    #expect(CGEventFlags(rawValue: replayed[1].flags).contains(.maskCommand))
    #expect(beeps == 0)
}

/// Waits until `done`, for at most `seconds` of the clock of the test: a timer's end, without a fixed sleep
/// that it may outlast (#254).
@MainActor
private func waitUntil(seconds: Double = 30, _ done: () -> Bool) async throws {
    let end = FreeTime.clock.now + .seconds(seconds)
    while !done(), FreeTime.clock.now < end { try await FreeTime.sleep(for: .milliseconds(10)) }
}

/// #204: the open hold was released 3 s after Cmd+E, whatever the open did. The edit-again
/// read (up to 3.6 s) or a running commit that Cmd+E waits for were still going: the keys went
/// into Pages there (over the selected equation, or between the commit's keys). The hold now
/// lasts until the open is done; then until the editor window is key, at most `afterOpen`.
@MainActor
@Test func theOpenHoldLastsUntilTheOpenIsDone() async throws {
    let hold = FakeHold()
    let open = OpenKeyHold(hold)
    open.afterOpen = 0.05
    open.limit = 600 // never reached here
    open.begin()
    try await FreeTime.sleep(for: .milliseconds(300)) // the read, or the commit, still runs
    #expect(hold.events == ["hold@-1"])
    open.opened() // the editor is shown; its window never became key
    try await waitUntil { !open.isHolding }
    #expect(hold.events == ["hold@-1", "release@-1"])
    // The editor window is key (or the open failed): released at once, and only once.
    hold.events = []
    open.begin()
    open.end()
    open.end()
    #expect(hold.events == ["hold@-1", "release@-1"])
}

/// #476: a Cmd+E that shows a message and no editor. The letters typed after it were for the equation: in
/// Pages they would go over the selection.
@MainActor
@Test func aRefusedOpenTypesNoKeys() {
    final class Hold: KeyboardHolding {
        var events: [String] = []
        func hold(keepAppKeys: Bool) { events.append("hold") }
        func release() { events.append("types") }
        func releaseWithoutTyping() { events.append("drops") }
    }
    let hold = Hold(), open = OpenKeyHold(hold)
    open.begin()
    open.end(typing: false)
    open.end()
    #expect(hold.events == ["hold", "drops"])
}

/// #204: an open that never ends (a hang) does not hold the keyboard for ever.
@MainActor
@Test func theOpenHoldEndsAtItsLimit() async throws {
    let hold = FakeHold()
    let open = OpenKeyHold(hold)
    open.afterOpen = 600 // never started: the open does not end
    open.limit = 0.1
    open.begin()
    try await waitUntil { !open.isHolding }
    #expect(hold.events == ["hold@-1", "release@-1"])
    #expect(!open.isHolding)
}

/// #168: a Cmd+E typed while the editor opens is held for the editor (superscript there); the
/// commit's hold still lets it through to the hot key (#138).
@MainActor
@Test func openHoldKeepsCmdEForTheEditor() throws {
    let cmdE = try keyDown(kVK_ANSI_E, "e", .maskCommand)
    let commit = KeyboardHold()
    #expect(commit.decide(.keyDown, cmdE) == .pass)
    let open = KeyboardHold()
    open.passesHotKey = false
    #expect(open.decide(.keyDown, cmdE) == .keep)
}

/// #207, #213: keys typed in the same instant as Cmd+E (Cmd+W, or the equation in Fast Insert)
/// went to Pages: the hold's tap came up only once the hot key reached our main thread. While
/// Cmd+E is ours the open hold's tap is up (armed), and the Cmd+E press itself starts the
/// hold, so every key after it is kept for the editor.
@MainActor
@Test func theArmedOpenHoldStartsAtTheCmdEPressItself() throws {
    let hold = KeyboardHold.forOpen()
    var replayed: [HeldKey] = []
    hold.replay = { replayed += $0 }
    hold.frontmost = { getpid() }
    hold.keyboardApp = { getpid() }
    hold.beginArmed() // as arm() does, without the tap
    defer { hold.disarm() }
    let a = try keyDown(kVK_ANSI_A, "a")
    #expect(hold.handle(.keyDown, a) != nil) // before Cmd+E: typed into Pages
    #expect(hold.handle(.keyDown, try keyDown(kVK_ANSI_E, "e", .maskCommand)) != nil) // to the hot key
    #expect(hold.handle(.keyDown, try keyDown(kVK_ANSI_W, "w", .maskCommand)) == nil) // the same instant
    #expect(hold.handle(.keyDown, try keyDown(kVK_ANSI_Y, "y")) == nil)
    hold.hold() // the hot key handler, later: takes the hold over with its keys
    hold.release()
    #expect(replayed.map(\.keyCode) == [CGKeyCode(kVK_ANSI_W), CGKeyCode(kVK_ANSI_Y)])
    #expect(hold.handle(.keyDown, a) != nil) // armed again, not held
}

/// #207 on screen: the open hold dropped the key-up of the Cmd+E that started it. After that
/// the hot key did not fire for the next Cmd+E: the tap held the keys and let them go a second
/// later into Pages, at every try. The key-up of the hot key's key always passes.
@MainActor
@Test func theHoldLetsTheCmdEKeyUpThrough() throws {
    let open = KeyboardHold.forOpen()
    let up = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                  virtualKey: CGKeyCode(kVK_ANSI_E), keyDown: false))
    up.flags = .maskCommand
    #expect(open.decide(.keyUp, up) == .pass)
    up.flags = [] // Cmd let go first
    #expect(open.decide(.keyUp, up) == .pass)
    let commit = KeyboardHold()
    #expect(commit.decide(.keyUp, up) == .pass)
    // Other key-ups are still dropped.
    let x = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                 virtualKey: CGKeyCode(kVK_ANSI_X), keyDown: false))
    #expect(open.decide(.keyUp, x) == .drop)
}

/// #207: a Cmd+E press the hot key handler never takes (the hot key was just turned off) does
/// not keep the keyboard: the keys go on to the front app.
@MainActor
@Test func anUnclaimedCmdEHoldLetsTheKeysGo() async throws {
    let hold = KeyboardHold.forOpen()
    hold.unclaimedAfter = 0.05
    var replayed: [HeldKey] = []
    hold.replay = { replayed += $0 }
    hold.frontmost = { getpid() }
    hold.keyboardApp = { getpid() }
    hold.beginArmed()
    defer { hold.disarm() }
    let x = try keyDown(kVK_ANSI_X, "x")
    _ = hold.handle(.keyDown, try keyDown(kVK_ANSI_E, "e", .maskCommand))
    #expect(hold.handle(.keyDown, x) == nil)
    try await waitUntil { !replayed.isEmpty }
    #expect(replayed.map(\.text) == ["x"])
    #expect(hold.handle(.keyDown, x) != nil)
}

/// #207: a Cmd+E that opens nothing new ends the hold its tap started at once; an open in
/// progress keeps its hold.
@MainActor
@Test func aCmdEThatOpensNothingEndsTheTapsHold() {
    let hold = FakeHold()
    let open = OpenKeyHold(hold)
    open.cancel()
    #expect(hold.events == ["release@-1"])
    hold.events = []
    open.begin()
    open.cancel()
    #expect(hold.events == ["hold@-1"])
    open.end()
}

/// #207: the open hold's tap is armed only while Cmd+E is ours (the hot key registered).
@MainActor
@Test func theHotKeyGateSaysWhenCmdEIsOurs() {
    let gate = AppGatedHotKey(hotKey: HotKey(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(cmdKey)) {},
                              bundleIDs: ["com.example.none"])
    var seen: [Bool] = []
    gate.onUpdate = { seen.append($0) }
    gate.update(frontmost: "com.apple.TextEdit")
    #expect(seen == [false])
}

/// #216 on screen: a hold the tap started at Cmd+E did not know the front app until the hot
/// key handler took it, so keys typed in TextEdit then were held, and kept out at the end (lost).
/// While armed, the hold follows the front app, also between holds.
@MainActor
@Test func theArmedOpenHoldFollowsTheFrontApp() throws {
    let hold = KeyboardHold.forOpen(isPages: { $0 == 42 })
    var front: pid_t = 7 // TextEdit
    hold.frontmost = { front }
    hold.arm()
    defer { hold.disarm() }
    let x = try keyDown(kVK_ANSI_X, "x")
    #expect(hold.decide(.keyDown, x) == .pass)
    hold.hold()
    hold.release()
    #expect(hold.decide(.keyDown, x) == .pass) // still armed: still follows the front app
    front = 42
    hold.noteFront(front)
    #expect(hold.decide(.keyDown, x) == .keep)
}

/// #240: a Cmd+E right after Close and Return. The commit blocked the main thread (AX waits
/// sleep on it) longer than `unclaimedAfter`; when it was free, the timer ran before the hot
/// key handler and let the keys go into Pages in the middle of the commit. Only time the main
/// thread was free counts. (The clock jumps here for the blocked time: a real block slows the
/// other tests, which run at the same time.)
@MainActor
@Test func theUnclaimedTimeCountsOnlyWhileTheMainThreadIsFree() async throws {
    let hold = KeyboardHold.forOpen()
    hold.unclaimedAfter = 0.3
    // While blocked, each look at the clock is 0.4 s on: every step comes late.
    var blocked = false
    var jump: Duration = .zero
    hold.now = {
        if blocked { jump += .milliseconds(400) }
        return FreeTime.clock.now + jump
    }
    var replayed: [HeldKey] = []
    hold.replay = { replayed += $0 }
    hold.frontmost = { getpid() }
    hold.keyboardApp = { getpid() }
    hold.beginArmed()
    defer { hold.disarm() }
    _ = hold.handle(.keyDown, try keyDown(kVK_ANSI_E, "e", .maskCommand)) // the tap starts the hold
    #expect(hold.handle(.keyDown, try keyDown(kVK_ANSI_Y, "y")) == nil)  // kept for the editor
    blocked = true // the commit's AX waits, on the main thread
    try await FreeTime.sleep(for: .milliseconds(450)) // past `unclaimedAfter`; the handler waits
    blocked = false
    // Still held for the hot key handler (it takes the hold over, as in
    // theArmedOpenHoldStartsAtTheCmdEPressItself; no real tap here).
    #expect(replayed.isEmpty)
    #expect(hold.kept.map(\.text) == ["y"])
    hold.release()
    #expect(replayed.map(\.text) == ["y"])
}

/// #216: the open hold kept the keys of every app. Keys typed in another app during the open
/// are that app's: they pass, as for the commit's hold (#191).
@MainActor
@Test func theOpenHoldKeepsOnlyKeysForPagesAndUs() throws {
    let pages: pid_t = 42
    let hold = KeyboardHold.forOpen(isPages: { $0 == pages })
    #expect(hold.keepsShortcuts)
    #expect(!hold.passesHotKey)
    #expect(hold.allowedFront?(pages) == true)
    #expect(hold.allowedFront?(getpid()) == true)
    #expect(hold.allowedFront?(7) == false)
    let x = try keyDown(kVK_ANSI_X, "x")
    hold.noteFront(7) // TextEdit in front
    #expect(hold.decide(.keyDown, x) == .pass)
    hold.noteFront(pages)
    #expect(hold.decide(.keyDown, x) == .keep)
}

/// A clicked picture has the focus, not the text, until it is deleted: Insert > Line Break is off.
@MainActor
private func objectFocus(_ f: Fake) -> any TextCaretReading {
    final class Focus: TextCaretReading {
        let keys: FakeKeys
        init(_ keys: FakeKeys) { self.keys = keys }
        func hasTextFocus(pid: pid_t) -> Bool? { MainActor.assumeIsolated { keys.sent.contains(.backspace) } }
    }
    return Focus(f.keys)
}

/// #170: the editor kept the keyboard from open to close, so Pages got no click: the clicked
/// picture is still selected. No Cmd+C check (about 1.1 s for a picture) before Backspace.
@MainActor
@Test func clickedPictureIsDeletedWithoutTheCopyCheckWhenNothingReachedPages() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.copies(old: try pdf("a").data)
    f.host.textCaret = objectFocus(f)
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == [.backspace] + markWithWhatFollows + overTheMark)
}

/// The same, but the menus do not show an object: text can be selected. Cmd+C decides.
@MainActor
@Test func aTextFocusBringsTheCopyCheckBack() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.copies("p", old: try pdf("a").data)
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == [.copy, .backspace] + markWithWhatFollows + overTheMark)
}

/// Pages is busy while a Cmd+C of ours waits for its answer: Edit > Copy gives no answer.
@MainActor
private final class PendingAwareSelection: SelectionReading {
    let base: FakeSelection
    let pending: () -> Bool
    init(_ base: FakeSelection, pending: @escaping () -> Bool) { self.base = base; self.pending = pending }
    func hasSelection(pid: pid_t) -> Bool? { pending() ? nil : base.hasSelection(pid: pid) }
}

/// #175: edit again, Pages in its stall. The U+200B check's Cmd+C is answered after its
/// timeout; Pages handles keys in order, so its late copy (a U+200B) landed on the pasteboard
/// just before our Cmd+V, and the paste put in a U+200B: the equation was gone. The commit
/// now waits for that answer before it writes the picture, so the paste is the picture.
@MainActor
@Test func aLateCopyAnswerCannotReplaceThePictureOnThePasteboard() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.host.objectCopyTimeout = 0.1
    var pending = false
    var deferredPaste = false
    var pasted: Data??
    let old = try pdf("a").data
    let pb = f.pasteboard
    f.keys.onSend = { key in
        switch key {
        case .copy where pasted != nil:
            pagesCopy(rich: "\u{FFFC}\u{200B}", plain: "", pdf: pasted ?? nil, to: pb)
        case .copy:
            let text = f.keys.sent == [.copy] ? "\u{FFFC}" : "\u{FFFC}\u{200B}"
            pending = true
            FreeTime.clock.after(.milliseconds(400)) {
                pagesCopy(rich: text, plain: "", pdf: old, to: pb)
                pending = false
                if deferredPaste { pasted = .some(pb.data(forType: .pdf)); deferredPaste = false }
            }
        case .paste:
            if pending { deferredPaste = true } else { pasted = .some(pb.data(forType: .pdf)) }
        default: break
        }
    }
    f.host.selection = PendingAwareSelection(f.selection) { pending }
    let p = try pdf("x")
    try await f.host.commit(p)
    try await waitUntil { pasted != nil } // the late answer, then the deferred paste (#298)
    #expect(pasted == .some(p.data))
    #expect(f.keys.sent == lookFirst + overTheOldOne)
}

}

/// Pages is busy for some looks, then its late answer comes.
@MainActor
final class LateAnswer {
    var looks = Int.max
    var answer: () -> Void = {}
    private(set) var came = false
    func pagesAnswers() -> Bool {
        looks -= 1
        guard looks <= 0 else { return false }
        if !came { came = true; answer() }
        return true
    }
}

extension PagesCommitFlowTests {

/// The late answer to the last commit's Cmd+C shows our picture, but the user has put the caret
/// elsewhere since. It is not the answer to this commit's Cmd+C: nothing is deleted on it.
@MainActor
@Test func aLateCopyAnswerIsNotTheAnswerToTheNextCommit() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    let picture = try #require(f.lastPasted)
    f.host.lateCopyTimeout = 0.1
    f.host.selection = PendingAwareSelection(f.selection) { f.keys.sent.last == .copy }
    f.onCopy = {}
    let late = LateAnswer()
    f.host.pagesAnswers = { _ in await late.pagesAnswers() }
    await #expect(throws: PagesBridgeError.noCopyAnswer) { try await f.host.commit(pdf("y")) }

    // It comes while the next commit waits for Pages: counted in looks, not in time.
    f.host.lateCopyTimeout = 30
    f.host.keysTimeout = 30
    late.answer = { pagesCopy(rich: "\u{FFFC}\u{200B}", plain: "", pdf: picture, to: f.pasteboard) }
    late.looks = 3
    f.host.selection = f.selection
    f.selection.selected = false
    f.copies("no", old: picture)
    f.keys.sent = []
    try await f.host.commit(pdf("y"))
    #expect(late.came)
    #expect(f.keys.sent == reselect + [.right] + commitKeys)
}

/// #169: Edit > Copy gives no answer at all (Pages in a long stall): a new equation at once,
/// with no Cmd+C (on a caret it is never answered; waiting for it made opens 2.7 s).
@MainActor
@Test func newEquationOpenDoesNotWaitForAStalledPages() async throws {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let reader = BusySelection(busy: 1_000_000, then: false)
    let host = try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb, selection: reader,
                                                 isTrusted: true, selectionTimeout: 0.1)
    // A new equation (no original), marked: the selection is not known (#178).
    #expect(host?.original == nil)
    #expect(host?.target == .caret)
    #expect(host?.selectionUnknown == true)
    #expect(keys.sent.isEmpty)
    // The reads stop at the deadline: at least 20 ms between two, so at most 6 in 0.1 s. A
    // count, not the time taken, which a loaded machine stretches (#254).
    #expect(reader.reads <= 6)
}

/// #178: the open could not read the selection (Pages busy) and made a new equation. Maybe a
/// picture of the user's was selected: the close must not paste over it. Read again at the
/// close: a selection stays, Right puts the caret after it, the equation goes in there.
@MainActor
@Test func aSelectionTheOpenCouldNotReadIsNotReplaced() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnknown = true
    f.selection.selected = true // the user's picture is selected
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == [.right] + commitKeys)
    #expect(!f.keys.sent.contains(.backspace))
    #expect(!f.host.selectionUnknown)
}

/// #178: Pages still gives no answer at the close: nothing is pasted (the equation stays in
/// the editor), and an empty close deletes nothing.
@MainActor
@Test func aSelectionThatCannotBeReadAtTheCloseGetsNoPaste() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnknown = true
    f.host.lateCopyTimeout = 0.2
    f.host.selection = BusySelection(busy: 1_000_000, then: false)
    await #expect(throws: PagesBridgeError.noCopyAnswer) { try await f.host.commit(pdf("x")) }
    #expect(f.keys.sent.isEmpty)
    try await f.host.removeEquation()
    #expect(f.keys.sent.isEmpty)
}

/// #181: the hold starts when the editor says a commit is coming (before Pages gets the
/// front), and a removal with nothing to remove still releases it.
@MainActor
@Test func theHoldStartsAtWillCommitAndIsAlwaysReleased() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.willCommit(closing: true)
    #expect(f.hold.events == ["hold@0"])
    try await f.host.removeEquation() // a new equation never went in: nothing to remove
    #expect(f.hold.events.last?.hasPrefix("release") == true)
    f.hold.events = []
    f.host.isTrusted = { false }
    f.host.willCommit(closing: true)
    await #expect(throws: PagesBridgeError.noAccessibilityPermission) { try await f.host.commit(pdf("x")) }
    #expect(f.hold.events.last?.hasPrefix("release") == true)
}

/// #179: edit again of the last equation of the document, selected alone as text. The look at
/// the next character comes before the picture is deleted; no Left after a Backspace (it
/// moved the caret before the letter in front of the picture, and the paste went there).
@MainActor
@Test func editAgainAtTheEndLooksBeforeDeleting() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("\u{FFFC}", "\u{FFFC}\u{200B}", old: try pdf("a").data)
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == lookFirst + overTheOldOne)
}

/// #179: nothing after the picture (no U+200B, end of the text): the second Right does nothing, and
/// the look shows the character before the picture. No Left (it would move the caret), one Backspace
/// deletes the picture.
@MainActor
@Test func editAgainWithNothingAfterThePictureSendsNoLeft() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("\u{FFFC}", "n\u{FFFC}", "\u{FFFC}", old: try pdf("a").data)
    try await f.host.removeEquation()
    #expect(f.keys.sent == lookFirst + theOldOneAlone + [.right, .backspace])
}

/// #181 on screen: a key typed in the same instant as Cmd+W reached our own app before the
/// hold's tap existed, and was lost. While held, a key our app gets with no window of ours
/// key is kept too, and typed after the commit like the others.
@MainActor
@Test func aKeyOurAppGetsDuringTheHoldIsKept() throws {
    let hold = KeyboardHold()
    var replayed: [HeldKey] = []
    hold.replay = { replayed = $0 }
    hold.beginHolding() // as hold() does, without the tap
    let t = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, characters: "t",
                                          charactersIgnoringModifiers: "t", isARepeat: false, keyCode: 17))
    #expect(hold.keepLocal(t, ourWindowIsKey: false) == nil)
    // The editor is open and key (File > Update): its keys stay in the editor.
    #expect(hold.keepLocal(t, ourWindowIsKey: true) === t)
    hold.release()
    #expect(replayed.map(\.text) == ["t"])
    // Not held: nothing is taken.
    #expect(hold.keepLocal(t, ourWindowIsKey: false) === t)
}

}

/// Pages' sheets and dialogs, faked.
@MainActor
final class FakeDialogs: DialogReading {
    var shows = false
    var kind = PagesDialog.other
    func showsDialog(pid: pid_t) -> Bool? { shows }
    func openDialog(pid: pid_t) -> PagesDialog { kind }
}

/// Pages' text focus: a caret in the text unless a test says otherwise (#449).
final class FakeCaret: TextCaretReading {
    var focus: Bool? = true
    init(_ focus: Bool? = true) { self.focus = focus }
    func hasTextFocus(pid: pid_t) -> Bool? { focus }
}

extension PagesCommitFlowTests {

/// #449: Pages has no text insertion point (Esc: "Nothing selected"). The paste made a
/// floating object in the middle of the page, then the baseline step timed out (MTR-403).
/// Now nothing is sent, the error says to click in the text, and the next close tries again.
@MainActor
@Test func noKeysWithoutATextInsertionPoint() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.textCaret = FakeCaret(false)
    await #expect(throws: PagesBridgeError.noTextCaret) { try await f.host.commit(pdf("x")) }
    #expect(f.keys.sent.isEmpty, "a key, or the paste, went to Pages")
    #expect(f.lastPasted == nil)
    #expect(f.host.target == .caret)
    let alert = CommitAlert.make(for: PagesBridgeError.noTextCaret, editorOpen: true, next: f.host.nextClose)
    #expect(alert.message == "The equation could not be put into the document.")
    #expect(alert.info.contains("In Pages, click in the text where it goes"))
    // With the caret back in the text, the next close puts it in.
    f.host.textCaret = FakeCaret(true)
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent.contains(.paste))
}

/// When Pages does not answer the focus read, the commit goes on as before (no false alert).
@MainActor
@Test func anUnansweredFocusReadDoesNotStopTheCommit() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.textCaret = FakeCaret(nil)
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent.contains(.paste))
}

/// #180: Pages shows a sheet (its close sheet after a Cmd+W that reached it). Keys would go
/// into the sheet: nothing is sent, and the error says nothing was pasted.
@MainActor
@Test func noKeysWhilePagesShowsADialog() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let dialogs = FakeDialogs()
    dialogs.shows = true
    dialogs.kind = .savePanel
    f.host.dialogs = dialogs
    await #expect(throws: PagesBridgeError.pagesShowsDialog) { try await f.host.commit(pdf("x")) }
    #expect(f.keys.sent.isEmpty)
    #expect(f.host.seenDialog == .savePanel)
    // Only for the message of that commit.
    dialogs.shows = false
    try await f.host.commit(pdf("x"))
    #expect(f.host.seenDialog == nil)
}

/// #182: Pages crashed and came back while the editor was open. The close used the old,
/// dead Pages ("Pages is not running"). It now uses the Pages that runs, at its caret, after
/// any selection (the restored document does not have our old picture).
@MainActor
@Test func aCommitAfterAPagesRelaunchGoesToTheNewPages() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    #expect(f.host.target == .lastInsert)
    f.keys.sent = []
    var relaunched = false
    f.host.isRunning = { _ in relaunched }
    f.host.findPages = { relaunched = true; return .current }
    try await f.host.removeEquation() // our picture is not in the new Pages: nothing deleted
    #expect(f.keys.sent.isEmpty)
    #expect(f.host.target == .caret)
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == commitKeys)
}

/// #180: a sheet comes up in Pages during the paste. The keys after it would go into the sheet
/// (they cleared its Save As field on screen): stop, and do not say the equation is in.
@MainActor
@Test func aDialogDuringThePasteStopsTheCommit() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let dialogs = FakeDialogs()
    f.host.dialogs = dialogs
    let seen = f.keys.onSend
    f.keys.onSend = { key in
        seen?(key)
        if key == .paste, f.last.equations > 0 { dialogs.shows = true; dialogs.kind = .message }
    }
    await #expect(throws: PagesBridgeError.pagesShowedDialogDuringInsert) { try await f.host.commit(pdf("x")) }
    #expect(f.keys.sent == Array(commitKeys.prefix(5)))
    #expect(f.host.target == .lastInsert) // the next close looks for it
    #expect(f.host.seenDialog == .message)
}

/// #181 on screen, the first commit after launch: the key typed with Cmd+W came while the
/// closing editor was still the key window, so it went to the editor and was lost. For a close,
/// every key our app gets during the hold is kept, key window or not.
@MainActor
@Test func aKeyForTheClosingEditorIsKept() throws {
    let hold = KeyboardHold()
    var replayed: [HeldKey] = []
    hold.replay = { replayed = $0 }
    hold.beginHolding(keepAppKeys: true)
    let t = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, characters: "t",
                                          charactersIgnoringModifiers: "t", isARepeat: false, keyCode: 17))
    #expect(hold.keepLocal(t, ourWindowIsKey: true) == nil)
    hold.release()
    #expect(replayed.map(\.text) == ["t"])
}

/// #181 on screen: a key typed with Cmd+W reached our app ~0.75 s late, after the commit had
/// released the hold, and was lost. After a close's hold, keys our app still gets (no window of
/// ours key) are typed into Pages at once; shortcuts stay with our app.
@MainActor
@Test func aLateKeyAfterACloseGoesToPages() throws {
    let hold = KeyboardHold()
    var typed: [HeldKey] = []
    hold.replay = { typed += $0 }
    hold.hold(keepAppKeys: true)
    hold.release()
    let t = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, characters: "t",
                                          charactersIgnoringModifiers: "t", isARepeat: false, keyCode: 17))
    #expect(hold.keepLocal(t, ourWindowIsKey: false) == nil)
    #expect(typed.map(\.text) == ["t"])
    let cmdT = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                             windowNumber: 0, context: nil, characters: "t",
                                             charactersIgnoringModifiers: "t", isARepeat: false, keyCode: 17))
    #expect(hold.keepLocal(cmdT, ourWindowIsKey: false) === cmdT)
    // An Update's hold does not forward: the open editor keeps its keys.
    let h2 = KeyboardHold()
    h2.replay = { _ in Issue.record("forwarded") }
    h2.hold(keepAppKeys: false)
    h2.release()
    #expect(h2.keepLocal(t, ourWindowIsKey: false) === t)
}

/// A failed close: the held keys go nowhere, with a beep, and a late one stays with our app. The
/// editor is back then, and nothing goes into Pages behind it.
@MainActor
@Test func aFailedCloseDropsTheHeldKeys() throws {
    let hold = KeyboardHold()
    var beeps = 0
    hold.beep = { beeps += 1 }
    hold.keyboardApp = { getpid() }
    hold.replay = { _ in Issue.record("typed") }
    let t = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, characters: "t",
                                          charactersIgnoringModifiers: "t", isARepeat: false, keyCode: 17))
    hold.hold(keepAppKeys: true)
    #expect(hold.keepLocal(t, ourWindowIsKey: false) == nil)
    hold.releaseWithoutTyping()
    #expect(beeps == 1)
    #expect(hold.lastCounts?.kept == 0)
    #expect(hold.keepLocal(t, ourWindowIsKey: false) === t)
}

/// #186: the held keys (and late keys) were typed with a global post, whatever app was in
/// front. Switched to another app during a commit, the user's keys went there. They go out
/// only while Pages (or our editor) is in front; else they are kept out, with a beep.
@MainActor
@Test func heldKeysGoOutOnlyWhilePagesIsInFront() throws {
    let pagesPid: pid_t = 4242
    let hold = KeyboardHold()
    var front: pid_t = 999 // another app
    var typed: [HeldKey] = []
    var beeps = 0
    hold.keyboardApp = { front }
    hold.allowedFront = { $0 == pagesPid }
    hold.replay = { typed += $0 }
    hold.beep = { beeps += 1 }
    let t = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, characters: "t",
                                          charactersIgnoringModifiers: "t", isARepeat: false, keyCode: 17))
    hold.hold(keepAppKeys: true)
    _ = hold.keepLocal(t, ourWindowIsKey: false)
    hold.release()
    #expect(typed.isEmpty)
    #expect(beeps == 1)
    // A late key with another app in front: not typed either (kept from our app, beep).
    #expect(hold.keepLocal(t, ourWindowIsKey: false) == nil)
    #expect(typed.isEmpty)
    #expect(beeps == 2)
    // Pages in front: typed.
    front = pagesPid
    hold.hold(keepAppKeys: true)
    _ = hold.keepLocal(t, ourWindowIsKey: false)
    hold.release()
    #expect(typed.map(\.text) == ["t"])
}

/// The user switched apps a moment ago: the last switch the app heard of still says Pages. The live
/// answer counts, for each key: the keys after the switch go to no app.
@MainActor
@Test func heldKeysFollowTheLiveAnswerNotTheLastSwitch() throws {
    let input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        let hold = KeyboardHold()
        var beeps = 0
        hold.beep = { beeps += 1 }
        hold.frontmost = { 42 }
        hold.allowedFront = { $0 == 42 }
        hold.keyboardApp = { input.posted.count < 2 ? 42 : 999 } // a switch after the first key (down, up)
        hold.hold()
        for (code, text) in [(kVK_ANSI_A, "a"), (kVK_ANSI_B, "b"), (kVK_ANSI_X, "x")] {
            hold.take(try keyDown(code, text))
        }
        hold.release()
        #expect(input.posted.map { HeldKey($0.event).text } == ["a", "a"])
        #expect(beeps == 1)
    }
}

/// PagesHost lets the held keys go to its Pages and to our own app only.
@MainActor
@Test func pagesHostAllowsOnlyItsPagesAndUs() {
    let host = PagesHost(app: .current)
    let hold = host.keyboardHold as? KeyboardHold
    #expect(hold?.allowedFront?(NSRunningApplication.current.processIdentifier) == true)
    #expect(hold?.allowedFront?(1) == false)
}

/// #188: edit again in a Pages stall. Pages had not handled Right and Backspace (the old
/// picture still selected) when the wait gave up, and the commit went on: the paste and the
/// shift went on the old selection, and it said nothing. Now it stops before the paste and
/// says so; the equation stays in the editor.
@MainActor
@Test func editAgainStopsWhenPagesDoesNotHandleTheLook() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("\u{FFFC}", old: try pdf("a").data)
    f.host.selection = FixedSelection(selected: true) // the old picture stays selected
    await #expect(throws: PagesBridgeError.keysNotHandled) { try await f.host.commit(pdf("x")) }
    #expect(f.keys.sent == [.copy, .right]) // nothing more before the Right is handled
    #expect(f.host.target == .lastInsert) // the next close looks for the picture
}

/// #188: Edit > Copy gives no answer for a while (Pages busy): the commit waits for Pages
/// instead of going on blind, then goes on when it answers.
@MainActor
@Test func theCommitWaitsWhilePagesGivesNoAnswer() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.keysTimeout = 10
    var reads = 0
    f.host.selection = PendingAwareSelection(f.selection) { reads += 1; return reads <= 20 }
    try await f.host.commit(pdf("x"))
    #expect(reads > 20)
    #expect(f.keys.sent.contains(.paste))
}

/// #187 (seen on screen): when the U+200B is the last character of the document, Shift+Right
/// over it also takes the character before it. The look goes back from the end with Shift+Left: the
/// picture and its U+200B, as after an Update.
@MainActor
@Test func atTheEndTheLookTakesThePictureTooAndOnlyTheZeroWidthSpaceGoes() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("\u{FFFC}", "\u{FFFC}\u{200B}", old: try pdf("a").data)
    try await f.host.commit(pdf("b"))
    #expect(f.keys.sent == lookFirst + overTheOldOne)
}

/// #187, clicked picture at the end: after its Backspace the look copied the letter before +
/// the U+200B; Left put the paste before the letter. Same rule: Right, Backspace.
@MainActor
@Test func atTheEndAfterAClickedPictureOnlyTheZeroWidthSpaceGoes() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("p", "Q\u{200B}", old: try pdf("a").data)
    try await f.host.removeEquation()
    #expect(f.keys.sent == [.copy, .backspace, .shiftRight, .copy, .right, .backspace])
}

/// Anything else with the picture in the copy (not ours to guess): nothing is deleted, the
/// editor comes back (selectionChanged).
@MainActor
@Test func aLookWithMoreThanThatChangesNothing() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("\u{FFFC}", "\u{FFFC}ab", old: try pdf("a").data)
    await #expect(throws: PagesBridgeError.selectionChanged) { try await f.host.commit(pdf("b")) }
    #expect(!f.keys.sent.contains(.backspace))
}

/// #188 follow-up (seen on screen): a new equation while the user has text selected in Pages.
/// No key of ours changes that selection, so there is no caret to wait for: the paste goes
/// on at once (it replaces the selected text), not after an 8 s wait and an error.
@MainActor
@Test func aNewEquationOverTheUsersSelectionDoesNotWaitForACaret() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.selection.selected = true // the user's text is selected, and no key before the paste changes that
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent == overTheOldOne) // no mark: a selection is not an empty paragraph
    #expect((f.selection.readsBeforePaste ?? 9) <= 1, "one look before the paste, and no wait for a caret")
}

/// #190: the commit refused because of a Pages dialog, but the dialog was behind the editor.
/// The alert says where it is and offers to show it (Pages to the front).
@Test func theAlertForAPagesDialogOffersToShowIt() {
    let a = CommitAlert.make(for: PagesBridgeError.pagesShowsDialog, editorOpen: true)
    #expect(a.buttons.first == CommitAlert.showPagesDialogTitle)
    #expect(a.firstButtonShowsPages)
    #expect(a.info.contains("behind this editor"))
    #expect(a.info.contains("Cmd+E")) // how to get the editor back (#192)
    let other = CommitAlert.make(for: PagesBridgeError.pagesNotFrontmost, editorOpen: true)
    #expect(other.buttons == ["OK"])
    #expect(!other.firstButtonShowsPages)
}

/// #191: the user switched to another app right after Cmd+W. The commit's Cmd+V and arrows
/// went to that app, and the alert said the equation was in. Every key now goes only while
/// Pages is in front; otherwise the commit stops: nothing pasted, the equation in the editor.
@MainActor
@Test func noCommitKeyGoesToAnotherApp() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.pagesIsFront = { false }
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("x")) }
    #expect(f.keys.sent.isEmpty)
    #expect(CommitAlert.make(for: PagesBridgeError.pagesLostFront(pasted: false), editorOpen: true).message
            == "The equation could not be put into the document.")
}

/// #191: Pages lost the front right after the paste. The rest of the keys are not sent, and
/// the alert says the equation may not be in (not that it is). The next close checks for the
/// picture before it replaces anything.
@MainActor
@Test func aSwitchAfterThePasteStopsAndSaysTheResultIsNotKnown() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let keys = f.keys
    f.host.pagesIsFront = { keys.sent.filter { $0 == .paste }.count < 2 }
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: true)) { try await f.host.commit(pdf("x")) }
    #expect(f.keys.sent == Array(commitKeys.prefix(5)))
    #expect(f.host.target == .lastInsert)
    let alert = CommitAlert.make(for: PagesBridgeError.pagesLostFront(pasted: true), editorOpen: true)
    #expect(alert.message == "The equation may not be in the document.")
    #expect(CommitAlert.make(for: PagesBridgeError.insertNotConfirmed, editorOpen: true).message
            == "The equation may not be in the document.")
}

/// #191: keys typed in another app while the commit holds the keyboard are that app's: they
/// pass at once and are never typed into Pages later. Keys for Pages are still held.
@MainActor
@Test func theHoldKeepsOnlyKeysTypedForPages() throws {
    let hold = KeyboardHold()
    hold.allowedFront = { $0 == 42 }
    let key = try keyDown(kVK_ANSI_X, "x")
    hold.noteFront(7) // TextEdit in front
    #expect(hold.decide(.keyDown, key) == .pass)
    hold.noteFront(42) // Pages in front
    #expect(hold.decide(.keyDown, key) == .keep)
}

/// #195: a failed commit's alert activated our app and took the front from TextEdit, which
/// the user had switched to: keys typed there were lost. The alert waits until Pages or our
/// app is in front again.
@Test func theCommitAlertWaitsWhileAnotherAppIsInFront() {
    let me: pid_t = 10, pages: pid_t = 20, textEdit: pid_t = 30
    #expect(!CommitAlert.showNow(front: textEdit, pages: pages, me: me))
    #expect(!CommitAlert.showNow(front: nil, pages: pages, me: me))
    #expect(CommitAlert.showNow(front: pages, pages: pages, me: me))
    #expect(CommitAlert.showNow(front: me, pages: pages, me: me))
}

/// #196: the native Pages equation fallback sent Cmd+Option+E, Cmd+A and Cmd+V to whatever
/// app was in front. With Pages not in front it now sends nothing and says so.
@MainActor
@Test func theNativeEquationFallbackSendsNoKeyToAnotherApp() async throws {
    let keys = FakeKeys()
    var dialog = PagesEquationDialog()
    dialog.keys = keys
    dialog.isFront = { _ in false }
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) {
        try await dialog.insert(latex: "x^2", pid: 1)
    }
    #expect(keys.sent.isEmpty)
}

/// #198: the hold dropped the user's modifier changes (flagsChanged) while it held the keys.
/// A Shift up dropped that way left the system thinking Shift was down: "xy" typed in another
/// app came out "Xy". Modifier changes always pass; only key presses are held.
@Test func theHoldNeverDropsTheUsersModifierChanges() {
    #expect(holdDecision(type: .flagsChanged, ours: false) == .pass)
    #expect(holdDecision(type: .flagsChanged, ours: false, hotKey: true) == .pass)
    #expect(holdDecision(type: .keyDown, ours: false) == .keep)
}

/// #197: a key aimed at another app (its own target pid, set by the system) passes at once,
/// even while the hold still thinks Pages is in front.
@MainActor
@Test func theHoldPassesAKeyAimedAtAnotherApp() throws {
    let hold = KeyboardHold()
    hold.noteFront(nil)
    hold.setAllowedTargets([42])
    let key = try keyDown(kVK_ANSI_X, "x")
    key.setIntegerValueField(.eventTargetUnixProcessID, value: 7) // TextEdit
    #expect(hold.decide(.keyDown, key) == .pass)
    key.setIntegerValueField(.eventTargetUnixProcessID, value: 42) // Pages
    #expect(hold.decide(.keyDown, key) == .keep)
}

/// #205: File > Insert as Pages Equation with a selection the open could not read (#178): the
/// selection is read again and kept (Right past it), as in `commit`. The dialog's Insert
/// replaced it.
@MainActor
@Test func nativeInsertKeepsASelectionTheOpenCouldNotRead() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnknown = true
    f.selection.selected = true // the user's text or picture is selected
    final class Probe: NativeEquationDialog {
        let sel: FakeSelection
        var selectedAtInsert: Bool?
        init(_ s: FakeSelection) { sel = s }
        func insert(latex: String, pid: pid_t) async throws { selectedAtInsert = sel.selected }
        func cancel(pid: pid_t) {}
    }
    let dialog = Probe(f.selection)
    try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: dialog)
    #expect(dialog.selectedAtInsert == false)
    #expect(f.keys.sent == [.right])
    #expect(!f.host.selectionUnknown)
}

/// #205: Pages still gives no answer: nothing is sent and the dialog is not opened.
@MainActor
@Test func nativeInsertWithAnUnreadableSelectionOpensNoDialog() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnknown = true
    f.host.lateCopyTimeout = 0.2
    f.host.selection = BusySelection(busy: 1_000_000, then: false)
    let dialog = RecordingDialog()
    await #expect(throws: PagesBridgeError.noCopyAnswer) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: dialog)
    }
    #expect(dialog.latex.isEmpty)
    #expect(f.keys.sent.isEmpty)
}

/// #212: File > Insert as Pages Equation while Pages shows a sheet (its close sheet after a
/// Cmd+W): refuse as `commit` does (#180). The select keys of edit again went into the sheet.
@MainActor
@Test func nativeInsertRefusesWhilePagesShowsADialog() async throws {
    let f = Fake(target: .object) // edit again
    defer { f.pasteboard.releaseGlobally() }
    let d = FakeDialogs()
    d.shows = true
    f.host.dialogs = d
    let dialog = RecordingDialog()
    await #expect(throws: PagesBridgeError.pagesShowsDialog) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: dialog)
    }
    #expect(f.keys.sent.isEmpty)
    #expect(dialog.latex.isEmpty)
    #expect(f.host.target == .object)
}

/// #212: Pages quit and came back while the editor was open. The native insert said "Pages is
/// not running"; it now uses the Pages that runs, at its caret, as `commit` does (#182).
@MainActor
@Test func nativeInsertAfterAPagesRelaunchGoesToTheNewPages() async throws {
    let f = Fake(target: .object) // edit again: the old picture is not in the new Pages
    defer { f.pasteboard.releaseGlobally() }
    var relaunched = false
    f.host.isRunning = { _ in relaunched }
    f.host.findPages = { relaunched = true; return .current }
    let dialog = RecordingDialog()
    try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: dialog)
    #expect(dialog.latex.count == 1)
    #expect(f.host.target == .caret)
    // No select or delete of a picture that is not there: only Right past the selection there.
    #expect(f.keys.sent == [.right])
}

/// #202: records whether Pages had a selection when the paste was sent (a paste then
/// replaces that selection).
@MainActor
private func recordSelectionAtPaste(_ f: Fake) -> () -> [Bool] {
    var seen: [Bool] = []
    let observe = f.keys.observer
    f.keys.observer = { [selection = f.selection] key in
        if key == .paste { seen.append(selection.selected) }
        observe?(key)
    }
    return { seen }
}

/// #202: Pages lost the front during the look-ahead after the clicked picture's Backspace:
/// the user's next character was selected (Shift+Right) and `target` said "a caret". The
/// retry pasted over that character. Now the retry looks at it, then takes the caret back (Left).
@MainActor
@Test func aLostFrontDuringTheLookAheadKeepsTheUsersNextCharacter() async throws {
    let f = Fake(target: .object)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("p", "n", old: try pdf("a").data)
    let keys = f.keys
    f.host.pagesIsFront = { keys.sent.last != .shiftRight } // lost at the look-ahead's Cmd+C
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: .pagesLostFront(pasted: false))) {
        try await f.host.removeEquation()
    }
    #expect(f.keys.sent == [.copy, .backspace, .shiftRight])
    let atPaste = recordSelectionAtPaste(f)
    f.host.pagesIsFront = { true }
    let before = f.keys.sent.count
    try await f.host.commit(pdf("x"))
    #expect(f.keys.sent[before...].prefix(2) == [.copy, .left])
    #expect(atPaste() == [false, true]) // the mark at a caret, the equation over the mark
}

/// #202: edit again on a picture selected as text, and Pages lost the front before the first
/// Backspace, after each key of the look: `target` still said "the selection", and the retry's Right
/// and Backspace deleted the user's next character. The retry looks for the picture again. The
/// letter before the caret is not it: nothing is deleted, and the equation goes in at the caret.
@MainActor
@Test(arguments: 1...5)
func aLostFrontDuringTheLookDeletesNothingOnTheRetry(keys: Int) async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("\u{FFFC}", "\u{FFFC}n", "bn", old: try pdf("a").data)
    let sent = f.keys
    f.host.pagesIsFront = { sent.sent.count <= keys }
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("x")) }
    #expect(f.keys.sent == Array(lookFirst.prefix(keys + 1)))
    f.keys.sent = []
    f.host.pagesIsFront = { true }
    f.copies("bn", old: try pdf("a").data)
    let atPaste = recordSelectionAtPaste(f)
    try await f.host.commit(pdf("x"))
    #expect(!f.keys.sent.contains(.backspace))
    #expect(atPaste() == [false, true]) // the mark at a caret, the equation over the mark
}

/// #202: Pages lost the front at the clicked picture's Backspace (not sent): the picture was
/// still selected and `target` said "a caret"; the retry pasted over the picture object.
/// Now `target` stays `.object` and the retry deletes the picture first.
@MainActor
@Test func aLostFrontAtTheClickedPicturesBackspaceKeepsTheObjectTarget() async throws {
    for checked in [false, true] {
        let f = Fake(target: .object)
        defer { f.pasteboard.releaseGlobally() }
        f.host.selectionUnchanged = !checked
        f.copies("p", old: try pdf("a").data)
        if !checked { f.host.textCaret = objectFocus(f) }
        let keys = f.keys
        // Lost at the Backspace: after the Cmd+C check, or at once without it.
        f.host.pagesIsFront = { checked && keys.sent.last != .copy }
        await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("x")) }
        #expect(f.keys.sent == (checked ? [.copy] : []))
        #expect(f.host.target == .object)
        let atPaste = recordSelectionAtPaste(f)
        f.host.pagesIsFront = { true }
        // The retry: the picture's Cmd+C check, then the look-ahead's.
        f.copies("p", "n", old: try pdf("a").data)
        let before = f.keys.sent.count
        try await f.host.commit(pdf("x"))
        #expect(f.keys.sent[before...].first(where: { $0 != .copy }) == .backspace)
        #expect(atPaste() == [false, true]) // the mark at a caret, the equation over the mark
    }
}

/// #218: a shift the paste took from the text before (the picture's "before" is not 0).
@MainActor
private final class InheritedShifter: BaselineShifting {
    var calls: [Double] = []
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        calls.append(points)
        return ("3 pt", "\(points) pt")
    }
}

/// #218: another app came to the front right after the picture's Baseline Shift: the picture
/// was in, on the baseline, selected. The alert said it may not be in, and the next close
/// took two Shift+Left from there ("r" and the picture), found more than the picture and put
/// in a second copy. Now the alert says it is in, and the next close finds the picture from where the
/// commit stopped, and replaces it.
@MainActor
@Test func aSwitchRightAfterTheShiftSaysTheEquationIsInAndTheRetryReplacesIt() async throws {
    // Lost at the first Right (the picture selected), at the second (the caret between it and
    // its U+200B).
    // The document is "r", the picture, its U+200B.
    for rights in [0, 1] {
        let f = Fake()
        defer { f.pasteboard.releaseGlobally() }
        let shifter = RecordingShifter(f.selection)
        f.host.shifter = shifter
        let keys = f.keys
        f.host.pagesIsFront = { shifter.calls.isEmpty || keys.sent.filter { $0 == .right }.count < rights }
        var failure: Error?
        do { try await f.host.commit(pdf("x")) } catch { failure = error }
        #expect(f.keys.sent == commitKeys.dropLast(2) + Array(repeating: .right, count: rights))
        let alert = try #require(failure.map { CommitAlert.make(for: $0, editorOpen: true) })
        #expect(alert.message == "The equation is in the document, but not finished.")
        f.keys.sent.removeAll()
        f.host.pagesIsFront = { true }
        let picture = try #require(f.lastPasted), both = "\u{FFFC}\u{200B}"
        if rights == 0 { f.copies("\u{FFFC}", both, old: picture) } else { f.copies("r\u{FFFC}", "\u{FFFC}", both, old: picture) }
        try await f.host.commit(pdf("y"))
        #expect(f.keys.sent == (rights == 0 ? [] : reselect + [.right, .shiftLeft]) + lookFirst + overTheOldOne)
    }
}

/// #218: the paste took a shift, and another app came to the front after the U+200B's reset,
/// with the U+200B selected: Right, then Shift+Left twice selects both on the next close.
@MainActor
@Test func aSwitchAfterTheZeroWidthSpacesResetLetsTheRetryReplaceThePicture() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let shifter = InheritedShifter()
    f.host.shifter = shifter
    f.host.pagesIsFront = { shifter.calls.count < 2 } // the picture, the U+200B
    var failure: Error?
    do { try await f.host.commit(pdf("x")) } catch { failure = error }
    #expect(f.keys.sent == commitKeys.dropLast() + [.shiftRight])
    let alert = try #require(failure.map { CommitAlert.make(for: $0, editorOpen: true) })
    #expect(alert.message == "The equation is in the document, but not finished.")
    f.keys.sent.removeAll()
    f.host.pagesIsFront = { true }
    f.copies("\u{200B}", "\u{FFFC}\u{200B}", old: try #require(f.lastPasted))
    f.host.shifter = RecordingShifter(f.selection)
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == [.copy, .right] + reselect + overTheOldOne)
}

/// Pages' Format > Font > Baseline menu as the shifter uses it (#231): the shift before is not
/// known ("?"). Records each menu press and the keys sent before it.
@MainActor
private final class MenuShifter: BaselineShifting {
    let keys: FakeKeys
    var presses: [(item: String, keys: [KeySender.Key])] = []
    init(_ keys: FakeKeys) { self.keys = keys }
    private func press(_ items: [String]) { for i in items { presses.append((i, keys.sent)) } }
    private func moves(_ points: Double) -> [String] {
        Array(repeating: points < 0 ? "Lower" : "Raise", count: Int(abs(points.rounded())))
    }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        press(["Use Default"] + moves(points))
        return ("?", "\(points) pt (menu)")
    }
    func applyFromDefault(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        press(moves(points))
        return ("0 pt", "\(points) pt (menu)")
    }
    func reset(pid: pid_t) throws -> String {
        press(["Use Default"])
        return "Use Default"
    }
}

/// #231: with the menu the shift before is not known ("?"), so the U+200B never got the #149
/// reset: after an equation put in after shifted text, the text typed next took that shift.
/// Now one Use Default goes on the picture and its U+200B together (selected with two
/// Shift+Left after the paste), and the picture then gets only Lower: still one Use Default,
/// so Cmd+Z still takes three steps (#226).
@MainActor
@Test func theZeroWidthSpaceGetsTheDefaultShiftWithTheMenu() async throws {
    let f = Fake(target: .selection)
    defer { f.pasteboard.releaseGlobally() }
    f.copies("\u{FFFC}\u{200B}", old: try pdf("a").data)
    let menu = MenuShifter(f.keys)
    f.host.shifter = menu
    let p = try pdf("x")
    try await f.host.commit(p)
    let useDefault = menu.presses.filter { $0.item == "Use Default" }
    #expect(useDefault.count == 1)
    // On the picture and its U+200B: two Shift+Left from the caret after the paste.
    #expect(useDefault.first?.keys == [.copy, .paste, .shiftLeft, .shiftLeft, .copy])
    // Then the picture alone: Lower, once per point.
    let lowers = menu.presses.filter { $0.item == "Lower" }
    #expect(lowers.count == Int(p.descent.rounded()))
    #expect(lowers.first.map { Array($0.keys.suffix(2)) } == [.left, .shiftLeft])
    #expect(f.keys.sent.suffix(2) == [.right, .right])
}

/// #231: another app came to the front with the picture and its U+200B selected for the reset
/// (Right after it not sent). The next close starts from there: Cmd+C shows both, and it replaces
/// them.
@MainActor
@Test func aSwitchDuringTheResetLetsTheRetryReplaceThePicture() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.selection.selected = true // over the user's selection, so with a reset
    let keys = f.keys
    f.host.pagesIsFront = { keys.sent != [.paste, .shiftLeft, .shiftLeft, .copy] }
    var failure: Error?
    do { try await f.host.commit(pdf("x")) } catch { failure = error }
    // The selection after the paste was seen: the picture is in (#242).
    #expect(failure.map { if case PagesBridgeError.insertedButNotFinished = $0 { true } else { false } } == true)
    #expect(f.keys.sent == [.paste, .shiftLeft, .shiftLeft, .copy])
    f.keys.sent.removeAll()
    f.host.pagesIsFront = { true }
    try await f.host.commit(pdf("y"))
    #expect(f.keys.sent == [.copy] + overTheOldOne)
}

/// #242: once the selection after the paste is seen, Pages has handled the paste (it handles
/// keys in order): the picture is in. Another app in front right after the reset (Use
/// Default) said it may not be in, and that closing again puts it in at the caret; the next
/// close replaces it.
@MainActor
@Test func aSwitchAfterTheResetSaysTheEquationIsIn() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.selection.selected = true
    let shifter = RecordingShifter(f.selection)
    f.host.shifter = shifter
    f.host.pagesIsFront = { shifter.calls.isEmpty } // lost right after the reset (Use Default)
    var failure: Error?
    do { try await f.host.commit(pdf("x")) } catch { failure = error }
    #expect(f.keys.sent == [.paste, .shiftLeft, .shiftLeft, .copy])
    #expect(shifter.calls.map(\.points) == [0])
    #expect(f.host.target == .lastInsert)
    let alert = try #require(failure.map { CommitAlert.make(for: $0, editorOpen: true) })
    #expect(alert.message == "The equation is in the document, but not finished.")
}

/// #242: Pages did not handle the Shift+Left after the reset in time. The first selection
/// after the paste was seen, so the picture is in: not "may not be in".
@MainActor
@Test func aSlowSelectAfterTheResetSaysTheEquationIsIn() async throws {
    final class StuckAfterReset: BaselineShifting {
        let selection: FakeSelection
        init(_ selection: FakeSelection) { self.selection = selection }
        func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) { ("0 pt", "0 pt") }
        func reset(pid: pid_t) throws -> String {
            MainActor.assumeIsolated { selection.stuck = .shiftLeft }
            return "Use Default"
        }
    }
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.selection.selected = true
    f.host.shifter = StuckAfterReset(f.selection)
    var failure: Error?
    do { try await f.host.commit(pdf("x")) } catch { failure = error }
    #expect(f.keys.sent == [.paste, .shiftLeft, .shiftLeft, .copy, .right, .left, .shiftLeft])
    #expect(f.host.target == .lastInsert)
    let alert = try #require(failure.map { CommitAlert.make(for: $0, editorOpen: true) })
    #expect(alert.message == "The equation is in the document, but not finished.")
}

}

private let commitSteps = ["front", "select", "caret", "default", "paste", "select_picture", "baseline"]

extension PagesCommitFlowTests {

/// #311: a commit's steps are spans in its trace, children of its root.
@MainActor
@Test func eachCommitStepIsASpanOfItsCommitsTrace() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let sink = SpanLog()
    let lines = Lines()
    try await Flow.$sinkOverride.withValue(sink) {
        try await Diag.$observer.withValue({ _, _, line in lines.append(line) }) {
            let root = Flow.begin(.commit)
            try await Flow.$current.withValue(root) { try await f.host.commit(pdf("x")) }
            root.end()
        }
    }
    let root = try #require(sink.all.first { $0.name == "mtr.commit" })
    let steps = sink.all.filter { commitSteps.contains($0.name) }
    #expect(steps.map(\.name) == commitSteps)
    #expect(steps.allSatisfy { $0.traceID == root.traceID && $0.parentID == root.spanID })
    #expect(root.parentID == nil && root.outcome == .ok)
    // The text line stays (#137), with the step names.
    let times = lines.all.filter { $0.hasPrefix("commit times (ms): ") }
    #expect(times.count == 1)
    #expect(times.first.map { line in commitSteps.allSatisfy { line.contains("\($0) ") } && line.contains("total ") } == true)
    // The log lines carry the trace's first 8 hex characters.
    #expect(lines.all.contains { $0.contains("trace=\(root.traceID.short)") })
}

/// A commit with no flow around it (a direct call) is its own trace, and says how it ended.
@MainActor
@Test func aCommitWithNoFlowIsItsOwnTrace() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    f.selection.stuck = .shiftLeft // the picture is never selected: result not known
    let sink = SpanLog()
    await Flow.$sinkOverride.withValue(sink) {
        _ = try? await f.host.commit(pdf("x"))
    }
    let roots = sink.all.filter { $0.parentID == nil }
    #expect(roots.map(\.name) == ["mtr.commit"])
    #expect(roots.first?.outcome == .resultUnknown)
    #expect(roots.first?.error == .insertNotConfirmed)
    #expect(sink.all.allSatisfy { $0.traceID == roots.first?.traceID })
}

// MARK: #319: what the edit-again read found goes on its span

/// Runs `editSelection` in a read span and returns that span's `mtr.selection.state`.
@MainActor
private func selectionState(selection: any SelectionReading, rich: String? = "\u{FFFC}", plain: String = " ",
                            object: Bool = false) async -> TelemetryValue? {
    let keys = FakeKeys()
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let data = try? pdf("a").data
    keys.onSend = { key in
        guard key == .copy, let rich else { return }
        if object {
            pagesObjectCopy(data ?? Data(), to: pb)
        } else {
            pagesCopy(rich: rich, plain: plain, pdf: data, to: pb)
        }
    }
    let sink = SpanLog()
    await Flow.$sinkOverride.withValue(sink) {
        let read = Flow.begin(.editAgainRead)
        _ = try? await Flow.$current.withValue(read) {
            try await PagesHost.editSelection(in: .current, keys: keys, pasteboard: pb, selection: selection,
                                              isTrusted: true, copyTimeout: 2, selectionTimeout: 0.05)
        }
        read.end()
    }
    return sink.all.first { $0.name == SpanName.editAgainRead.rawValue }?.attributes[.selectionState]
}

@MainActor
@Test func theEditAgainReadRecordsWhatItFound() async {
    #expect(await selectionState(selection: FixedSelection(selected: false)) == .token(SelectionState.none))
    #expect(await selectionState(selection: FixedSelection(selected: true)) == .token(SelectionState.text))
    #expect(await selectionState(selection: FixedSelection(selected: true), object: true) == .token(SelectionState.object))
    #expect(await selectionState(selection: FixedSelection(selected: nil)) == .token(SelectionState.unknownBusy))
    #expect(await selectionState(selection: FixedSelection(selected: true), rich: "see \u{FFFC} here", plain: "see   here")
            == .token(SelectionState.mixed))
}

// MARK: #321: the native insert's trace and the alert's reference

/// A dialog that does not take the LaTeX (lengths only, as the app reports it).
@MainActor
private final class TextNotTakenDialog: NativeEquationDialog {
    func insert(latex: String, pid: pid_t) async throws {
        try await Flow.child(.nativeFillText) {
            throw PagesBridgeError.equationTextNotTaken(expectedLength: latex.count, actualLength: 0)
        }
    }
    func cancel(pid: pid_t) {}
}

@MainActor
@Test func aNativeInsertThatFailsIsTracedWithItsCode() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let sink = SpanLog()
    await Flow.$sinkOverride.withValue(sink) {
        let flow = Flow.begin(.nativeInsert)
        do {
            try await Flow.$current.withValue(flow) {
                try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: TextNotTakenDialog())
            }
            flow.end()
        } catch {
            flow.setFailedAXStep(of: error)
            flow.end(error: error)
        }
    }
    let root = try #require(sink.all.first { $0.name == SpanName.nativeInsert.rawValue })
    #expect(root.error == .equationTextNotTaken)
    #expect(root.attributes[.nativeUnsupportedCount] == .int(0))
    let step = try #require(sink.all.first { $0.name == SpanName.nativeFillText.rawValue })
    #expect(step.parentID == root.spanID && step.error == .equationTextNotTaken)
}

/// An unsupported command: the count goes on the span, never the names.
@MainActor
@Test func unsupportedCommandsAreACount() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let sink = SpanLog()
    await Flow.$sinkOverride.withValue(sink) {
        let flow = Flow.begin(.nativeInsert)
        _ = try? await Flow.$current.withValue(flow) {
            let e = Equation(root: Slot(items: [.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))]))
            try await f.host.insertNativeEquation(e, dialog: FailingDialog(), unsupported: ["frac"])
        }
        flow.end()
    }
    let root = try #require(sink.all.first)
    #expect(root.attributes[.nativeUnsupportedCount] == .int(1))
}

/// The alert's last line for each outcome class: the code and the trace reference, nothing
/// of the user's.
@Test(arguments: [PagesBridgeError.pagesShowsDialog, .noCopyAnswer, .insertNotConfirmed,
                  .insertedButNotFinished(stage: .baseline, cause: nil)])
func theAlertEndsWithTheErrorAndReference(error: PagesBridgeError) throws {
    let sink = SpanLog()
    let trace = Flow.$sinkOverride.withValue(sink) { () -> TraceID in
        let flow = Flow.begin(.commit)
        flow.end(error: error)
        return flow.traceID
    }
    let alert = CommitAlert.make(for: error, editorOpen: true, trace: trace)
    let line = try #require(alert.info.components(separatedBy: "\n").last)
    #expect(line == "Error \(error.code.reference) · Reference \(trace.short)")
    #expect(line.count == "Error MTR-000 · Reference 00000000".count)
}

/// The reference is the start of the trace ID in the sink and in the local file.
@Test func theReferenceFindsTheTraceInTheSinkAndTheFile() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "mtr-ref-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = DiagnosticsFile(folder: folder)
    let sink = SpanLog()
    let trace = Diag.$fileOverride.withValue(file) {
        Flow.$sinkOverride.withValue(sink) { () -> TraceID in
            let flow = Flow.begin(.commit)
            flow.end(error: PagesBridgeError.noCopyAnswer)
            return flow.traceID
        }
    }
    file.flush()
    let reference = String(try #require(CommitAlert.make(for: PagesBridgeError.noCopyAnswer, editorOpen: false, trace: trace)
        .info.components(separatedBy: "Reference ").last))
    #expect(sink.all.first?.traceID.hex.hasPrefix(reference) == true)
    let text = try String(contentsOf: file.url, encoding: .utf8)
    #expect(text.contains("\"trace\":\"\(reference)"))
}

// MARK: #320: the commit's trace

/// A successful commit: one root and its 7 steps, all in one trace, each step ok; the root
/// says what was replaced, that the paste went out, and how the shift was set.
@MainActor
@Test func aCommitTracesItsSevenSteps() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    let sink = SpanLog()
    try await Flow.$sinkOverride.withValue(sink) { try await f.host.commit(try pdf("x")) }
    let root = try #require(sink.all.first { $0.name == SpanName.commit.rawValue })
    let steps = sink.all.filter { $0.parentID == root.spanID }
    #expect(steps.map(\.name) == commitSteps)
    #expect(Set(commitSteps) == Set(FlowStep.allCases.map(\.rawValue)))
    #expect(Set(sink.all.map(\.traceID)) == [root.traceID])
    #expect(steps.allSatisfy { $0.outcome == .ok })
    #expect(root.outcome == .ok)
    #expect(root.attributes[.commitTarget] == .token(CommitTarget.caret))
    #expect(root.attributes[.commitPasted] == .bool(true))
    #expect(root.attributes[.baselinePath] == .token(BaselinePath.popover))
    #expect(root.attributes[.axGranted] == .bool(true))
    #expect(root.attributes[.pagesRelaunched] == .bool(false))
    #expect(root.attributes[.selectionUnknown] == .bool(false))
}

/// A step that fails carries its own outcome and code; the root has them too, and no paste.
@MainActor
@Test func theFailedStepCarriesItsOutcome() async throws {
    let f = Fake()
    defer { f.pasteboard.releaseGlobally() }
    (f.host.dialogs as? FakeDialogs)?.shows = true // Pages shows a sheet: refused at "front"
    let sink = SpanLog()
    await Flow.$sinkOverride.withValue(sink) { _ = try? await f.host.commit(try pdf("x")) }
    let root = try #require(sink.all.first { $0.name == SpanName.commit.rawValue })
    let front = try #require(sink.all.first { $0.name == FlowStep.front.rawValue })
    #expect(front.outcome == .refused && front.error == .pagesShowsDialog)
    #expect(root.outcome == .refused && root.error == .pagesShowsDialog)
    #expect(root.attributes[.commitPasted] == .bool(false))
    #expect(root.attributes[.baselinePath] == .token(BaselinePath.none))
}

/// The issue's case: a Close and Return whose host throws keysNotHandled gives a root with
/// the code keys_not_handled and the outcome nothing_inserted, and says it was a close.
@MainActor
@Test(.noVisibleWindows) func aCloseThatThrowsKeysNotHandledIsTraced() async throws {
    final class Host: EquationHost {
        var returnTitle: String { "Close and Return to Test" }
        func load() -> Equation? { nil }
        func commit(_ pdf: EquationPDF) async throws { throw PagesBridgeError.keysNotHandled }
    }
    let sink = SpanLog()
    await Flow.$sinkOverride.withValue(sink) {
        let c = EditorWindowController(host: Host())
        c.showWindow(nil)
        c.equationView.insertText("x+1", replacementRange: NSRange(location: NSNotFound, length: 0))
        c.window?.performClose(nil)
        await c.commitTask?.value
        c.closeWithoutCommit()
    }
    let root = try #require(sink.all.first { $0.name == SpanName.commit.rawValue })
    #expect(root.error == .keysNotHandled)
    #expect(root.outcome == .nothingInserted)
    #expect(root.attributes[.commitKind] == .token(CommitKind.close))
    #expect(root.attributes[.equationSize] == .token(SizeClass.xs))
    #expect(root.attributes[.fastInsert] == .bool(false))
}

/// An English menu title that is not there (a Pages in another language) is recorded on the
/// span with the menu's token; a menu bar that did not answer is not a lookup failure.
@MainActor
@Test func aMissingEnglishMenuIsRecorded() throws {
    #expect(MenuSelectionReader.lookupFailed(barTitles: ["Pages", "Bearbeiten"], editFound: false, copyFound: false))
    #expect(MenuSelectionReader.lookupFailed(barTitles: ["Pages", "Edit"], editFound: true, copyFound: false))
    #expect(!MenuSelectionReader.lookupFailed(barTitles: ["Pages", "Edit"], editFound: true, copyFound: true))
    #expect(!MenuSelectionReader.lookupFailed(barTitles: [nil, nil], editFound: false, copyFound: false))
    let sink = SpanLog()
    Flow.$sinkOverride.withValue(sink) {
        let root = Flow.begin(.commit)
        Flow.$current.withValue(root) { Flow.menuLookupFailed(.editCopy) }
        root.end()
    }
    #expect(sink.all.first?.attributes[.menuLookupFailed] == .token(MenuLookup.editCopy))
}

/// The Pages UI language: English or another, from its localizations and the preferred
/// languages.
@Test func pagesUILanguage() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "Pages-\(UUID().uuidString).app")
    defer { try? FileManager.default.removeItem(at: dir) }
    for l in ["en", "de"] {
        try FileManager.default.createDirectory(at: dir.appending(path: "Contents/Resources/\(l).lproj"),
                                                withIntermediateDirectories: true)
    }
    try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.apple.Pages"], format: .xml, options: 0)
        .write(to: dir.appending(path: "Contents/Info.plist"))
    #expect(Pages.uiLanguage(at: dir, preferred: ["en-US"]) == .english)
    #expect(Pages.uiLanguage(at: dir, preferred: ["de-DE"]) == .other)
    #expect(Pages.uiLanguage(at: nil) == nil)
}
}
