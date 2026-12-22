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
    /// A mouse button is down on one of Pages' controls: Accessibility answers, and Pages throws
    /// the keys away (seen on screen). The numbers of the keys (in `sent`) that it gets then.
    var thrownAway = 0..<0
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

    /// Each key, handled or not.
    private(set) var sent: [KeySender.Key] = []

    func send(_ key: KeySender.Key) throws {
        sent.append(key.asArrow)
        if thrownAway.contains(sent.count - 1) { return }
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
            var pdf: Data?
            let rich = String(items[selected].map { item -> Character in
                switch item {
                case .text(let c): return c
                case .picture(let s): pdf = pdfs[s]; return "\u{FFFC}"
                case .zeroWidthSpace: return "\u{200B}"
                }
            })
            let plain = String(items[selected].compactMap { if case .text(let c) = $0 { c } else { nil } })
            pagesCopy(rich: rich, plain: plain, pdf: pdf, to: pasteboard)
        case .backspace:
            if selected.isEmpty, selected.lowerBound > 0 { selected = selected.lowerBound - 1..<selected.lowerBound }
            items.removeSubrange(selected)
            caret(selected.lowerBound)
        case .shiftLeft where !selected.isEmpty && !movesStart: selected = selected.lowerBound..<selected.upperBound - 1
        case .shiftRight where !selected.isEmpty && movesStart: selected = selected.lowerBound + 1..<selected.upperBound
        case .shiftLeft:
            movesStart = true
            selected = max(selected.lowerBound - 1, 0)..<selected.upperBound
        case .shiftRight:
            movesStart = false
            selected = selected.lowerBound..<min(selected.upperBound + 1, items.count)
        case .left: caret(selected.isEmpty ? max(selected.lowerBound - 1, 0) : selected.lowerBound)
        case .right: caret(selected.isEmpty ? min(selected.upperBound + 1, items.count) : selected.upperBound)
        default: break
        }
    }

    /// Shift+arrow moves the start of the selection, not its end: the first one went left.
    private var movesStart = false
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
    var host: PagesHost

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

/// A selection is replaced or deleted only after a look at it in the same commit. A commit that
/// stopped before the look, or after it, leaves the next close to look again: the user's text can
/// be selected by then, by the app's own Shift+arrow or by the user.
@Suite(.noVisibleWindows) struct UncheckedSelectionTests {}

extension Fixture {
    /// `x` in the document, and an editor on it: edit again (Cmd+E). `after`: the text after it.
    fileprivate static func editing(_ target: PagesHost.Target, before: String = "ab", after: String,
                                    zeroWidthSpace: Bool = false) async throws -> Fixture {
        let f = Fixture(before)
        try await f.host.commit(pdf("x"))
        let i = before.count
        f.pages.items.replaceSubrange((i + (zeroWidthSpace ? 2 : 1))..., with: after.map(SlowPages.Item.text))
        f.pages.selected = i..<i + 1
        f.host = PagesHost(app: .current, editing: Equation(root: Slot(text: "x")), target: target)
        f.setUp(f.host)
        // The clicked picture: the fake copies no objects, so this close trusts the open's look.
        f.host.selectionUnchanged = target == .object
        f.pages.copies = 0
        return f
    }

    /// Another app comes to the front after `n` more keys, until `pagesIsBack`.
    fileprivate func pagesLosesTheFront(afterKeys n: Int) {
        let last = pages.sent.count + n
        host.pagesIsFront = { [pages] in pages.sent.count < last }
    }

    fileprivate func pagesIsBack() { host.pagesIsFront = { true } }

    /// Pages handles its keys again, and has the time it needs.
    fileprivate func pagesWakes() {
        pages.state = .working
        host.lateCopyTimeout = 30
    }

    /// A stall of Pages from the next `key` on, too long for the commit.
    fileprivate func pagesStalls(at key: KeySender.Key, _ state: SlowPages.State) {
        pages.stateAfter = (key, state)
        host.lateCopyTimeout = 0.1
    }

    fileprivate func commitThatFails(_ text: String) async throws {
        let p = try pdf(text)
        await #expect(throws: PagesBridgeError.self) { try await host.commit(p) }
    }
}

extension UncheckedSelectionTests {

/// After an Update the user put the caret elsewhere, and the close's Shift+Left selects their text.
/// Pages loses the front at each step up to the Right that takes the selection back.
@MainActor
@Test(arguments: 1...3)
func aLostFrontAfterTheSelectKeepsTheUsersText(keys: Int) async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 2..<2
    f.pagesLosesTheFront(afterKeys: keys)
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("y")) }
    f.pagesIsBack()
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace, .picture("x"), .zeroWidthSpace])
}

