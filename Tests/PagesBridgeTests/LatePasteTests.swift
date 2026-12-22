import AppKit
import EditorUI
import MathCore
import MathExport
import Testing
@testable import PagesBridge

/// A Cmd+V that Pages has not handled yet cannot be taken back: it pastes what is on the
/// clipboard when Pages gets to it. The user's old clipboard must not be there then.
@Suite(.noVisibleWindows) struct LatePasteTests {}

/// A Pages document that handles its keys in order, or later. A paste reads the pasteboard
/// when it is handled, not when it is sent.
@MainActor
private final class SlowPages: KeySending, SelectionReading {
    enum Item: Equatable { case text(Character), picture(String), zeroWidthSpace }
    enum State {
        case working
        /// The main thread is busy: no answer to Accessibility, the keys wait.
        case blocked
        /// A mouse-tracking loop: Accessibility answers, the keys wait (seen on screen).
        case tracking
    }

    var items: [Item]
    var selected: Range<Int>
    var state = State.working { didSet { handleKeys() } }
    /// The state changes right after this key was sent.
    var stateAfter: (key: KeySender.Key, state: State)?
    /// Right after `stateAfter`.
    var onBlocked: (() -> Void)?
    var waiting: [KeySender.Key] = []
    /// How many Cmd+C with a selection it handled.
    var copies = 0
    var isRunning = true
    let pasteboard: NSPasteboard

    init(_ text: String, pasteboard: NSPasteboard) {
        items = text.map(Item.text)
        selected = items.count..<items.count
        self.pasteboard = pasteboard
    }

    var pictures: [String] { items.compactMap { if case .picture(let s) = $0 { s } else { nil } } }
    var text: String { String(items.compactMap { if case .text(let c) = $0 { c } else { nil } }) }

    func send(_ key: KeySender.Key) throws {
        waiting.append(key.asArrow)
        if let s = stateAfter, s.key == key.asArrow { stateAfter = nil; state = s.state; onBlocked?() }
        handleKeys()
    }

    /// How many times the wait for Pages asked.
    private(set) var asked = 0
    func answers() -> Bool { asked += 1; return state != .blocked }

    func hasSelection(pid: pid_t) -> Bool? { state == .blocked ? nil : !selected.isEmpty }

    private func handleKeys() {
        guard state == .working else { return }
        while !waiting.isEmpty { handle(waiting.removeFirst()) }
    }

    var onHandled: ((KeySender.Key) -> Void)?

    private func handle(_ key: KeySender.Key) {
        defer { onHandled?(key) }
        switch key {
        case .paste:
            var new: [Item] = []
            if let d = pasteboard.data(forType: .pdf), let e = PDFReader.read(d)?.equation {
                new = [.picture(LaTeXWriter.latex(e)), .zeroWidthSpace]
                pdfs[LaTeXWriter.latex(e)] = d
            } else if let s = pasteboard.string(forType: .string) {
                new = s.map(Item.text)
            }
            items.replaceSubrange(selected, with: new)
            caret(selected.lowerBound + new.count)
        case .copy:
            guard !selected.isEmpty else { return }
            copies += 1
            pasteboard.clearContents()
            pasteboard.setData(Data(), forType: pagesType)
            for case .picture(let s) in items[selected] {
                pasteboard.setData(pdfs[s]!, forType: NSPasteboard.PasteboardType("com.apple.iWork.TSPData.12"))
            }
            let text = String(items[selected].compactMap { if case .text(let c) = $0 { c } else { nil } })
            if !text.isEmpty { pasteboard.setString(text, forType: .string) }
        case .backspace:
            if selected.isEmpty, selected.lowerBound > 0 { selected = selected.lowerBound - 1..<selected.lowerBound }
            items.removeSubrange(selected)
            caret(selected.lowerBound)
        case .shiftLeft: selected = max(selected.lowerBound - 1, 0)..<selected.upperBound
        case .shiftRight: selected = selected.lowerBound..<min(selected.upperBound + 1, items.count)
        case .left: caret(selected.isEmpty ? max(selected.lowerBound - 1, 0) : selected.lowerBound)
        case .right: caret(selected.isEmpty ? min(selected.upperBound + 1, items.count) : selected.upperBound)
        default: break
        }
    }

    private var pdfs: [String: Data] = [:]
    private func caret(_ i: Int) { selected = i..<i }
}

private struct NoShift: BaselineShifting {
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) { ("0 pt", "0 pt") }
}

@MainActor
private final class Fixture {
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    let pages: SlowPages
    let host: PagesHost

