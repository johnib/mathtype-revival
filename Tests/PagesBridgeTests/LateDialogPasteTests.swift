// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import EditorUI
import MathCore
import Testing
@testable import PagesBridge

// File > Insert as Pages Equation, when Pages' equation dialog does not take the text through
// Accessibility: the LaTeX goes in with Cmd+A and Cmd+V. The user's old clipboard must not be on
// the pasteboard when Pages handles that Cmd+V, however late.

/// Pages' equation dialog. It handles its keys in order, or later; a paste reads the pasteboard
/// when it is handled.
@MainActor
private final class SlowDialog: NativeEquationDialog, KeySending {
    enum State {
        case working
        /// The main thread is busy: no answer to Accessibility, the keys wait.
        case blocked
        /// A mouse-tracking loop: Accessibility answers, the keys wait.
        case tracking
    }

    var state = State.working { didSet { catchUp() } }
    var text = ""
    var isOpen = true
    var isRunning = true
    /// The text box takes a value set through Accessibility.
    var takesValues = false
    private(set) var keys: [KeySender.Key] = []
    private(set) var cancels = 0
    /// How many times Pages was asked whether it answers.
    private(set) var asked = 0
    /// Called each time, with the count.
    var onAsked: ((Int) -> Void)?
    private var waiting: [KeySender.Key] = []
    private var lateValue: String?
    private var allSelected = false
    private let pasteboard: NSPasteboard
    var timeout: TimeInterval = 0.1

    init(_ pasteboard: NSPasteboard) { self.pasteboard = pasteboard }

    /// Called for each key, before Pages handles it.
    var onKey: (() -> Void)?

    func send(_ key: KeySender.Key) throws {
        onKey?()
        guard let key = try PagesKeys.read(key) else { return } // Pages does nothing with it
        keys.append(key)
        waiting.append(key)
        catchUp()
    }

    private func catchUp() {
        if state != .blocked, let v = lateValue { lateValue = nil; text = v }
        guard state == .working else { return }
        for key in waiting {
            if key == .paste {
                text = (allSelected ? "" : text) + (pasteboard.string(forType: .string) ?? "")
                allSelected = false
            } else if key == KeySender.Key(kVK_ANSI_A, .maskCommand) {
                allSelected = true
            }
        }
        waiting = []
    }

    // NativeEquationDialog: the real fill, over this text box.
    func insert(latex: String, pid: pid_t) async throws {
        var d = PagesEquationDialog()
        d.keys = self
        d.pasteboard = pasteboard
        d.timeout = timeout
        d.isFront = { _ in true }
        d.isRunning = { [unowned self] _ in isRunning }
        d.answers = { [unowned self] _ in
            asked += 1
            onAsked?(asked)
            return state != .blocked
        }
        let box = PagesEquationDialog.TextBox(set: { [unowned self] in
            guard takesValues else { return }
            lateValue = $0
            catchUp()
        }, read: { [unowned self] in state == .blocked ? .noAnswer : isOpen ? .text(text) : .gone })
        try await d.fill(box, with: latex, pid: pid)
    }

    func cancel(pid: pid_t) { cancels += 1 }
}

@MainActor
private final class Fixture {
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    let dialog: SlowDialog
    let host: PagesHost

    /// `editing`: the editor is on an equation that the user clicked in Pages.
    init(editing: Bool = false) {
        host = PagesHost(app: .current, editing: editing ? Equation(root: Slot(text: "x")) : nil,
                         target: editing ? .object : nil)
        pasteboard.clearContents()
        pasteboard.setString("OLD", forType: .string)
        dialog = SlowDialog(pasteboard)
        host.keys = FakeKeys()
        ClipboardLoan.on(pasteboard).quiet = .zero
        host.selection = FakeSelection()
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesIsFront = { true }
        host.pagesAnswers = { _ in true }
        host.activator = {}
    }

    func insert() async throws {
        try await host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: dialog)
    }

    /// The insert while Pages does not handle the paste.
    func insertWithNoAnswer() async {
        await #expect(throws: PagesBridgeError.equationTextNotTaken(expectedLength: 1, actualLength: 0)) { try await insert() }
    }

    var clipboard: String? { pasteboard.string(forType: .string) }

    /// The end of the wait for Pages.
    func clipboardWait() async { await ClipboardLoan.on(pasteboard).waiting?.value }
}

private let cmdA = KeySender.Key(kVK_ANSI_A, .maskCommand)

@Suite(.noRealTime) struct LateDialogPasteTests {}