/// The caret is still after the equation: the next close replaces it, also from the selection that
/// the first one left.
@MainActor
@Test(arguments: 1...3)
func aLostFrontAfterTheSelectStillReplacesTheEquation(keys: Int) async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pagesLosesTheFront(afterKeys: keys)
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("y")) }
    f.pagesIsBack()
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
}

/// The first close saw our equation selected, then lost the front. The user puts the caret into
/// their text before the second close: that look says nothing of the selection now.
@MainActor
@Test(arguments: 1...3)
func theUsersClickBetweenTwoClosesCounts(keys: Int) async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pagesLosesTheFront(afterKeys: keys)
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("y")) }
    f.pagesIsBack()
    f.pages.selected = 1..<1
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .picture("y"), .zeroWidthSpace, .text("b"), .picture("x"), .zeroWidthSpace])
}

/// Pages does not handle the Shift+Left in time. It is not "nothing to select here": handled late,
/// it selects the user's text, and the paste (of this close or the next) went over it.
@MainActor
@Test(arguments: notHandled)
private func aLateSelectNeverPutsTheEquationOverTheUsersText(_ state: SlowPages.State) async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 2..<2
    f.pagesStalls(at: .shiftLeft, state)
    try await f.commitThatFails("y")
    f.pagesWakes()
    #expect(f.pages.text == "ab")
    try await f.host.commit(pdf("y"))
    #expect(f.pages.text == "ab")
    #expect(f.pages.pictures.filter { $0 == "x" }.count == 1)
    #expect(f.pages.pictures.contains("y"))
}

/// The same with the caret after the equation: the next close replaces it, no second one.
@MainActor
@Test func aLateSelectStillReplacesTheEquation() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pagesStalls(at: .shiftLeft, .blocked)
    await #expect(throws: PagesBridgeError.keysNotHandled) { try await f.host.commit(pdf("y")) }
    f.pagesWakes()
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
}

/// The caret is at the start of the text: nothing to select, and the equation goes in there.
@MainActor
@Test func aCaretAtTheStartOfTheTextStillGetsTheEquation() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 0..<0
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.picture("y"), .zeroWidthSpace, .text("a"), .text("b"), .picture("x"), .zeroWidthSpace])
}

/// Edit again, and the user puts the caret elsewhere while the editor is open.
@MainActor
@Test(arguments: [false, true])
func editAgainLooksBeforeItDeletes(remove: Bool) async throws {
    let f = try await Fixture.editing(.selection, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 0..<0
    if remove { try await f.host.removeEquation() } else { try await f.host.commit(pdf("y")) }
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures == (remove ? ["x"] : ["y", "x"]))
}

/// The same with some of the user's text selected: the close says so, and the next one puts the
/// equation in after that text.
@MainActor
@Test func editAgainKeepsTheTextThatTheUserSelected() async throws {
    let f = try await Fixture.editing(.selection, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 0..<2
    await #expect(throws: PagesBridgeError.selectionChanged) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.text == "abcd")
    try await f.host.commit(pdf("y"))
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures == ["y", "x"])
}

/// Our equation is still selected, with or without its U+200B: it is replaced, and nothing else.
@MainActor
@Test(arguments: [false, true], [1, 2])
func editAgainStillReplacesTheSelectedEquation(zeroWidthSpace: Bool, selected: Int) async throws {
    let f = try await Fixture.editing(.selection, after: "cd", zeroWidthSpace: zeroWidthSpace)
    defer { f.pasteboard.releaseGlobally() }
    if zeroWidthSpace { f.pages.selected = 2..<2 + selected }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace, .text("c"), .text("d")])
}

/// The clicked picture is trusted with no look only while Pages got nothing since the open. After a
/// close that failed, the user can have clicked somewhere.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection])
func onlyTheFirstCloseTrustsTheOpensLook(_ target: PagesHost.Target) async throws {
    let f = try await Fixture.editing(target, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.pagesLosesTheFront(afterKeys: 0)
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("y")) }
    f.pagesIsBack()
    f.pages.selected = 2..<2
    try await f.host.commit(pdf("y"))
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures == ["y", "x"])
}

/// Pages stalls during the look at the character after the old picture (Shift+Right, Cmd+C). That
/// character can be the user's: this close and the next one keep it.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection], [
    (KeySender.Key.shiftRight, SlowPages.State.blocked), (.shiftRight, .tracking), (.copy, .blocked),
])
private func aStallDuringTheLookAheadKeepsTheUsersNextCharacter(
    _ target: PagesHost.Target, _ stall: (key: KeySender.Key, state: SlowPages.State)
) async throws {
    let f = try await Fixture.editing(target, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [unowned f] in
        // The Cmd+C of the look, not the one before it.
        guard $0 == .right || $0 == .backspace, f.pages.stateAfter == nil, f.pages.state == .working else { return }
        f.pages.onHandled = nil
        f.pagesStalls(at: stall.key, stall.state)
    }
    try await f.commitThatFails("y")
    f.pagesWakes()
    #expect(f.pages.text == "abcd")
    try await f.host.commit(pdf("y"))
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures.contains("y"))
}