    init(_ text: String = "ab") {
        pasteboard.clearContents()
        pasteboard.setString("OLD", forType: .string)
        pages = SlowPages(text, pasteboard: pasteboard)
        host = PagesHost(app: .current)
        ClipboardLoan.on(pasteboard).quiet = .milliseconds(1)
        setUp(host)
    }

    /// A host for a second editor over the same Pages.
    func setUp(_ host: PagesHost) {
        host.keys = pages
        host.selection = pages
        host.shifter = NoShift()
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        let pages = pages // not self: the wait for Pages can be longer than the test
        host.isRunning = { _ in pages.isRunning }
        host.pagesAnswers = { _ in await pages.answers() }
        host.pagesIsFront = { true }
        host.activator = {}
        host.keysTimeout = 0.1
        host.copyTimeout = 0.1
        host.objectCopyTimeout = 0.1
        host.lateCopyTimeout = 0.3
    }

    var clipboard: String? { pasteboard.string(forType: .string) }

    /// A commit while Pages does not handle its keys: the result is not known.
    func commitWithNoAnswer(_ pdf: EquationPDF) async {
        await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await host.commit(pdf) }
    }

    /// The end of the wait for Pages.
    func clipboardWait() async { await ClipboardLoan.on(pasteboard).waiting?.value }

    /// The wait asked Pages `n` more times, or is over.
    func pagesAsked(_ n: Int) async {
        let end = pages.asked + n
        while pages.asked < end, ClipboardLoan.on(pasteboard).waiting != nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

@MainActor
private func pdf(_ text: String) throws -> EquationPDF { try PDFWriter.make(Equation(root: Slot(text: text))) }

/// The two ways Pages does not handle its keys.
private let notHandled: [SlowPages.State] = [.blocked, .tracking]

extension LatePasteTests {

/// Pages stops before it handles the paste and wakes after the commit gave up: the old
/// clipboard text went into the document. Now the late paste puts the equation in, and the
/// user's clipboard is back after it.
@MainActor
@Test(arguments: notHandled)
private func aLatePasteDoesNotPutTheOldClipboardIn(_ state: SlowPages.State) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = state
    await f.commitWithNoAnswer(try pdf("x"))
    f.pages.state = .working
    #expect(f.pages.text == "ab")
    #expect(f.pages.pictures == ["x"])
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// As long as Pages does not handle its keys, the old clipboard stays away, also when Pages
/// answers Accessibility all the time.
@MainActor
@Test(arguments: notHandled)
private func theOldClipboardStaysAwayWhileThePasteWaits(_ state: SlowPages.State) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = state
    await f.commitWithNoAnswer(try pdf("x"))
    await f.pagesAsked(5)
    #expect(f.clipboard == nil)
    #expect(f.pasteboard.data(forType: .pdf) != nil)
    f.pages.isRunning = false // ends the wait
    await f.clipboardWait()
}

/// Seen on screen: a double-click with no mouse-up. Pages answers "something is selected" (the
/// user's word) while its keys wait. The next close sends Shift+Left: that selection is not a
/// sign that Pages handled the paste.
@MainActor
@Test func aSelectionOfTheUserIsNoSignThatThePasteWasHandled() async throws {
    let f = Fixture("ab word")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 3..<7
    f.pages.state = .tracking
    await f.commitWithNoAnswer(try pdf("x"))
    await #expect(throws: PagesBridgeError.noCopyAnswer) { try await f.host.commit(pdf("x")) }
    await f.pagesAsked(5)
    #expect(f.clipboard == nil)
    f.pages.state = .working
    #expect(f.pages.text == "ab ") // the paste replaces the selection, as always
    #expect(f.pages.pictures == ["x"])
}

/// Another app came to the front right after the paste, before Pages handled it.
@MainActor
@Test func aLatePasteAfterASwitchDoesNotPutTheOldClipboardIn() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = .tracking
    let pages = f.pages
    f.host.pagesIsFront = { !pages.waiting.contains(.paste) }
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: true)) { try await f.host.commit(pdf("x")) }
    #expect(f.clipboard == nil)
    f.pages.state = .working
    #expect(f.pages.text == "ab")
    #expect(f.pages.pictures == ["x"])
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// What the user copies while the paste waits is theirs: it stays, and the old text does not
/// come back over it.
@MainActor
@Test func theUsersNewCopyWins() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = .tracking
    await f.commitWithNoAnswer(try pdf("x"))
    f.pasteboard.clearContents()
    f.pasteboard.setString("NEW", forType: .string)
    await f.clipboardWait()
    #expect(f.clipboard == "NEW")
}