extension LateDialogPasteTests {

/// Pages handles the paste after the insert gave up. The LaTeX goes into the dialog, not the
/// user's old text, and the user's clipboard is back after it. The dialog stays open for the
/// keys that wait: with it closed they would go into the document.
@MainActor
@Test func aLatePasteIntoTheEquationDialogDoesNotPutTheOldClipboardIn() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.dialog.state = .tracking
    await f.insertWithNoAnswer()
    #expect(f.dialog.keys == [cmdA, .paste])
    #expect(f.clipboard == "x")
    #expect(f.dialog.cancels == 0)
    f.dialog.state = .working
    #expect(f.dialog.text == "x")
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// Pages stops between the look at its text box and the paste: the same.
@MainActor
@Test func aBlockedPagesDoesNotPutTheOldClipboardIntoTheDialog() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.dialog.onAsked = { [dialog = f.dialog] in if $0 == 1 { dialog.state = .tracking } else if $0 == 2 { dialog.state = .blocked } }
    await f.insertWithNoAnswer()
    #expect(f.clipboard == "x")
    #expect(f.dialog.cancels == 0)
    f.dialog.onAsked = nil
    f.dialog.state = .working
    #expect(f.dialog.text == "x")
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// Pages is slow, but handles the paste while the insert waits: no error.
@MainActor
@Test func aSlowPasteIntoTheEquationDialogWorks() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.dialog.timeout = 60 // counted in looks, below
    f.dialog.state = .tracking
    f.dialog.onAsked = { [dialog = f.dialog] in if $0 == 10 { dialog.state = .working } }
    try await f.insert()
    #expect(f.dialog.text == "x")
    #expect(f.dialog.keys == [cmdA, .paste])
    #expect(f.dialog.cancels == 0)
    #expect(f.clipboard == "OLD")
}

/// Pages gives no answer after the Accessibility value: nothing is pasted, and the dialog is
/// closed as after any failed insert.
@MainActor
@Test func nothingIsPastedIntoABlockedEquationDialog() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.dialog.state = .blocked
    await #expect(throws: PagesBridgeError.axTimeout(.equationText)) { try await f.insert() }
    #expect(f.dialog.keys.isEmpty)
    #expect(f.dialog.cancels == 1)
    #expect(f.clipboard == "OLD")
}

/// The user closes the dialog just as the app selects its text. The Cmd+A can be for the document
/// then: no paste over it.
@MainActor
@Test func noPasteAfterTheEquationDialogIsClosed() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.dialog.onKey = { [dialog = f.dialog] in dialog.isOpen = false }
    await #expect(throws: PagesBridgeError.axElementNotFound(.equationText)) { try await f.insert() }
    #expect(f.dialog.keys == [cmdA])
    #expect(f.clipboard == "OLD")
}

/// The Accessibility value goes in late: no paste after it. A Cmd+V would still wait then, with
/// the right text already in the box and no sign of when Pages handled it.
@MainActor
@Test func aLateAccessibilityValueNeedsNoPaste() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.dialog.timeout = 60
    f.dialog.takesValues = true
    f.dialog.state = .blocked
    f.dialog.onAsked = { [dialog = f.dialog] in if $0 == 5 { dialog.state = .working } }
    try await f.insert()
    #expect(f.dialog.text == "x")
    #expect(f.dialog.keys.isEmpty)
    #expect(f.clipboard == "OLD")
}

/// The dialog is closed, or Pages quits: the wait ends and the user's clipboard is back.
@MainActor
@Test(arguments: [true, false])
func theClipboardIsBackWhenTheEquationDialogIsGone(pagesQuits: Bool) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.dialog.state = .tracking
    await f.insertWithNoAnswer()
    if pagesQuits { f.dialog.isRunning = false } else { f.dialog.isOpen = false }
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// What the user copies while the paste waits stays.
@MainActor
@Test func aNewCopyWinsOverTheEquationDialogsPaste() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.dialog.state = .tracking
    await f.insertWithNoAnswer()
    f.pasteboard.clearContents()
    f.pasteboard.setString("NEW", forType: .string)
    await f.clipboardWait()
    #expect(f.clipboard == "NEW")
}
}

/// Whether Pages has a selection: `next`, one answer for each read, then a caret.
@MainActor
private final class ScriptedSelection: SelectionReading {
    var next: [Bool?] = []
    func hasSelection(pid: pid_t) -> Bool? {
        guard !next.isEmpty else { return false }
        return next.removeFirst()
    }
}

extension LateDialogPasteTests {

/// Pages did not answer a Cmd+C of ours, and the insert gave up (MTR-302). The next insert waits
/// for that answer before it uses the clipboard. An answer after that replaced the LaTeX, and with
/// it the user's old clipboard was lost.
@MainActor
@Test func aLateCopyAnswerDoesNotReplaceTheLaTeX() async throws {
    let f = Fixture(editing: true)
    defer { f.pasteboard.releaseGlobally() }
    let selection = ScriptedSelection()
    f.host.selection = selection
    f.host.selectionUnchanged = true
    f.host.objectCopyTimeout = 0.05
    f.host.lateCopyTimeout = 0.05
    selection.next = [true, true] + Array(repeating: nil, count: 1000)
    let late = LateAnswer()
    f.host.pagesAnswers = { _ in await late.pagesAnswers() }
    await #expect(throws: PagesBridgeError.noCopyAnswer) { try await f.insert() }

    // It comes while the insert waits for it.
    f.host.lateCopyTimeout = 30
    f.host.keysTimeout = 30
    selection.next = []
    late.answer = { pagesCopy(rich: "n", plain: "n", pdf: nil, to: f.pasteboard) }
    late.looks = 3
    f.dialog.onKey = { #expect(late.came) }
    try await f.insert()
    #expect(late.came)
    #expect(f.dialog.text == "x")
    #expect(f.clipboard == "OLD")
}
}