/// The old picture is deleted, and Pages stalled before the paste. What the user selects after that
/// stays: the next close puts the equation in after it.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection])
func aSelectionMadeAfterAStallIsKept(_ target: PagesHost.Target) async throws {
    let f = try await Fixture.editing(target, after: "cd", zeroWidthSpace: target == .selection)
    defer { f.pasteboard.releaseGlobally() }
    if target == .selection {
        f.pages.selected = 2..<4 // with its U+200B: no look-ahead
        f.pagesStalls(at: .backspace, .blocked)
    } else {
        f.pagesStalls(at: .copy, .blocked)
    }
    try await f.commitThatFails("y")
    f.pagesWakes()
    #expect(f.pages.pictures.isEmpty)
    f.pages.selected = 0..<2
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace, .text("c"), .text("d")])
}

/// The usual document: the U+200B follows. The next close replaces the equation, no second one.
@MainActor
@Test(arguments: [KeySender.Key.shiftRight, .copy])
func aStallDuringTheLookAheadMakesNoSecondEquation(at key: KeySender.Key) async throws {
    let f = try await Fixture.editing(.selection, after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [unowned f] in
        guard $0 == .right else { return }
        f.pages.onHandled = nil
        f.pagesStalls(at: key, .blocked)
    }
    try await f.commitThatFails("y")
    f.pagesWakes()
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace, .text("c"), .text("d")])
}

/// Nothing after the old picture (the end of the text, no U+200B): the look selects nothing, and
/// that is not a stall.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection])
func theEndOfTheTextIsNotAStall(_ target: PagesHost.Target) async throws {
    let f = try await Fixture.editing(target, after: "")
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
}
}

/// Pages throws the keys away that come while a mouse button is down on one of its controls. The
/// next close must find out what Pages did with the last ones: the equation stays the only one, at
/// its place.
@Suite(.noVisibleWindows) struct DroppedKeysTests {}

extension Fixture {
    /// The caret after `before`, with `after` behind it.
    fileprivate convenience init(before: String, after: String) {
        self.init(before + after)
        pages.selected = before.count..<before.count
        host.lateCopyTimeout = 30
    }

    /// The mouse button goes down before the key number `n` of a commit, and up after it.
    fileprivate func commitWithADrop(from n: Int, _ pdf: EquationPDF) async {
        pages.thrownAway = pages.sent.count + n..<Int.max
        try? await host.commit(pdf)
        pages.thrownAway = 0..<0
        await pagesAsked(1) // the user needs a moment for the next close
    }

    fileprivate func document(_ before: String, _ equation: String?, _ after: String) -> [SlowPages.Item] {
        before.map(SlowPages.Item.text) + (equation.map { [.picture($0), .zeroWidthSpace] } ?? [])
            + after.map(SlowPages.Item.text)
    }
}

/// The first key that Pages throws away, and the text before and after the caret. At the start of
/// the text, the drop of the Cmd+V has its own test, and a drop from the Shift+Left on the picture
/// leaves the old U+200B, which nobody sees.
private let drops = (0..<8).flatMap { n in
    [("ab", "cd"), ("ab", ""), ("", "cd")].map { (key: n, before: $0.0, after: $0.1) }
}.filter { $0.before != "" || 1...4 ~= $0.key }

extension DroppedKeysTests {

/// The keys of a commit: Cmd+V, Shift+Left twice, Right, Left, Shift+Left, Right, Right. Seen on
/// screen: from the Cmd+V on, the next close put the equation at the start of the next line; from
/// the Shift+Left on, it put a second one there.
@MainActor
@Test(arguments: drops)
func theNextCloseLeavesOneEquationAtItsPlace(_ drop: (key: Int, before: String, after: String)) async throws {
    let f = Fixture(before: drop.before, after: drop.after)
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithADrop(from: drop.key, try pdf("x"))
    #expect(f.pages.items == f.document(drop.before, drop.key == 0 ? nil : "x", drop.after))
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document(drop.before, "y", drop.after))
    #expect(f.clipboard == "OLD")
}