/// The same for a copy during the commit itself.
@MainActor
@Test func aCopyDuringTheCommitWins() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [pasteboard = f.pasteboard] in
        guard $0 == .paste else { return }
        pasteboard.clearContents()
        pasteboard.setString("NEW", forType: .string)
    }
    try await f.host.commit(pdf("x"))
    #expect(f.pages.pictures == ["x"])
    #expect(f.clipboard == "NEW")
}

/// Pages quit (or was force-quit): the paste cannot come any more.
@MainActor
@Test(arguments: notHandled)
private func theClipboardIsBackWhenPagesQuits(_ state: SlowPages.State) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = state
    await f.commitWithNoAnswer(try pdf("x"))
    f.pages.isRunning = false
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// The next close after a late paste replaces that picture: one equation, the new one.
@MainActor
@Test(arguments: notHandled)
private func theNextCloseAfterALatePasteMakesNoDuplicate(_ state: SlowPages.State) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = state
    await f.commitWithNoAnswer(try pdf("x"))
    f.pages.state = .working
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
    #expect(f.clipboard == "OLD")
}

/// The next close comes while the first paste still waits, and Pages wakes during it, or after
/// it for a third close: one equation, and never the old clipboard text.
@MainActor
@Test(arguments: notHandled, [true, false])
private func aCloseWhileThePasteWaitsMakesNoDuplicate(_ state: SlowPages.State, wakesDuring: Bool) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = state
    await f.commitWithNoAnswer(try pdf("x"))
    if wakesDuring {
        f.pages.stateAfter = (.shiftLeft, .working)
        try await f.host.commit(pdf("y"))
    } else {
        await f.commitWithNoAnswer(try pdf("y"))
        #expect(f.clipboard == nil)
        f.pages.state = .working
        #expect(f.pages.text == "ab")
        #expect(f.pages.pictures.count == 1)
        f.pages.selected = f.pages.items.count..<f.pages.items.count // the user took the selection away
        try await f.host.commit(pdf("y"))
    }
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
    #expect(f.clipboard == "OLD")
}

/// The user emptied the equation and closed while the paste still waits (seen on screen): the
/// close cannot take the picture out, and says so. The clipboard is right, also for the next editor.
@MainActor
@Test(arguments: notHandled)
private func anEmptyCloseWhileThePasteWaitsIsNotDone(_ state: SlowPages.State) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = state
    await f.commitWithNoAnswer(try pdf("x"))
    await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await f.host.removeEquation() }
    #expect(f.clipboard == nil)
    f.pages.state = .working
    #expect(f.pages.text == "ab")
    let next = PagesHost(app: .current)
    f.setUp(next)
    f.pages.selected = 0..<0
    try await next.commit(pdf("z"))
    #expect(f.pages.pictures == ["z", "x"])
    #expect(f.clipboard == "OLD")
}
}

/// Another program writes to the clipboard when the app reads the selection with Cmd+C. That is
/// not "the selection is not our picture": the commit then put a second equation in.
@Suite(.noVisibleWindows) struct ClipboardRaceTests {}

extension Fixture {
    /// The document has the equation `x` from an Update.
    fileprivate static func afterAnUpdate() async throws -> Fixture {
        let f = Fixture()
        f.host.lateCopyTimeout = 30 // the wait ends when Pages is seen to be idle, not on time
        try await f.host.commit(pdf("x"))
        #expect(f.pages.items == [.text("a"), .text("b"), .picture("x"), .zeroWidthSpace])
        f.pages.copies = 0
        return f
    }

    /// Another program writes `ms` after each of Pages' next `times` copies.
    fileprivate func anotherProgramWrites(_ times: Int, after ms: Int = 0) {
        var left = times
        pages.onHandled = { [pasteboard] key in
            guard key == .copy, left > 0 else { return }
            left -= 1
            if ms == 0 { return write("another program", to: pasteboard) }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(ms))
                write("another program", to: pasteboard)
            }
        }
    }
}

@MainActor
private func write(_ s: String, to pasteboard: NSPasteboard) {
    pasteboard.clearContents()
    pasteboard.setString(s, forType: .string)
}

extension ClipboardRaceTests {

/// The write comes before the app sees Pages' copy, or while it waits for all of it, or as it
/// reads it. The result is the same for each order.
@MainActor
@Test(arguments: [0, 20, 40, 60])
func aWriteAfterPagesAnswerDoesNotMakeASecondEquation(ms: Int) async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.anotherProgramWrites(1, after: ms)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
}