/// The same with an empty equation: the close takes out the equation that is in, and nothing else.
@MainActor
@Test(arguments: drops)
func anEmptyCloseAfterADropTakesOnlyTheEquationOut(_ drop: (key: Int, before: String, after: String)) async throws {
    let f = Fixture(before: drop.before, after: drop.after)
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithADrop(from: drop.key, try pdf("x"))
    try await f.host.removeEquation()
    #expect(f.pages.items == f.document(drop.before, nil, drop.after))
    #expect(f.clipboard == "OLD")
}

/// The Cmd+V is thrown away with the caret at the start of the text. Shift+Left selects nothing
/// there, so the app cannot tell if the old Cmd+V still comes: it says so and pastes nothing.
@MainActor
@Test func aDroppedPasteAtTheStartOfTheText() async throws {
    let f = Fixture(before: "", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithADrop(from: 0, try pdf("x"))
    await #expect(throws: PagesBridgeError.insertNotConfirmed) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.items == f.document("", nil, "cd"))
    f.pages.isRunning = false // ends the wait
    await f.clipboardWait()
}
}

/// A mouse button down on the text: Pages keeps the keys and handles them after the release, and the
/// release puts the caret where the mouse is (seen on screen). So the caret can move between two of
/// our keys. The next close must not put a second equation in: it replaces the first one, or it
/// stops with a message and changes nothing.
@Suite(.noVisibleWindows) struct LateKeysMovedCaretTests {}

extension Fixture {
    /// "ab|cd" and a commit of `x` while the button is down: its keys are the Cmd+V and Shift+Left twice.
    fileprivate static func commitWithTheButtonDownOnTheText() async throws -> Fixture {
        let f = Fixture(before: "ab", after: "cd")
        f.pages.state = .tracking
        await f.commitWithNoAnswer(try pdf("x"))
        #expect(f.pages.waiting == [.paste, .shiftLeft, .shiftLeft])
        return f
    }

    /// The release: Pages handles `keys` of the waiting keys, the caret goes to `place`, then the
    /// other keys.
    fileprivate func release(after keys: Int, caretTo place: Int) {
        let waiting = pages.waiting
        pages.waiting = Array(waiting.prefix(keys))
        pages.state = .working
        pages.selected = place..<place
        for key in waiting.dropFirst(keys) { try? pages.send(key) }
    }

    /// Closes with `y`: one equation, or an error and no change. The user's text stays.
    fileprivate func closeMakesNoSecondEquation() async throws {
        let before = pages.items
        do {
            try await host.commit(pdf("y"))
            #expect(pages.pictures == ["y"])
        } catch is PagesBridgeError {
            #expect(pages.items == before)
        }
        #expect(pages.text == "abcd")
    }
}

/// Where the release puts the caret in "ab[x][U+200B]cd": before the equation (the place where the
/// caret was), in the text before it, at the start and at the end of the text.
private let releases = (1...3).flatMap { keys in [2, 1, 0, 6].map { (keysBefore: keys, caret: $0) } }

extension LateKeysMovedCaretTests {

@MainActor
@Test(arguments: releases)
func theNextCloseMakesNoSecondEquation(_ release: (keysBefore: Int, caret: Int)) async throws {
    let f = try await Fixture.commitWithTheButtonDownOnTheText()
    defer { f.pasteboard.releaseGlobally() }
    f.release(after: release.keysBefore, caretTo: release.caret)
    #expect(f.pages.items == f.document("ab", "x", "cd"))
    try await f.closeMakesNoSecondEquation()
    f.pages.isRunning = false // ends a wait for Pages
    await f.clipboardWait()
}

/// The user closes a second time while the button is still down.
@MainActor
@Test(arguments: releases)
func aSecondCloseBeforeTheReleaseMakesNoSecondEquation(_ release: (keysBefore: Int, caret: Int)) async throws {
    let f = try await Fixture.commitWithTheButtonDownOnTheText()
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithNoAnswer(try pdf("y"))
    f.release(after: release.keysBefore, caretTo: release.caret)
    #expect(f.pages.items == f.document("ab", "x", "cd"))
    try await f.closeMakesNoSecondEquation()
    f.pages.isRunning = false
    await f.clipboardWait()
}

/// The release puts the caret somewhere before Pages handles any key: all of them work there.
@MainActor
@Test(arguments: [0, 1, 2, 4])
func aCaretMovedBeforeThePasteLeavesOneEquationThere(caret: Int) async throws {
    let f = try await Fixture.commitWithTheButtonDownOnTheText()
    defer { f.pasteboard.releaseGlobally() }
    f.release(after: 0, caretTo: caret)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document(String("abcd".prefix(caret)), "y", String("abcd".dropFirst(caret))))
    #expect(f.clipboard == "OLD")
}
}