/// Pages is busy with the Cmd+C, and another program writes first: Pages' own answer decides.
@MainActor
@Test func aWriteBeforePagesAnswerDoesNotMakeASecondEquation() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.stateAfter = (.copy, .blocked)
    f.pages.onBlocked = { [pages = f.pages, pasteboard = f.pasteboard] in
        write("another program", to: pasteboard)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            pages.state = .working
        }
    }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
    #expect(f.pages.copies == 1)
}

/// A program that writes after each copy: the app asks three times, then stops with a message.
/// The document is as it was, and the next close replaces the equation.
@MainActor
@Test func aProgramThatAlwaysWritesStopsTheCommit() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.anotherProgramWrites(.max)
    await #expect(throws: PagesBridgeError.clipboardChanged) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("x"), .zeroWidthSpace])
    #expect(f.pages.selected.isEmpty)
    #expect(f.pages.copies == PagesCopy.attempts)
    #expect(f.clipboard == "OLD")
    f.pages.onHandled = nil
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
}

/// The same for a close with an empty equation: nothing is removed on an unclear answer.
@MainActor
@Test func aProgramThatAlwaysWritesStopsTheRemoval() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.anotherProgramWrites(.max)
    await #expect(throws: PagesBridgeError.clipboardChanged) { try await f.host.removeEquation() }
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("x"), .zeroWidthSpace])
}

/// A clipboard manager that writes Pages' copy again, with a type of its own: still Pages' answer.
@MainActor
@Test func pagesCopyWrittenAgainIsStillPagesAnswer() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [pasteboard = f.pasteboard] key in
        guard key == .copy else { return }
        PasteboardSnapshot(pasteboard).restore(to: pasteboard)
        pasteboard.addTypes([.init("com.example.manager")], owner: nil)
    }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
}

/// The caret did move: Pages' clear answer still puts the equation in at the caret.
@MainActor
@Test func aMovedCaretStillGetsANewEquation() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 2..<2
    f.anotherProgramWrites(1)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace, .picture("x"), .zeroWidthSpace])
}

/// The caret moved, and Pages is too busy to answer the Cmd+C: the selection was never looked at.
/// The next close looks again, it does not delete what the app selected.
@MainActor
@Test func aSelectionWithNoAnswerIsNotDeletedByTheNextClose() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 2..<2
    f.pages.stateAfter = (.copy, .blocked)
    f.host.lateCopyTimeout = 0.1
    await #expect(throws: PagesBridgeError.noCopyAnswer) { try await f.host.commit(pdf("y")) }
    f.pages.state = .working
    f.host.lateCopyTimeout = 30
    try await f.host.commit(pdf("y"))
    #expect(f.pages.text == "ab")
    #expect(f.pages.pictures == ["y", "x"])
}

/// Edit again with only the picture selected: the look at the character after it. On an unclear
/// answer nothing is deleted, and the next close replaces the picture.
@MainActor
@Test func anUnclearLookAfterThePictureDeletesNothing() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    let host = PagesHost(app: .current, editing: Equation(root: Slot(text: "x")), target: .selection)
    f.setUp(host)
    host.lateCopyTimeout = 30
    f.pages.selected = 2..<3
    f.anotherProgramWrites(.max)
    await #expect(throws: PagesBridgeError.clipboardChanged) { try await host.commit(pdf("y")) }
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("x"), .zeroWidthSpace])
    f.pages.onHandled = nil
    try await host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
}

/// Cmd+E on a selected equation, with one write by another program: the equation opens.
@MainActor
@Test func editAgainFindsTheEquationAfterAWrite() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 2..<4
    f.anotherProgramWrites(1)
    let host = try await PagesHost.editSelection(in: .current, keys: f.pages, pasteboard: f.pasteboard,
                                                 selection: f.pages, isTrusted: true, copyTimeout: 30)
    #expect(host?.original == Equation(root: Slot(text: "x")))
}

/// With a write after each copy, the editor opens with a new equation that never replaces what is
/// selected.
@MainActor
@Test func editAgainWithNoClearAnswerReplacesNothing() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 2..<4
    f.anotherProgramWrites(.max)
    let host = try #require(try await PagesHost.editSelection(in: .current, keys: f.pages, pasteboard: f.pasteboard,
                                                              selection: f.pages, isTrusted: true, copyTimeout: 30))
    #expect(host.original == nil)
    #expect(host.selectionUnknown)
    f.pages.onHandled = nil
    f.setUp(host)
    try await host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("x"), .zeroWidthSpace, .picture("y"), .zeroWidthSpace])
}
}
