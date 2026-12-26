// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport
import Testing
@testable import EditorUI
@testable import PagesBridge

/// A Cmd+V that Pages has not handled yet cannot be taken back: it pastes what is on the
/// clipboard when Pages gets to it. The user's old clipboard must not be there then.
@Suite(.noVisibleWindows, .noRealTime) struct LatePasteTests {}

/// A Pages document that handles its keys in order, or later. A paste reads the pasteboard
/// when it is handled, not when it is sent.
@MainActor
final class SlowPages: KeySending, SelectionReading {
    /// `markEnd`: the second U+200B of the app's mark. For Pages and the app it is a U+200B as any other.
    enum Item: Equatable { case text(Character), picture(String), zeroWidthSpace, markEnd, nonJoiner }
    enum State {
        case working
        /// The main thread is busy: no answer to Accessibility, the keys wait.
        case blocked
        /// A mouse-tracking loop: Accessibility answers, the keys wait (seen on screen).
        case tracking
    }

    var items: [Item]
    var selected: Range<Int>
    var state = State.working {
        didSet {
            if state == .tracking, oldValue != .tracking { mousePresses += 1 }
            handleKeys()
        }
    }
    var mousePresses: UInt32 = 0
    /// False: the app does not see the mouse, so only what Pages says is left.
    var showsMouse = true
    var mouse: MouseState {
        looked()
        return showsMouse ? MouseState(presses: mousePresses, isDown: state == .tracking) : MouseState()
    }
    /// Pages works again after the app has looked at it so many times.
    var worksAfterLooks: Int?
    private func looked() {
        guard let n = worksAfterLooks else { return }
        worksAfterLooks = n > 0 ? n - 1 : nil
        if n == 0 { state = .working }
    }
    /// The user clicks: the caret goes to `i`.
    func click(_ i: Int) {
        mousePresses += 1
        objectSelected = false
        caret(i)
    }
    /// An equation that is in the document already.
    func put(_ name: String, _ pdf: EquationPDF, at i: Int, zeroWidthSpace: Bool) {
        items.insert(contentsOf: [.picture(name)] + (zeroWidthSpace ? [.zeroWidthSpace] : []), at: i)
        pdfs[name] = pdf.data
    }
    /// The user types a letter.
    func type(_ c: Character) {
        items.replaceSubrange(selected, with: [.text(c)])
        caret(selected.lowerBound + 1)
    }
    /// The user drags over `range`.
    func drag(_ range: Range<Int>) {
        mousePresses += 1
        objectSelected = false
        selected = range
        // No edge in the middle of one step.
        if selected.lowerBound < items.count, forth(back(selected.lowerBound)) != selected.lowerBound {
            selected = back(selected.lowerBound)..<selected.upperBound
        }
        if selected.upperBound < items.count, forth(back(selected.upperBound)) != selected.upperBound {
            selected = selected.lowerBound..<forth(back(selected.upperBound))
        }
    }
    /// The user clicks the picture `i`: Pages selects it as an object.
    func clickPicture(_ i: Int) {
        mousePresses += 1
        selected = i..<i + 1
        objectSelected = true
    }
    private(set) var objectSelected = false
    /// Esc: nothing is selected, and there is no caret.
    var nothingSelected = false
    /// The equation floats on the page: after its delete there is no caret in the text.
    var floats = false
    /// Cmd+V with no caret: the equation is a floating object somewhere on the page.
    private(set) var pastesWithNoCaret = 0
    /// After the delete of a clicked picture, the menus show the object until Pages has handled so many
    /// more keys. Seen on screen with Fast Insert: they show the caret after 0.96 s, or at the next key.
    var menusShowTheObjectForKeys = 0
    private var keysUntilTheMenusChange = 0
    var menusShowTheOldObject: Bool { keysUntilTheMenusChange > 0 }
    /// A second object is selected with the clicked picture (Shift+click).
    var secondObjectSelected = false
    /// What Shift+arrow does on a clicked picture. Nothing, in Pages 15; the app must not need that.
    var shiftArrowOnAnObject = ShiftArrowOnAnObject.nothing
    enum ShiftArrowOnAnObject: CaseIterable { case nothing, selectsText, leavesACaret }
    /// The state changes right after this key was sent. Cmd+V: the one with the equation, not the mark.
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
        NoRealTime.check()
        items = text.map(Item.text)
        selected = items.count..<items.count
        self.pasteboard = pasteboard
    }

    /// The text at the caret has a Baseline Shift, so what is pasted there as plain text has it too.
    var hasAShift = false
    /// The line goes from right to left.
    var isRightToLeft = false
    /// The text is an item of this list: each copy has the label before the text, also of a part of the item.
    var list: NSTextList?
    /// How many equations went into a paragraph with no character: it takes the style of the paste (#554).
    private(set) var stylesLost = 0
    private var paragraphIsEmpty: Bool {
        selected.isEmpty && (selected.lowerBound == 0 || items[selected.lowerBound - 1] == .text("\n"))
            && (selected.upperBound == items.count || items[selected.upperBound] == .text("\n"))
    }

    /// `key` is the Cmd+V with the equation, not the one with the mark.
    func isTheEquation(_ key: KeySender.Key) -> Bool { key == .paste && pasteboard.data(forType: .pdf) != nil }
    /// The document with no mark in it.
    var itemsWithoutTheMark: [Item] { Self.withoutTheMark(items) }
    static func withoutTheMark(_ items: [Item]) -> [Item] {
        var out = items
        while let i = out.firstIndex(of: .markEnd) { out.removeSubrange(i - 1...i) }
        return out
    }

    var pictures: [String] { items.compactMap { if case .picture(let s) = $0 { s } else { nil } } }
    var text: String { String(items.compactMap { if case .text(let c) = $0 { c } else { nil } }) }

    /// Each key, handled or not.
    private(set) var sent: [KeySender.Key] = []

    func send(_ key: KeySender.Key) throws {
        if key == .forTheMenus { // no command of Pages, but its menus are up to date after it
            waiting.append(key)
            return handleKeys()
        }
        guard let key = try Self.read(key) else { return } // Pages does nothing with it
        sent.append(key)
        if thrownAway.contains(sent.count - 1) { return }
        waiting.append(key)
        if let s = stateAfter, s.key == key, key != .paste || isTheEquation(key) { stateAfter = nil; state = s.state; onBlocked?() }
        handleKeys()
    }

    /// `PagesKeys.read`, one time for each key: it makes the real events, which is most of the time of a commit here.
    private static func read(_ key: KeySender.Key) throws -> KeySender.Key? {
        let id = UInt64(key.code) << 48 | key.flags.rawValue
        if let known = commands[id] { return known }
        let command = try PagesKeys.read(key)?.asArrow
        commands[id] = .some(command)
        return command
    }
    private static var commands: [UInt64: KeySender.Key?] = [:]

    /// How many times the wait for Pages asked.
    private(set) var asked = 0
    func answers() -> Bool { asked += 1; looked(); return state != .blocked }

    /// How many times Edit > Copy was read.
    var reads = 0
    func hasSelection(pid: pid_t) -> Bool? { reads += 1; return state == .blocked ? nil : !selected.isEmpty }

    /// Pages handles its keys one by one, each when a test says so.
    var oneByOne = false
    func handleOneKey() { if !waiting.isEmpty { handle(waiting.removeFirst()) } }

    private func handleKeys() {
        guard state == .working, !oneByOne else { return }
        while !waiting.isEmpty { handle(waiting.removeFirst()) }
    }

    var onHandled: ((KeySender.Key) -> Void)?

    private func handle(_ key: KeySender.Key) {
        SteppedPasteboard.finish(pasteboard) // Pages handles one key after the other
        if key == .forTheMenus { return keysUntilTheMenusChange = 0 }
        defer { onHandled?(key) }
        if keysUntilTheMenusChange > 0 { keysUntilTheMenusChange -= 1 }
        if nothingSelected {
            if key == .paste { pastesWithNoCaret += 1 }
            return
        }
        if objectSelected, key == .backspace {
            keysUntilTheMenusChange = menusShowTheObjectForKeys
            nothingSelected = floats
        }
        if objectSelected {
            switch key {
            case .copy:
                copies += 1
                guard case .picture(let s) = items[selected.lowerBound], let pdf = pdfs[s] else { return }
                if secondObjectSelected { return pagesCopyOfObjectsNotInTheText([pdf], to: pasteboard) }
                pagesObjectCopy(pdf, to: pasteboard)
                return
            case .paste: return // Pages ignores a paste over an object
            case .shiftLeft, .shiftRight:
                switch shiftArrowOnAnObject {
                case .nothing: return
                case .selectsText: break
                case .leavesACaret: objectSelected = false; return caret(selected.upperBound)
                }
            default: break
            }
            objectSelected = false
        }
        switch key {
        case .paste:
            var new: [Item] = []
            if let d = pasteboard.data(forType: .pdf), let e = PDFReader.read(d)?.equation {
                new = [.picture(LaTeXWriter.latex(e)), .zeroWidthSpace]
                let rich = pasteboard.data(forType: .rtfd).flatMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }
                if rich?.string.hasPrefix(EquationClipboard.thinSpace) == true { new.insert(.text("\u{200A}"), at: 0) }
                if paragraphIsEmpty { stylesLost += 1 }
                pdfs[LaTeXWriter.latex(e)] = d
            } else if let s = pasteboard.string(forType: .string) {
                new = s.unicodeScalars.map { $0 == "\u{200B}" ? .zeroWidthSpace : $0 == "\u{200C}" ? .nonJoiner : .text(Character($0)) }
                if new == [.zeroWidthSpace, .zeroWidthSpace] { new = [.zeroWidthSpace, .markEnd] }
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
                case .zeroWidthSpace, .markEnd: return "\u{200B}"
                case .nonJoiner: return "\u{200C}"
                }
            })
            let plain = String(items[selected].compactMap { if case .text(let c) = $0 { c } else { nil } })
            var attributes: [NSAttributedString.Key: Any] = hasAShift ? [.baselineOffset: 5] : [:]
            if isRightToLeft {
                let style = NSMutableParagraphStyle()
                style.baseWritingDirection = .rightToLeft
                attributes[.paragraphStyle] = style
            }
            if let list {
                let style = NSMutableParagraphStyle()
                style.textLists = [list]
                attributes[.paragraphStyle] = style
            }
            pagesCopy(rich: (list.map { "\t\($0.marker(forItemNumber: 1))\t" } ?? "") + rich, plain: plain, pdf: pdf, to: pasteboard,
                      attributes: attributes)
        case .backspace:
            if selected.isEmpty { selected = back(selected.lowerBound)..<selected.lowerBound }
            items.removeSubrange(selected)
            caret(selected.lowerBound)
        case .shiftLeft where !selected.isEmpty && !movesStart: selected = selected.lowerBound..<selected.upperBound - 1
        case .shiftRight where !selected.isEmpty && movesStart: selected = selected.lowerBound + 1..<selected.upperBound
        case .shiftLeft:
            movesStart = true
            selected = back(selected.lowerBound)..<selected.upperBound
            // #625: with a U+200C in it, a selection next to a word of the other direction jumps over the word.
            let isInTheWord = selected.upperBound < items.count && isHebrew(items[selected.upperBound])
            while !isInTheWord, items[selected].contains(.nonJoiner), selected.lowerBound > 0,
                  isHebrew(items[selected.lowerBound - 1]) {
                selected = selected.lowerBound - 1..<selected.upperBound
            }
        case .shiftRight:
            movesStart = false
            selected = selected.lowerBound..<forth(selected.upperBound)
        case .left: caret(selected.isEmpty ? back(selected.lowerBound) : selected.lowerBound)
        case .right: caret(selected.isEmpty ? forth(selected.upperBound) : selected.upperBound)
        case .letterZ:
            items.replaceSubrange(selected, with: [.text("z")])
            caret(selected.lowerBound + 1)
        default: break
        }
    }

    /// Shift+arrow moves the start of the selection, not its end: the first one went left.
    private var movesStart = false
    private var pdfs: [String: Data] = [:]
    private func caret(_ i: Int) { selected = i..<i }
    private func isHebrew(_ item: Item) -> Bool {
        if case .text(let c) = item { ("\u{5D0}"..."\u{5EA}").contains(c) } else { false }
    }
    /// A U+200C with no U+200B before it is one step with the character before it.
    var joins = false
    private func back(_ i: Int) -> Int {
        joins && i > 1 && items[i - 1] == .nonJoiner && items[i - 2] != .zeroWidthSpace ? i - 2 : max(i - 1, 0)
    }
    private func forth(_ i: Int) -> Int {
        joins && i + 1 < items.count && items[i + 1] == .nonJoiner && items[i] != .zeroWidthSpace ? i + 2 : min(i + 1, items.count)
    }
}

private struct NoShift: BaselineShifting {
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) { ("0 pt", "0 pt") }
}

private extension KeySender.Key {
    /// A letter that the user typed during the commit.
    static let letterZ = KeySender.Key(6)
}

@MainActor
private final class Fixture {
    let pasteboard = MemoryPasteboard.make()
    let pages: SlowPages
    var host: PagesHost
    var beeps = 0
    private(set) var menus: Menus

    init(_ text: String = "ab") {
        pasteboard.clearContents()
        pasteboard.setString("OLD", forType: .string)
        pages = SlowPages(text, pasteboard: pasteboard)
        host = PagesHost(app: FakePagesApp())
        menus = Menus(pages)
        ClipboardLoan.on(pasteboard).quiet = .zero // one look is enough: no time in these tests
        setUp(host)
    }

    /// A host for a second editor over the same Pages.
    func setUp(_ host: PagesHost) {
        host.keys = pages
        let menus = Menus(pages)
        self.menus = menus
        host.selection = menus
        host.shifter = NoShift()
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.textCaret = menus
        host.pasteboard = pasteboard
        host.pauseForTheRestOfACopy = { [pasteboard] in SteppedPasteboard.finish(pasteboard) }
        host.isTrusted = { true }
        let pages = pages // not self: the wait for Pages can be longer than the test
        host.isRunning = { _ in pages.isRunning }
        host.pagesAnswers = { _ in await pages.answers() }
        host.mouse = { pages.mouse }
        host.pagesIsFront = { menus.isFront }
        host.activator = {}
        host.keysTimeout = 0.1
        host.copyTimeout = 0.1
        host.objectCopyTimeout = 0.1
        host.lateCopyTimeout = 0.3
    }

    var clipboard: String? { pasteboard.string(forType: .string) }

    /// A commit, and Pages does not handle its keys from the Cmd+V on: the result is not known.
    func commitWithNoAnswer(_ pdf: EquationPDF, _ state: SlowPages.State) async {
        pages.stateAfter = (.paste, state)
        await #expect(throws: state == .tracking ? PagesBridgeError.mouseUsed(pasted: true) : .insertNotConfirmed) {
            try await host.commit(pdf)
        }
        #expect(pages.waiting.first == .paste)
    }

    /// A close while keys of the last one wait in Pages: not one key more.
    func closeSendsNothing(_ pdf: EquationPDF?) async {
        let before = pages.sent.count
        await #expect(throws: PagesBridgeError.insertNotConfirmed) {
            if let pdf { try await host.commit(pdf) } else { try await host.removeEquation() }
        }
        #expect(pages.sent.count == before)
    }

    /// The end of the wait for Pages.
    func clipboardWait() async { await ClipboardLoan.on(pasteboard).waiting?.value }

    /// The wait asked Pages `n` more times, or is over.
    func pagesAsked(_ n: Int) async {
        let end = pages.asked + n
        while pages.asked < end, ClipboardLoan.on(pasteboard).waiting != nil {
            try? await FreeTime.sleep(for: .milliseconds(10))
        }
    }
}

@MainActor
private func pdf(_ text: String) throws -> EquationPDF {
    if let made = pdfs[text] { return made }
    let new = try PDFWriter.make(Equation(root: Slot(text: text)))
    pdfs[text] = new
    return new
}
/// Each one is made one time.
@MainActor private var pdfs: [String: EquationPDF] = [:]

private let stallsOfTheLook = [false, true].flatMap { copy in notHandled.map { (atTheCopy: copy, state: $0) } }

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
    await f.commitWithNoAnswer(try pdf("x"), state)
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
    await f.commitWithNoAnswer(try pdf("x"), state)
    await f.pagesAsked(5)
    #expect(f.clipboard == nil)
    #expect(f.pasteboard.data(forType: .pdf) != nil)
    f.pages.isRunning = false // ends the wait
    await f.clipboardWait()
}

/// Seen on screen: a double-click with no mouse-up. Pages answers "something is selected" (the
/// user's word) while its keys wait. That selection is not a sign that Pages handled the paste,
/// and the next close sends no key over it.
@MainActor
@Test func aSelectionOfTheUserIsNoSignThatThePasteWasHandled() async throws {
    let f = Fixture("ab word")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 3..<7
    await f.commitWithNoAnswer(try pdf("x"), .tracking)
    await f.closeSendsNothing(try pdf("x"))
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
    f.pages.stateAfter = (.paste, .tracking)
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
    await f.commitWithNoAnswer(try pdf("x"), .tracking)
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
    await f.commitWithNoAnswer(try pdf("x"), state)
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
    await f.commitWithNoAnswer(try pdf("x"), state)
    f.pages.state = .working
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
    #expect(f.clipboard == "OLD")
}

/// The next close comes while the first paste still waits: it sends no key before Pages has handled
/// the first ones. Pages wakes during that wait, or after it for a third close: one equation, and
/// never the old clipboard text.
@MainActor
@Test(arguments: notHandled, [true, false])
private func aCloseWhileThePasteWaitsMakesNoDuplicate(_ state: SlowPages.State, wakesDuring: Bool) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithNoAnswer(try pdf("x"), state)
    if wakesDuring {
        f.host.keysTimeout = 30 // counted in looks
        f.pages.worksAfterLooks = 5
        try await f.host.commit(pdf("y"))
    } else {
        await f.closeSendsNothing(try pdf("y"))
        #expect(f.clipboard == nil)
        f.pages.state = .working
        #expect(f.pages.text == "ab")
        #expect(f.pages.pictures == ["x"])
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
    await f.commitWithNoAnswer(try pdf("x"), state)
    await f.closeSendsNothing(nil)
    #expect(f.clipboard == nil)
    f.pages.state = .working
    #expect(f.pages.text == "ab")
    let next = PagesHost(app: FakePagesApp())
    f.setUp(next)
    f.pages.selected = 0..<0
    try await next.commit(pdf("z"))
    #expect(f.pages.pictures == ["z", "x"])
    #expect(f.clipboard == "OLD")
}
}

/// Another program writes to the clipboard when the app reads the selection with Cmd+C. That is
/// not "the selection is not our picture": the commit then put a second equation in.
@Suite(.noVisibleWindows, .noRealTime) struct ClipboardRaceTests {}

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
            FreeTime.clock.after(.milliseconds(ms)) {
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
        FreeTime.clock.after(.milliseconds(100)) {
            pages.state = .working
        }
    }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("y"), .zeroWidthSpace])
    #expect(f.pages.copies == 2) // the old equation, and the new one after the paste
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
        SteppedPasteboard.finish(pasteboard)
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
    let host = PagesHost(app: FakePagesApp(), editing: Equation(root: Slot(text: "x")), target: .selection)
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
                                                 selection: f.pages, isTrusted: true, copyTimeout: 30, pagesAnswers: { _ in true })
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
                                                              selection: f.pages, isTrusted: true, copyTimeout: 30, pagesAnswers: { _ in true }))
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
@Suite(.noVisibleWindows, .noRealTime) struct UncheckedSelectionTests {}

extension Fixture {
    /// `x` in the document, and an editor on it: edit again (Cmd+E). `after`: the text after it.
    fileprivate static func editing(_ target: PagesHost.Target, before: String = "ab", after: String,
                                    zeroWidthSpace: Bool = false) async throws -> Fixture {
        let f = Fixture(before + after)
        let i = before.count
        f.pages.put("x", try pdf("x"), at: i, zeroWidthSpace: zeroWidthSpace)
        if target == .object { f.pages.clickPicture(i) } else { f.pages.selected = i..<i + 1 }
        f.host = PagesHost(app: FakePagesApp(), editing: Equation(root: Slot(text: "x")), target: target)
        f.setUp(f.host)
        f.pages.copies = 0
        return f
    }

    /// Another app comes to the front after `n` more keys, until `pagesIsBack`.
    fileprivate func pagesLosesTheFront(afterKeys n: Int) {
        let last = pages.sent.count + n
        host.pagesIsFront = { [pages] in pages.sent.count < last }
    }

    /// Cmd+E on what is selected.
    fileprivate func open(copyTimeout: TimeInterval = 30) async throws -> PagesHost? {
        try await PagesHost.editSelection(in: .current, keys: pages, pasteboard: pasteboard, selection: menus,
                                          textCaret: menus, isTrusted: true, copyTimeout: copyTimeout,
                                          pauseForTheRest: { [pasteboard] in SteppedPasteboard.finish(pasteboard) },
                                          pagesAnswers: { _ in true })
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

/// The ways a commit stops before it sends a key.
private enum StopBeforeThePaste: CaseIterable {
    case permission, dialog, mouse, noCaret, otherApp
    var error: PagesBridgeError {
        switch self {
        case .permission: .noAccessibilityPermission
        case .dialog: .pagesShowsDialog
        case .mouse: .mouseUsed(pasted: false)
        case .noCaret: .noTextCaret
        case .otherApp: .pagesLostFront(pasted: false)
        }
    }
}

/// What is selected when Pages' equation dialog opens: its Insert replaces that.
@MainActor
private final class SelectionAtTheDialog: NativeEquationDialog {
    let pages: SlowPages
    var selected: [Range<Int>] = []
    init(_ pages: SlowPages) { self.pages = pages }
    func insert(latex: String, pid: pid_t) async throws { selected.append(pages.selected) }
    func cancel(pid: pid_t) {}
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

/// Fast Insert, the usual edit: the close gives Pages the keyboard back, and its menu items are still off
/// at the first look. The clicked equation is deleted after the look at the menus, with no Cmd+C on
/// it: that one takes Pages over a second.
@MainActor
@Test(arguments: [0, 1, 3])
func aClickedEquationNeedsNoCopyWithFastInsert(offForReads: Int) async throws {
    let f = try await Fixture.editing(.object, after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.host.keysTimeout = 30
    f.menus.offForReads = offForReads
    let before = f.pages.sent.count
    try await f.host.commit(pdf("y"))
    #expect(f.pages.sent[before...].first == .backspace)
    #expect(f.pages.copies == 2) // the look at the old U+200B, and the new equation after the paste
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// The same when text is selected after all: the look at the menus is not enough, and nothing is deleted.
@MainActor
@Test(arguments: [0, 1, 3])
func aTextSelectionIsNotTakenForTheClickedEquation(offForReads: Int) async throws {
    let f = try await Fixture.editing(.object, after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.pages.drag(0..<2)
    f.host.keysTimeout = 30
    f.menus.offForReads = offForReads
    await #expect(throws: PagesBridgeError.selectionChanged) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("x"), .zeroWidthSpace, .text("c"), .text("d")])
}

/// The first close stops before Pages comes to the front. The user clicks another picture meanwhile: the
/// next close does not delete it.
@MainActor
@Test func anotherPictureClickedAfterAStopIsNotDeleted() async throws {
    let f = try await Fixture.editing(.object, after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.click(0)
    let other = PagesHost(app: FakePagesApp())
    f.setUp(other)
    try await other.commit(pdf("z"))
    f.setUp(f.host)
    f.pages.clickPicture(4)
    f.host.selectionUnchanged = true
    f.host.isTrusted = { false }
    await #expect(throws: PagesBridgeError.noAccessibilityPermission) { try await f.host.commit(pdf("y")) }
    f.host.isTrusted = { true }
    f.pages.clickPicture(0)
    await #expect(throws: PagesBridgeError.selectionChanged) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.pictures == ["z", "x"])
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
    f.pages.click(2)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures == ["y", "x"])
}

/// Pages stalls during the look at the character after the old picture (Shift+Left, then Cmd+C). That character can be the user's: this close and the next one keep it.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection], stallsOfTheLook)
private func aStallDuringTheLookAheadKeepsTheUsersNextCharacter(
    _ target: PagesHost.Target, _ look: (atTheCopy: Bool, state: SlowPages.State)
) async throws {
    let stall = (key: look.atTheCopy ? KeySender.Key.copy : .shiftLeft, state: look.state)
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
@Test func aSelectionMadeAfterAStallIsKept() async throws {
    let f = try await Fixture.editing(.object, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [unowned f] in // the look at the mark
        guard $0 == .backspace else { return }
        f.pages.onHandled = nil
        f.pagesStalls(at: .copy, .blocked)
    }
    try await f.commitThatFails("y")
    f.pagesWakes()
    #expect(f.pages.pictures.isEmpty)
    f.pages.selected = 0..<2
    try await f.host.commit(pdf("y"))
    #expect(f.seen == "ab[y]|cd") // the mark stays, which nobody sees
}

/// A new equation at a caret, and a stop before the paste. Text that is selected at the next try is
/// not what the user wanted to replace: it stays. The same for Insert as Pages Equation.
@MainActor
@Test(arguments: StopBeforeThePaste.allCases.map { ($0, false) } + [(.permission, true), (.dialog, true), (.mouse, true)])
private func aSelectionAfterAStopBeforeThePasteIsKept(_ stop: StopBeforeThePaste, native: Bool) async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    let dialogs = FakeDialogs(), native = native ? SelectionAtTheDialog(f.pages) : nil
    f.host.dialogs = dialogs
    func close() async throws {
        if let native {
            try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: native)
        } else {
            try await f.host.commit(pdf("x"))
        }
    }
    switch stop {
    case .permission: f.host.isTrusted = { false }
    case .dialog: dialogs.shows = true
    case .mouse: f.pages.state = .tracking
    case .noCaret: f.pages.nothingSelected = true
    case .otherApp: f.host.pagesIsFront = { false }
    }
    await #expect(throws: stop.error) { try await close() }
    #expect(f.pages.sent.isEmpty)
    f.host.isTrusted = { true }
    dialogs.shows = false
    f.pages.nothingSelected = false
    f.pages.state = .working
    f.host.pagesIsFront = { true }
    f.pages.drag(0..<2)
    try await close()
    #expect(f.pages.text == "abcd")
    #expect(native.map { $0.selected == [2..<2] } ?? (f.pages.items == f.document("ab", "x", "cd")))
}

/// The usual document: the U+200B follows. The next close replaces the equation, no second one.
@MainActor
@Test(arguments: [KeySender.Key.shiftLeft, .copy])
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

/// At the end of the document, Shift+Right over the last U+200B selects the letter before it too (#187).
/// A stop there leaves both selected. The next close puts the equation after that letter.
@MainActor
@Test func aStopDuringTheLookAheadAtTheEndOfTheDocument() async throws {
    let f = try await Fixture.editing(.object, after: "", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [unowned f] in
        guard $0 == .shiftRight else { return }
        f.pages.onHandled = nil
        f.pages.selected = 1..<3
        f.pagesLosesTheFront(afterKeys: 0)
    }
    await #expect(throws: PagesBridgeError.self) { try await f.host.removeEquation() }
    #expect(f.pages.selected == 1..<3)
    f.pagesIsBack()
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == [.text("a"), .text("b"), .zeroWidthSpace, .picture("y"), .zeroWidthSpace])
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
@Suite(.noVisibleWindows, .noRealTime) struct DroppedKeysTests {}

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

    /// The app cannot tell a Cmd+V that Pages threw away from one that came late, with the caret at
    /// another place since: the close says so and changes nothing. The one after it puts the equation in.
    fileprivate func closeFindsNoEquation(_ pdf: EquationPDF?) async {
        let before = pages.items
        await #expect(throws: PagesBridgeError.equationNotFound) {
            if let pdf { try await host.commit(pdf) } else { try await host.removeEquation() }
        }
        #expect(pages.items == before)
        #expect(pages.selected.isEmpty)
    }

    fileprivate func document(_ before: String, _ equation: String?, _ after: String) -> [SlowPages.Item] {
        before.map(SlowPages.Item.text) + (equation.map { [.picture($0), .zeroWidthSpace] } ?? [])
            + after.map(SlowPages.Item.text)
    }
}

/// The first key that Pages throws away, and the text before and after the caret. At the start of
/// the text, the drop of the Cmd+V has its own test, and a drop from the Shift+Left on the picture
/// leaves the old U+200B, which nobody sees.
private let drops = (0..<10).flatMap { n in
    [("ab", "cd"), ("ab", ""), ("", "cd")].map { (key: n, before: $0.0, after: $0.1) }
}.filter { $0.before != "" || 1...7 ~= $0.key }

extension DroppedKeysTests {

/// The keys of a commit: Cmd+V (the mark), Shift+Left twice, Cmd+C, Cmd+V (the equation), Left, Shift+Left,
/// Cmd+C, Right, Right. Seen on screen: from the Cmd+V on, the next close put the equation at the start of
/// the next line; from the Shift+Left on, it put a second one there. The mark that is left goes too.
@MainActor
@Test(arguments: drops)
func theNextCloseLeavesOneEquationAtItsPlace(_ drop: (key: Int, before: String, after: String)) async throws {
    let f = Fixture(before: drop.before, after: drop.after)
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithADrop(from: drop.key, try pdf("x"))
    #expect(f.pages.itemsWithoutTheMark == f.document(drop.before, drop.key <= 4 ? nil : "x", drop.after))
    #expect(f.pages.items.contains(.markEnd) == (1...4 ~= drop.key))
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
    #expect(f.pages.pictures.isEmpty)
    #expect(f.pages.text == drop.before + drop.after)
    // The mark goes only when it is still selected.
    #expect(f.pages.items.contains(.markEnd) == [1, 2].contains(drop.key))
    #expect(f.clipboard == "OLD")
}

/// The Cmd+V is thrown away with the caret at the start of the text, where Shift+Left selects
/// nothing. Nothing is in, and the next close puts the equation in.
@MainActor
@Test func aDroppedPasteAtTheStartOfTheText() async throws {
    let f = Fixture(before: "", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithADrop(from: 0, try pdf("x"))
    #expect(f.pages.items == f.document("", nil, "cd"))
    #expect(f.clipboard == "OLD")
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("", "y", "cd"))
}
}

/// A mouse button down on the text: Pages keeps the keys and handles them after the release, and the
/// release puts the caret where the mouse is (seen on screen). So the caret can move between two of
/// our keys. The next close must not put a second equation in: it replaces the first one, or it
/// stops with a message and changes nothing.
@Suite(.noVisibleWindows, .noRealTime) struct LateKeysMovedCaretTests {}

extension Fixture {
    /// "ab|cd" and a commit of `x`. The button goes down at the Cmd+V, and the app does not see it:
    /// Pages keeps the Cmd+V. The mark is selected, so no caret comes and no other key goes out.
    fileprivate static func commitWithTheButtonDownOnTheText() async throws -> Fixture {
        let f = Fixture(before: "ab", after: "cd")
        f.pages.showsMouse = false
        f.pages.stateAfter = (.paste, .tracking)
        try await f.commitThatFails("x")
        f.pages.showsMouse = true
        #expect(f.pages.waiting == [.paste, .forTheMenus])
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
private let releases = (1...2).flatMap { keys in [2, 1, 0, 6].map { (keysBefore: keys, caret: $0) } }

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
    await f.closeSendsNothing(try pdf("y"))
    f.release(after: release.keysBefore, caretTo: release.caret)
    #expect(f.pages.items == f.document("ab", "x", "cd"))
    try await f.closeMakesNoSecondEquation()
    f.pages.isRunning = false
    await f.clipboardWait()
}

/// The release puts the caret somewhere before Pages handles any key: all of them work there.
@MainActor
@Test(arguments: [0, 1, 2, 6])
func aCaretMovedBeforeThePasteLeavesOneEquationThere(caret: Int) async throws {
    let f = try await Fixture.commitWithTheButtonDownOnTheText()
    defer { f.pasteboard.releaseGlobally() }
    f.release(after: 0, caretTo: caret)
    try await f.host.commit(pdf("y"))
    // The mark stays where the caret was, which nobody sees.
    #expect(f.pages.itemsWithoutTheMark == f.document(String("abcd".prefix(caret)), "y", String("abcd".dropFirst(caret))))
    #expect(f.clipboard == "OLD")
}
}

// MARK: What the user does during a commit

/// Pages' menus, all states as seen on screen: Edit > Copy and Insert > Line Break are both on for
/// selected text, only Line Break for a caret, only Copy for a clicked picture, none for nothing.
/// With Pages in the background all items are off.
@MainActor
final class Menus: SelectionReading, TextCaretReading {
    let pages: SlowPages
    var isFront = true
    var leavesAtTheNextRead = false
    /// A table cell is selected, and not its text: Edit > Copy is on, Insert > Line Break is off.
    var aCellIsSelected = false
    /// All items are off for so many reads more: Pages is in front, and its window is not key again yet.
    var offForReads = 0
    /// Text is selected, and the menus still show the caret of before for so many reads.
    var showsACaretForReads = 0
    init(_ pages: SlowPages) { self.pages = pages }
    func hasSelection(pid: pid_t) -> Bool? {
        if offForReads > 0 { offForReads -= 1; return false }
        if leavesAtTheNextRead { isFront = false }
        leavesAtTheNextRead = false
        if showsACaretForReads > 0, pages.state != .blocked, !pages.selected.isEmpty, !pages.objectSelected {
            showsACaretForReads -= 1
            return false
        }
        return pages.hasSelection(pid: pid).map { ($0 || pages.menusShowTheOldObject) && isFront }
    }
    nonisolated func hasTextFocus(pid: pid_t) -> Bool? {
        MainActor.assumeIsolated {
            pages.state == .blocked ? nil : isFront && offForReads == 0 && !pages.objectSelected && !pages.nothingSelected
                && !pages.menusShowTheOldObject && !aCellIsSelected
        }
    }
}

/// What the user does after a stop that left the old equation deleted.
private enum AfterTheStop: CaseIterable {
    case closesOnly, undoSelectsIt, undoAndAClickOnIt, undoLeavesTheCaretAfterIt
}

/// What each Baseline Shift step had selected.
@MainActor
private final class SpyShift: BaselineShifting {
    let pages: SlowPages
    var on: [[SlowPages.Item]] = []
    /// After each step, with its number.
    var after: ((Int) -> Void)?
    init(_ pages: SlowPages) { self.pages = pages }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
        on.append(Array(pages.items[pages.selected]))
        after?(on.count)
        return ("0 pt", "0 pt")
    }
}

extension Fixture {
    /// Letters that the user typed during the commit, and a real hold for them.
    fileprivate func typeDuringTheCommit() -> KeyboardHold {
        let hold = KeyboardHold()
        hold.keyboardApp = { getpid() }
        hold.allowedFront = nil
        hold.beep = { [unowned self] in beeps += 1 }
        hold.replay = { [unowned self] in for _ in $0 { try? pages.send(.letterZ) } }
        host.keyboardHold = hold
        return hold
    }
}

@MainActor
private func letter() throws -> CGEvent {
    try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 6, keyDown: true))
}

/// Pages in the background, or a switch while the commit looks: "Copy is off" is not "a caret".
@Suite(.noVisibleWindows, .noRealTime) struct MenusInTheBackgroundTests {}

extension MenusInTheBackgroundTests {

/// The user leaves Pages while the commit waits for the selection. The next close, with text selected
/// in Pages by then or not, keeps the text.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection, .lastInsert], [false, true])
func aSwitchDuringTheLookIsNoCaret(_ target: PagesHost.Target, userSelects: Bool) async throws {
    let f = try await Fixture.at(target)
    defer { f.pasteboard.releaseGlobally() }
    let menus = f.menus
    menus.leavesAtTheNextRead = true // Pages is in front before that read, and not after it
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("y")) }
    #expect(f.host.target == target)
    #expect(f.pages.sent.last != .paste)
    menus.isFront = true
    if userSelects { f.pages.drag(0..<2) }
    try? await f.host.commit(pdf("y"))
    #expect(f.pages.text == "abcd")
}

/// The same for a selection that the open could not read: it stays unknown.
@MainActor
@Test func aSwitchKeepsAnUnknownSelectionUnknown() async throws {
    let f = Fixture("abcd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 0..<4
    f.host.selectionUnknown = true
    let menus = f.menus
    menus.isFront = false
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: false)) { try await f.host.commit(pdf("y")) }
    menus.isFront = true
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("abcd", "y", ""))
}

/// Pages is in front, and its menus are still off: no caret, so nothing is pasted.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection, .lastInsert, .caret])
func menusThatAreOffAreNoCaret(_ target: PagesHost.Target) async throws {
    let f = try await Fixture.at(target)
    defer { f.pasteboard.releaseGlobally() }
    let menus = f.menus
    f.host.pagesIsFront = { true }
    menus.isFront = false
    let before = f.pages.sent.count
    await #expect(throws: PagesBridgeError.noTextCaret) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.sent.count == before)
    menus.isFront = true
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}
}

extension Fixture {
    /// "ab", the equation `x` (not for `.caret`), "cd", and an editor that has it as `target`.
    fileprivate static func at(_ target: PagesHost.Target, zeroWidthSpace: Bool = false) async throws -> Fixture {
        switch target {
        case .caret: return Fixture(before: "ab", after: "cd")
        case .lastInsert:
            let f = Fixture(before: "ab", after: "cd")
            try await f.host.commit(pdf("x"))
            return f
        case .object, .selection:
            let f = try await Fixture.editing(target, after: "cd", zeroWidthSpace: zeroWidthSpace)
            if zeroWidthSpace, target == .selection { f.pages.selected = 2..<4 }
            return f
        }
    }
}

/// A busy Mac: our app gets to its looks 0.9 s late each time, or not at all.
@Suite(.noVisibleWindows, .noRealTime) struct BusyMacTests {}

extension BusyMacTests {

/// Pages is fine: it handles a key in each third pause of the commit. All limits are the real ones.
@MainActor
@Test(arguments: Situation.all)
private func aCommitOnABusyMacWorks(_ s: Situation) async throws {
    let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
    defer { f.pasteboard.releaseGlobally() }
    let usual = PagesHost(app: FakePagesApp())
    f.host.keysTimeout = usual.keysTimeout
    f.host.objectCopyTimeout = usual.objectCopyTimeout
    f.host.lateCopyTimeout = usual.lateCopyTimeout
    f.pages.oneByOne = true
    try await FreeTime.$clock.withValue(LateClock { [pages = f.pages] in if $0 % 3 == 0 { pages.handleOneKey() } }) {
        try await f.host.commit(pdf("y"))
    }
    f.pages.oneByOne = false
    try f.pages.send(.letterZ) // the keys that still wait, then this one
    #expect(f.pages.items == f.document("ab", "y", "zcd"))
}

/// Pages gives no answer for 20 looks, then it works.
@MainActor
@Test func pagesThatAnswersLateOnABusyMacIsWaitedFor() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.host.keysTimeout = 8
    f.pages.state = .blocked
    try await FreeTime.$clock.withValue(LateClock { [pages = f.pages] in if $0 == 20 { pages.state = .working } }) {
        try await f.host.commit(pdf("x"))
    }
    #expect(f.pages.items == f.document("ab", "x", "cd"))
}

/// Pages does not come back: the wait ends, after its limit and a bounded late time.
@MainActor
@Test func aWaitEndsAlsoOnABusyMac() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.host.keysTimeout = 8
    f.pages.state = .blocked
    let clock = LateClock()
    await #expect(throws: PagesBridgeError.keysNotHandled) {
        try await FreeTime.$clock.withValue(clock) { try await f.host.commit(pdf("x")) }
    }
    #expect(f.pages.sent.isEmpty)
    #expect(clock.passed <= .seconds(8 + 1) + FreeTime.mostLate)
}

/// The keys of the last commit: Pages answers after 20 looks, and has handled them.
@MainActor
@Test func theKeysOfTheLastCommitAreWaitedForOnABusyMac() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    let loan = ClipboardLoan.on(f.pasteboard)
    var answers = false
    loan.sent(.paste, to: .init(isRunning: { true }, answers: { answers }))
    let handled = try await FreeTime.$clock.withValue(LateClock { if $0 == 20 { answers = true } }) {
        try await loan.waitForTheKeys(8)
    }
    #expect(handled)
}

/// Pages must answer for a while: the late time between two looks is not that while.
@MainActor
@Test func twoLateLooksAreNotAQuietPages() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    let loan = ClipboardLoan.on(f.pasteboard)
    loan.quiet = .milliseconds(500)
    var asked = 0
    loan.sent(.paste, to: .init(isRunning: { true }, answers: { asked += 1; return true }))
    _ = try await FreeTime.$clock.withValue(LateClock()) { try await loan.waitForTheKeys(8) }
    #expect(asked > 20) // 500 ms, a look each 20 ms
}

/// The waits for a Cmd+C. The answer comes in the pause after which the time is over.
@MainActor
@Test func anAnswerInTheLastPauseCounts() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    final class Busy: SelectionReading { func hasSelection(pid: pid_t) -> Bool? { nil } }
    let start = f.pasteboard.changeCount
    let clock = LateClock { [pasteboard = f.pasteboard] in
        if $0 == 1 { pagesCopy(rich: "a", plain: "a", pdf: nil, to: pasteboard) }
    }
    let answered = try await FreeTime.$clock.withValue(clock) {
        try await PagesCopy.settle(on: f.pasteboard, since: start, pid: 1, selection: Busy(), limit: 0.01)
    }
    #expect(answered)
}

/// The steps in Pages' menus wait on the thread itself.
@Test func anAccessibilityStepLooksAgainOnABusyMac() throws {
    try FreeTime.$clock.withValue(LateClock()) {
        var looks = 0
        let found = try AXElement.wait(.baselineMenu, timeout: 1) { looks += 1; return looks > 20 ? looks : nil }
        #expect(found == 21)
        // The last look comes after the last pause.
        looks = 0
        let last = try AXElement.wait(.baselineMenu, timeout: 0.01) { looks += 1; return looks > 1 ? looks : nil }
        #expect(last == 2)
        #expect(throws: PagesBridgeError.axTimeout(.baselineMenu)) {
            try AXElement.wait(.baselineMenu, timeout: 1) { () -> Int? in nil }
        }
    }
}
}

/// Clicks and drags in Pages between two keys of the commit.
@Suite(.noVisibleWindows, .noRealTime) struct MouseDuringACommitTests {}

private struct Situation: CustomTestStringConvertible {
    var target: PagesHost.Target
    var zeroWidthSpace: Bool
    var testDescription: String { "\(target)\(zeroWidthSpace ? " with U+200B" : "")" }
    static let all = [Situation(target: .caret, zeroWidthSpace: false), .init(target: .lastInsert, zeroWidthSpace: false)]
        + [PagesHost.Target.object, .selection].flatMap { t in [false, true].map { .init(target: t, zeroWidthSpace: $0) } }
}

/// The commit has no fixed pause between its keys: each step waits for what it needs. Pages handles each
/// key late here, so the menus show the state of before for a while.
@Suite(.noVisibleWindows, .noRealTime) struct NoPausesTests {}

extension NoPausesTests {

@MainActor
@Test(arguments: Situation.all, [1, 3, 30])
private func eachStepWaitsForPages(_ s: Situation, pausesForAKey: Int) async throws {
    let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
    defer { f.pasteboard.releaseGlobally() }
    f.host.keysTimeout = 8
    f.host.objectCopyTimeout = 3
    f.host.lateCopyTimeout = 10
    let spy = SpyShift(f.pages)
    f.host.shifter = spy
    f.pages.oneByOne = true
    let clock = LateClock(late: .zero) { [pages = f.pages] in if $0 % pausesForAKey == 0 { pages.handleOneKey() } }
    try await FreeTime.$clock.withValue(clock) { try await f.host.commit(pdf("y")) }
    f.pages.oneByOne = false
    try f.pages.send(.letterZ) // comes after all keys of the commit
    #expect(f.pages.items == f.document("ab", "y", "zcd"))
    let overTheOldOne = [.selection, .lastInsert].contains(s.target) // it has a shift
    #expect(spy.on == (overTheOldOne ? [[.picture("y"), .zeroWidthSpace]] : []) + [[.picture("y")]])
}

/// The one pause is after the last key, which nothing shows: before the held keys and before the editor
/// takes the keyboard. They go to Pages another way than our keys, so they could come first.
@MainActor
@Test(arguments: [false, true])
func theOnlyPauseIsAfterTheLastKey(update: Bool) async throws {
    let f = try await Fixture.at(.lastInsert)
    defer { f.pasteboard.releaseGlobally() }
    var events: [String] = []
    let before = f.pages.sent.count
    let hold = f.typeDuringTheCommit(), z = try letter()
    hold.replay = { _ in events.append("held keys") }
    hold.editorHasKeyboard = { true }
    f.host.ourAppHasKeyboard = { true }
    f.host.pause = { [pages = f.pages] in events.append("pause after \(pages.sent.count - before)") }
    if update {
        f.host.editorTakesKeyboardBack = { _ in events.append("editor"); return true }
    }
    f.pages.onHandled = { [pages = f.pages] in if pages.isTheEquation($0) { hold.take(z) } }
    try await f.host.commit(pdf("y"))
    let keys = f.pages.sent.count - before
    #expect(events == ["pause after \(keys)"] + (update ? ["editor"] : []) + ["held keys"])
}

/// The same after an empty close: its last key is a Backspace, and the next key is the user's letter.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection, .lastInsert])
func anEmptyCloseAlsoPausesAfterItsLastKey(_ target: PagesHost.Target) async throws {
    let f = try await Fixture.at(target, zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    var events: [String] = []
    let hold = f.typeDuringTheCommit(), z = try letter()
    hold.replay = { _ in events.append("held keys") }
    f.host.pause = { [pages = f.pages] in events.append("pause after \(pages.sent.last == .backspace ? "Backspace" : "?")") }
    f.pages.onHandled = { if $0 == .backspace { hold.take(z) } }
    try await f.host.removeEquation()
    #expect(events == ["pause after Backspace", "held keys"])
}

/// The rich text of selected text, with our equation when there is a picture in it, is all there is to
/// know: no wait for more. The same for our clicked picture when the menus show that no text is selected.
/// Without the menus the app waits a moment for the rest, as Pages may write in steps.
@MainActor
@Test(arguments: Situation.all, [false, true])
private func onlyAWholeAnswerIsTakenAtOnce(_ s: Situation, menusTell: Bool) async throws {
    let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
    defer { f.pasteboard.releaseGlobally() }
    var pauses = 0
    f.host.pauseForTheRestOfACopy = { pauses += 1 }
    if !menusTell { f.host.textCaret = NoTextCaretReader() }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
    #expect(pauses == (s.target == .object && !menusTell ? 1 : 0))
}

/// The dialog comes up after the look that follows the Cmd+V. The commit sees it while it waits, not
/// only when the time is over.
@MainActor
@Test(arguments: [1, 4, 6]) // the Shift+Left after the mark, the Cmd+V of the equation, the Shift+Left after it
func aDialogThatComesLateDuringThePaste(key: Int) async throws {
    let isTheMark = key == 1
    final class LateDialog: DialogReading {
        let pages: SlowPages, key: Int
        init(_ pages: SlowPages, key: Int) { (self.pages, self.key) = (pages, key) }
        func showsDialog(pid: pid_t) -> Bool? { pages.sent.count > key }
    }
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.host.dialogs = LateDialog(f.pages, key: key)
    f.host.keysTimeout = 60
    f.pages.thrownAway = key..<100 // the dialog has the keys
    let clock = LateClock(late: .zero) // no real time
    await #expect(throws: isTheMark ? PagesBridgeError.pagesShowsDialog : .pagesShowedDialogDuringInsert) {
        try await FreeTime.$clock.withValue(clock) { try await f.host.commit(pdf("x")) }
    }
    #expect(clock.passed < .seconds(30))
    #expect(f.pages.sent == [.paste, .shiftLeft, .shiftLeft, .copy] + (isTheMark ? [] : key == 4 ? [.paste] : [.paste, .left, .shiftLeft]))
}

/// The copy comes in steps, and the first one has the equation without the text around it.
@MainActor
@Test func aCopyInStepsIsReadWhenItIsWhole() async throws {
    let f = try await Fixture.at(.lastInsert)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.click(1) // "a" and what is before it: not the equation
    let x = try pdf("x").data
    let rest = { [pasteboard = f.pasteboard] in pagesCopy(rich: "a", plain: "a", pdf: nil, to: pasteboard) }
    f.pages.onHandled = { [unowned f] in
        guard $0 == .copy else { return }
        f.pages.onHandled = nil
        f.pasteboard.clearContents()
        f.pasteboard.setData(x, forType: .init("com.apple.iWork.TSPData.12"))
    }
    var pauses = 0
    f.host.pauseForTheRestOfACopy = { pauses += 1; if pauses == 1 { rest() } }
    try? await f.host.commit(pdf("y"))
    #expect(pauses > 0)
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures.contains("x"))
}
}

/// Pages' own copy, the answer to a Cmd+C of ours, has no mark (#479): a clipboard manager records it
/// when it looks in that time. So it leaves the clipboard as soon as the app has read it, not at the end
/// of the commit.
@Suite(.noVisibleWindows, .noRealTime) struct PagesCopyIsShortTests {}

extension PagesCopyIsShortTests {

/// At each key and each Baseline Shift step after a look, the user's clipboard is back. For each copy by
/// Pages there is one more write, not more, and the mark and the equation are written once.
@MainActor
@Test(arguments: Situation.all, [false, true])
private func theUsersClipboardIsBackAfterEachLook(_ s: Situation, usersCopyIsFromPages: Bool) async throws {
    let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
    defer { f.pasteboard.releaseGlobally() }
    if usersCopyIsFromPages { pagesCopy(rich: "OLD", plain: "OLD", pdf: nil, to: f.pasteboard, atOnce: true) }
    f.pages.copies = 0
    let count = f.pasteboard.changeCount
    var looked = true // no look yet: the user's clipboard is there
    var wrong: [String] = []
    f.pages.onHandled = { [unowned f] key in
        switch key {
        case .copy: looked = true
        case .paste: looked = false // our equation, until the next look
        default: if looked, f.clipboard != "OLD" { wrong.append("key \(f.pages.sent.count): \(f.clipboard ?? "nil")") }
        }
    }
    let shifts = SpyShift(f.pages)
    shifts.after = { [unowned f] in if f.clipboard != "OLD" { wrong.append("shift \($0)") } }
    f.host.shifter = shifts
    try await f.host.commit(pdf("y"))
    #expect(wrong == [])
    let overTheOldOne = [.selection, .lastInsert].contains(s.target)
    #expect(shifts.on.count == (overTheOldOne ? 2 : 1))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
    #expect(f.clipboard == "OLD")
    #expect(f.pasteboard.changeCount - count == (overTheOldOne ? 1 : 2) + 2 * f.pages.copies)
}

/// Pages clears the clipboard first and writes its copy some ms later, under the same change count. The app
/// can look at each moment of that, more than once. The empty clipboard is not a new copy of the user's:
/// it was saved, given back at the end, and the user's content was lost (#486).
@MainActor
@Test(arguments: Situation.all, 0...4)
private func aCopyInStepsNeverCountsAsTheUsers(_ s: Situation, looks: Int) async throws {
    try await SteppedPasteboard.$looks.withValue(looks) {
        let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
        defer { f.pasteboard.releaseGlobally() }
        if s.target == .object || s.target == .selection {
            let host = try #require(try await f.open())
            #expect(f.clipboard == "OLD")
            #expect(host.original == Equation(root: Slot(text: "x")))
        }
        try await f.host.commit(pdf("y"))
        #expect(f.clipboard == "OLD")
        #expect(f.pages.items == f.document("ab", "y", "cd"))
        // An empty close too.
        try await f.host.removeEquation()
        #expect(f.clipboard == "OLD")
        #expect(f.pages.items == f.document("ab", nil, "cd"))
    }
}

/// The same when a commit stops on any key: the user's content is there after it, or after the wait for
/// Pages.
@MainActor
@Test(.manyCommits, arguments: Situation.all, [1, 2, 4])
private func aCopyInStepsAndAStopKeepTheUsersClipboard(_ s: Situation, looks: Int) async throws {
    try await SteppedPasteboard.$looks.withValue(looks) {
        for n in 1... {
            let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
            defer { f.pasteboard.releaseGlobally() }
            let first = f.pages.sent.count
            var stopped = false
            f.pages.onHandled = { [pages = f.pages] _ in
                if pages.sent.count == first + n, !stopped { stopped = true; pages.mousePresses += 1 }
            }
            try? await f.host.commit(pdf("y"))
            await f.clipboardWait()
            #expect(f.clipboard == "OLD", "after key \(n)")
            guard stopped else { break } // the commit has fewer keys
        }
    }
}

/// The clipboard was empty before the commit: it is empty after it.
@MainActor
@Test(arguments: Situation.all, [0, 1, 3])
private func anEmptyClipboardStaysEmpty(_ s: Situation, looks: Int) async throws {
    try await SteppedPasteboard.$looks.withValue(looks) {
        let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
        defer { f.pasteboard.releaseGlobally() }
        f.pasteboard.clearContents()
        try await f.host.commit(pdf("y"))
        #expect(f.pages.items == f.document("ab", "y", "cd"))
        #expect((f.pasteboard.types ?? []).isEmpty)
    }
}

/// The user's own copy comes in steps too: the app keeps the clipboard when it is still empty. What is
/// there before the app writes is the user's.
@MainActor
@Test func aCopyOfTheUserThatIsNotWholeYet() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pasteboard.clearContents()
    f.host.activator = { [pasteboard = f.pasteboard] in pasteboard.setString("OLD", forType: .string) }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
    #expect(f.clipboard == "OLD")
}

/// Another program clears the clipboard during the commit, at any key: the user's content comes back.
@MainActor
@Test func aClearByAnotherProgramIsNotTheUsersCopy() async throws {
    for n in 1... {
        let f = try await Fixture.at(.lastInsert)
        defer { f.pasteboard.releaseGlobally() }
        f.host.lateCopyTimeout = 30
        let first = f.pages.sent.count
        var cleared = false
        f.pages.onHandled = { [pages = f.pages, pasteboard = f.pasteboard] key in
            if pages.sent.count == first + n, !cleared { cleared = true; pasteboard.clearContents() }
        }
        try? await f.host.commit(pdf("y"))
        #expect(f.clipboard == "OLD", "after key \(n)")
        guard cleared else { break }
    }
}

/// The loan alone. Pages' copy starts with a type that says nothing of Pages, so it looks like a new copy
/// for a moment. The change count shows later that it was Pages' all the time.
@MainActor
@Test(arguments: [false, true])
func whatPagesWroteIsNeverKept(readsIt: Bool) throws {
    let pb = Fixture().pasteboard
    defer { pb.releaseGlobally() }
    let loan = ClipboardLoan.on(pb)
    loan.borrow()
    loan.sent(.copy, to: .init(isRunning: { true }, answers: { true }))
    pb.clearContents()
    try loan.keepNewCopy()
    pb.setString("Pages", forType: .string)
    try loan.keepNewCopy()
    pb.setData(Data(), forType: pagesType)
    if readsIt {
        loan.pagesCopied()
        loan.copyIsRead()
        #expect(pb.string(forType: .string) == "OLD")
    }
    loan.keysHandled()
    loan.giveBack()
    #expect(pb.string(forType: .string) == "OLD")
    #expect(!loan.isOut)
}

/// Another program acts on Pages' copy, at any of the looks: what it writes is not the user's new copy.
@MainActor
@Test(arguments: [1, 2, 3])
func aWriteAfterALaterLookIsNotTheUsersCopy(look: Int) async throws {
    let f = try await Fixture.at(.object, zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.host.lateCopyTimeout = 30
    f.pages.copies = 0
    f.pages.onHandled = { [unowned f] in
        if $0 == .copy, f.pages.copies == look { f.pages.copies = 100; write("another program", to: f.pasteboard) }
    }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.copies > 100)
    #expect(f.pages.items == f.document("ab", "y", "cd"))
    #expect(f.clipboard == "OLD")
}

/// The user copies something between two looks: that is their clipboard from then on.
@MainActor
@Test(arguments: [KeySender.Key.backspace, .left])
func aCopyBetweenTwoLooksStays(after key: KeySender.Key) async throws {
    let f = try await Fixture.at(key == .backspace ? .object : .lastInsert)
    defer { f.pasteboard.releaseGlobally() }
    var copied = false
    f.pages.onHandled = { [unowned f] in
        if $0 == key, !copied { copied = true; write("NEW", to: f.pasteboard) }
    }
    try await f.host.commit(pdf("y"))
    #expect(copied)
    #expect(f.pages.items == f.document("ab", "y", "cd"))
    #expect(f.clipboard == "NEW")
}

/// A commit that stops before it uses the clipboard writes nothing to it.
@MainActor
@Test func aCommitThatDoesNothingLeavesTheClipboardAlone() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    let count = f.pasteboard.changeCount
    f.host.dialogs = AlwaysADialog()
    await #expect(throws: PagesBridgeError.pagesShowsDialog) { try await f.host.commit(pdf("x")) }
    #expect(f.pasteboard.changeCount == count)
    #expect(f.clipboard == "OLD")
}

/// Cmd+E on an equation: no wait for more when the copy, or for a clicked picture the menus, say all.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection], [false, true])
func theOpenDoesNotKeepPagesCopy(_ target: PagesHost.Target, menusTell: Bool) async throws {
    let f = try await Fixture.at(target)
    defer { f.pasteboard.releaseGlobally() }
    let count = f.pasteboard.changeCount
    var pauses = 0
    let host = try await PagesHost.editSelection(
        in: .current, keys: f.pages, pasteboard: f.pasteboard, selection: f.menus,
        textCaret: menusTell ? f.menus : NoTextCaretReader(), isTrusted: true, copyTimeout: 30,
        pauseForTheRest: { pauses += 1 }, pagesAnswers: { _ in true })
    #expect(host?.original == Equation(root: Slot(text: "x")))
    #expect(host?.target == target)
    #expect(pauses == (target == .object && !menusTell ? 1 : 0))
    #expect(f.pasteboard.changeCount - count == 2)
    #expect(f.clipboard == "OLD")
}
}

private struct NoTextCaretReader: TextCaretReading {
    func hasTextFocus(pid: pid_t) -> Bool? { nil }
}

@MainActor
private final class AlwaysADialog: DialogReading {
    func showsDialog(pid: pid_t) -> Bool? { true }
}

/// The delete of a clicked equation. Pages' menus can show the object for about a second after it, so
/// the commit does not wait for them: the answer to the next Cmd+C shows what Pages did.
@Suite(.noVisibleWindows, .noRealTime) struct DeleteOfTheClickedEquationTests {}

extension DeleteOfTheClickedEquationTests {

@MainActor
@Test(arguments: [1, 2, 3], [false, true])
func theCommitDoesNotWaitForTheMenusAfterTheDelete(keys: Int, fastInsert: Bool) async throws {
    for (after, zeroWidthSpace) in [("cd", true), ("cd", false), ("", true), ("", false)] {
        // With nothing after the equation only the menus tell, so there they do change.
        if keys == 3, after.isEmpty, !zeroWidthSpace { continue }
        let f = try await Fixture.editing(.object, after: after, zeroWidthSpace: zeroWidthSpace)
        defer { f.pasteboard.releaseGlobally() }
        f.host.selectionUnchanged = fastInsert
        f.pages.menusShowTheObjectForKeys = keys
        try await f.host.commit(pdf("y"))
        #expect(f.pages.items == f.document("ab", "y", after))
    }
}

/// Nothing is after the equation, or it floats, so the Cmd+C gets no answer. The menus show that, and the
/// commit does not wait for the whole time of a Cmd+C or of a key.
@MainActor
@Test(arguments: [false, true])
func withNothingToCopyTheMenusDecide(floats: Bool) async throws {
    let f = try await Fixture.editing(.object, after: "")
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.pages.floats = floats
    f.host.keysTimeout = 60
    f.host.objectCopyTimeout = 60
    let clock = LateClock(late: .zero) // no real time
    try await FreeTime.$clock.withValue(clock) {
        do { try await f.host.commit(pdf("y")) } catch PagesBridgeError.stoppedAfterTheDelete(.noTextCaret) where floats {}
    }
    #expect(f.pages.items == f.document("ab", floats ? nil : "y", ""))
    #expect(clock.passed < .seconds(2)) // the menus show it for 1 s
}

/// A floating equation: Pages has no caret after its delete. No key goes out that deletes or pastes, and
/// the message says why.
@MainActor
@Test(arguments: [0, 1, 2], [false, true])
func afterTheDeleteOfAFloatingEquationNothingIsPasted(keys: Int, fastInsert: Bool) async throws {
    let f = try await Fixture.editing(.object, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = fastInsert
    f.pages.menusShowTheObjectForKeys = keys
    f.pages.floats = true
    let before = f.pages.sent.count
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: .noTextCaret)) { try await f.host.commit(pdf("y")) }
    // The alert does not say that a click on the old equation helps: the same would happen again.
    let info = CommitAlert.make(for: PagesBridgeError.stoppedAfterTheDelete(cause: .noTextCaret), editorOpen: true,
                                next: f.host.nextClose).info
    #expect(info.contains("Pages has no insertion point in the text"))
    #expect(info.contains(Advice.clickInTheText.text))
    #expect(!info.contains("replace it"))
    #expect(f.pages.sent[before...].filter { $0 == .backspace || $0 == .paste } == [.backspace])
    #expect(f.pages.items == f.document("ab", nil, "cd"))
    // With no click the next close stops too.
    await #expect(throws: PagesBridgeError.noTextCaret) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.pastesWithNoCaret == 0)
    // As the message says: a click in the text, and a close.
    f.pages.nothingSelected = false
    f.pages.click(1)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("a", "y", "bcd"))
}

/// An empty close on a floating equation: it is gone, and that is all the user wants.
@MainActor
@Test func anEmptyCloseRemovesAFloatingEquation() async throws {
    let f = try await Fixture.editing(.object, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.floats = true
    try await f.host.removeEquation()
    #expect(f.pages.items == f.document("ab", nil, "cd"))
}

/// Esc before the empty close: nothing was deleted, so it is not done.
@MainActor
@Test func anEmptyCloseWithNothingSelectedIsNotDone() async throws {
    let f = try await Fixture.editing(.object, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.click(2)
    f.pages.nothingSelected = true
    await #expect(throws: PagesBridgeError.noTextCaret) { try await f.host.removeEquation() }
    #expect(f.pages.pictures == ["x"])
}

/// Pages throws the Backspace away: the old equation is still the selection. The menus show it, or the answer
/// to the Cmd+C. Nothing is pasted, and the next close replaces the equation.
@MainActor
@Test(arguments: [false, true])
func aLostBackspaceStopsTheCommit(remove: Bool) async throws {
    let f = try await Fixture.editing(.object, after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    let first = f.pages.sent.count, before = f.pages.items
    f.pages.thrownAway = first..<first + 1
    // Whatever text comes with the object: it is not the text after the caret.
    f.pages.onHandled = { [unowned f] in
        if $0 == .copy, f.pages.objectSelected { f.pasteboard.setString("\u{200B}", forType: .string) }
    }
    func close() async throws { if remove { try await f.host.removeEquation() } else { try await f.host.commit(pdf("y")) } }
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: .keysNotHandled)) { try await close() }
    #expect(f.pages.items == before)
    #expect(f.pages.sent[first...] == (remove ? [.backspace, .shiftRight, .copy] : [.backspace]))
    try await close()
    #expect(f.pages.items == f.document("ab", remove ? nil : "y", "cd"))
}

/// The Backspace, the Shift+Right and the Cmd+C are all lost: the menus show the object, and no key more
/// goes out.
@MainActor
@Test func aSelectedObjectInTheMenusIsNoTextAhead() async throws {
    let f = try await Fixture.editing(.object, after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    let first = f.pages.sent.count
    f.pages.thrownAway = first..<first + 3
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: .keysNotHandled)) { try await f.host.removeEquation() }
    #expect(f.pages.sent[first...] == [.backspace, .shiftRight, .copy])
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// The end of the document, where Shift+Right takes the letter before the old U+200B too (#187), and Pages
/// loses the Right. The menus still show the caret of before the Shift+Right: that is not the caret after
/// the Right, and the Backspace would delete the letter.
@MainActor
@Test(arguments: [0, 3])
func anOldCaretInTheMenusDeletesNoLetter(reads: Int) async throws {
    let f = try await Fixture.editing(.object, after: "", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    let first = f.pages.sent.count
    f.pages.thrownAway = first + 3..<first + 4
    f.pages.onHandled = { [unowned f] in
        guard $0 == .shiftRight else { return }
        f.pages.onHandled = nil
        f.pages.selected = 1..<3
    }
    // The wait for the Cmd+C does not look when the answer is there at once.
    f.menus.showsACaretForReads = reads
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: .keysNotHandled)) { try await f.host.removeEquation() }
    #expect(f.pages.sent[first...] == [.backspace, .shiftRight, .copy, .right])
    #expect(f.pages.text == "ab")
}

/// No clear answer to the Cmd+C after the delete: the commit stops and says so, and the text stays. The next
/// close puts the equation in.
@MainActor
@Test(arguments: [false, true])
func noClearAnswerAfterTheDeleteKeepsTheText(lost: Bool) async throws {
    let f = try await Fixture.editing(.object, after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.host.lateCopyTimeout = 30
    let first = f.pages.sent.count
    if lost { f.pages.thrownAway = first + 6..<first + 7 } else { f.anotherProgramWrites(PagesCopy.attempts) }
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: lost ? .noCopyAnswer : .clipboardChanged)) {
        try await f.host.commit(pdf("y"))
    }
    #expect(f.pages.text == "abcd")
    f.pages.onHandled = nil
    try await f.host.commit(pdf("y"))
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures == ["y"])
}
}

/// A Baseline Shift that Pages does not do at `step`. The text before the equation has a shift.
private struct FailingShift: BaselineShifting {
    enum Step: CaseIterable { case useDefault, picture, zeroWidthSpace }
    static let error = PagesBridgeError.axTimeout(.moreTextOptionsPopover)
    let step: Step
    init(_ step: Step) { self.step = step }
    private func at(_ s: Step) throws -> (before: String, after: String) {
        if s == step { throw Self.error }
        return ("5 pt", "0 pt")
    }
    func reset(pid: pid_t) throws -> String { try at(.useDefault).after }
    func applyFromDefault(points: Double, pid: pid_t) throws -> (before: String, after: String) { try at(.picture) }
    func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) { try at(.zeroWidthSpace) }
}

extension MouseDuringACommitTests {

/// After each key of the commit, one after the other, the user clicks or drags in the text. The
/// user's text is as it was, also after the next close; no Baseline Shift goes on it; and the commit
/// does not say that all went well. After a stop, the next close adds no second equation.
@MainActor
@Test(.manyCommits, arguments: Situation.all, [0..<0, 1..<1, 0..<2])
private func aClickAfterAnyKeyKeepsTheText(_ s: Situation, _ mouse: Range<Int>) async throws {
    for n in 1... {
        let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
        defer { f.pasteboard.releaseGlobally() }
        let spy = SpyShift(f.pages)
        f.host.shifter = spy
        let first = f.pages.sent.count
        var clicked = false
        f.pages.onHandled = { [unowned f] _ in
            guard !clicked, f.pages.sent.count == first + n else { return }
            clicked = true
            f.pages.drag(mouse)
        }
        var error: Error?
        do { try await f.host.commit(pdf("y")) } catch let e { error = e }
        guard clicked else { break } // the commit has fewer keys
        let isLastKey = f.pages.sent.count == first + n && error == nil
        #expect(error != nil || isLastKey, "key \(n)")
        #expect(f.pages.text == "abcd", "key \(n)")
        #expect(spy.on.allSatisfy { $0.allSatisfy { if case .text = $0 { false } else { true } } }, "key \(n)")
        f.pages.onHandled = nil
        let stopped = error != nil
        do { try await f.host.commit(pdf("y")); error = nil } catch let e { error = e }
        #expect(f.pages.text == "abcd", "key \(n), next close")
        let new = f.pages.pictures.filter { $0 == "y" }.count
        if stopped { #expect(error == nil ? new == 1 : new <= 1, "key \(n), next close") }
        await f.clipboardWait()
        #expect(f.clipboard == "OLD", "key \(n)")
    }
}

/// The app does not see the mouse (or it was not the mouse): what Pages answers must be enough
/// wherever a look comes between the click and the next key that deletes or formats.
@MainActor
@Test(arguments: [1, 5])
func aMovedCaretDuringTheLookDeletesNothing(to place: Int) async throws {
    let f = try await Fixture.editing(.selection, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [unowned f] in
        guard $0 == .right else { return }
        f.pages.onHandled = nil
        f.pages.selected = place..<place
    }
    await #expect(throws: PagesBridgeError.selectionChanged) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.items == [.text("a"), .text("b"), .picture("x"), .text("c"), .text("d")])
}

/// The Cmd+V is lost, or the caret is somewhere else after it: the text before the caret gets no
/// Baseline Shift, and the user hears that the equation is not there.
@MainActor
@Test(arguments: [true, false])
func noBaselineShiftGoesOnTheUsersText(lost: Bool) async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    let spy = SpyShift(f.pages)
    f.host.shifter = spy
    if lost {
        f.pages.thrownAway = 4..<5 // the mark stays selected
    } else {
        f.pages.onHandled = { [unowned f] in if f.pages.isTheEquation($0) { f.pages.selected = 2..<2 } }
    }
    await #expect(throws: lost ? PagesBridgeError.insertNotConfirmed : .equationNotFound) { try await f.host.commit(pdf("x")) }
    #expect(spy.on.isEmpty)
    #expect(f.pages.text == "abcd")
    #expect(f.pages.selected.isEmpty == !lost) // the mark is still selected: it is nothing of the user's
    // The user has read the message: the next close puts it in.
    f.pages.onHandled = nil
    if lost {
        try await f.host.commit(pdf("x"))
        #expect(f.pages.items == f.document("ab", "x", "cd"))
    }
}

/// A drag while the keys wait. The user's own selection is no sign that Pages handled the paste: no
/// Baseline Shift on it, and the old clipboard stays away.
@MainActor
@Test(arguments: [true, false])
func aDragWhileTheKeysWaitIsNotOurSelection(showsMouse: Bool) async throws {
    let f = Fixture("word")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.showsMouse = showsMouse
    f.pages.stateAfter = (.paste, .tracking)
    f.pages.onBlocked = { [unowned f] in f.pages.stateAfter = (.shiftLeft, .tracking); f.pages.onBlocked = { f.pages.selected = 0..<4 } }
    let spy = SpyShift(f.pages)
    f.host.shifter = spy
    try await f.commitThatFails("x")
    f.pages.showsMouse = true
    #expect(spy.on.isEmpty)
    await f.pagesAsked(3)
    #expect(f.clipboard == nil)
    f.pages.state = .working
    #expect(!f.pages.text.contains("OLD"))
    #expect(f.pages.pictures == ["x"])
}

/// A click between the two Baseline Shift steps.
@MainActor
@Test func aClickBetweenTheTwoShifts() async throws {
    let f = try await Fixture.editing(.selection, before: "word", after: "", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.drag(4..<6)
    let spy = SpyShift(f.pages)
    f.host.shifter = spy
    spy.after = { [unowned f] in if $0 == 1 { f.pages.click(2) } }
    await #expect(throws: PagesBridgeError.insertedButNotFinished(stage: .baseline, cause: .mouseUsed(pasted: true))) {
        try await f.host.commit(pdf("x"))
    }
    #expect(spy.on == [[.picture("x"), .zeroWidthSpace]])
    #expect(f.pages.text == "word")
    // The equation is in and the caret is not after it: no second one without a word.
    await #expect(throws: PagesBridgeError.equationNotFound) { try await f.host.commit(pdf("x")) }
    #expect(f.pages.pictures == ["x"])
    // As the message says: the user clicks the equation and closes again.
    f.pages.clickPicture(4)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("word", "y", ""))
}

/// The last steps: the shift is set, and the caret goes after the equation. A click there leaves the
/// equation finished, and the caret at another place: no second one without a word.
@MainActor
@Test func aClickAfterTheLastShiftMakesNoSecondEquation() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [unowned f] in
        if $0 == .right, f.pages.sent.filter({ $0 == .shiftLeft }).count == 3 { f.pages.click(1) }
    }
    await #expect(throws: PagesBridgeError.insertedButNotFinished(stage: .lastStep, cause: .mouseUsed(pasted: true))) {
        try await f.host.commit(pdf("x"))
    }
    f.pages.onHandled = nil
    await f.closeFindsNoEquation(try pdf("x"))
    #expect(f.pages.pictures == ["x"])
}

/// Pages stalls at the Right after the shift: the equation is still selected, so the commit does not
/// say that it is done.
@MainActor
@Test(arguments: notHandled)
private func aStallAfterTheLastShiftIsNotASuccess(_ state: SlowPages.State) async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.showsMouse = false
    f.pages.onHandled = { [unowned f] _ in
        if f.pages.sent.filter({ $0 == .shiftLeft }).count == 3 { f.pagesStalls(at: .right, state) }
    }
    await #expect(throws: PagesBridgeError.insertedButNotFinished(stage: .lastStep, cause: .insertNotConfirmed)) {
        try await f.host.commit(pdf("x"))
    }
    #expect(f.pages.waiting == [.right])
    f.pages.onHandled = nil
    f.pagesWakes()
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// The Baseline Shift fails: the equation is in, not finished. The user clicks at another place and
/// closes again: the app says that it does not find the equation, and adds no second one.
@MainActor
@Test(arguments: FailingShift.Step.allCases)
private func aFailedShiftAndAClickMakeNoSecondEquation(_ step: FailingShift.Step) async throws {
    // Use Default is only for a paste over something with a shift: the old equation.
    let f = step == .useDefault ? try await Fixture.at(.lastInsert) : Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.host.shifter = FailingShift(step)
    await #expect(throws: PagesBridgeError.insertedButNotFinished(
        stage: step == .zeroWidthSpace ? .zeroWidthSpaceShift : .baseline, cause: FailingShift.error)) {
        try await f.host.commit(pdf("x"))
    }
    f.host.shifter = NoShift()
    f.pages.click(1)
    await f.closeFindsNoEquation(try pdf("y"))
    // As the message says: the user clicks the equation and closes again.
    f.pages.clickPicture(2)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// The same with no click: the next close replaces the equation.
@MainActor
@Test(arguments: FailingShift.Step.allCases)
private func theNextCloseAfterAFailedShiftReplacesTheEquation(_ step: FailingShift.Step) async throws {
    // Use Default is only for a paste over something with a shift: the old equation.
    let f = step == .useDefault ? try await Fixture.at(.lastInsert) : Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.host.shifter = FailingShift(step)
    try await f.commitThatFails("x")
    f.host.shifter = NoShift()
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// A press in the text just before Pages gets the key `n`: Pages keeps the key, and no other key
/// follows. A press just before a Cmd+V or a Backspace cannot be seen in time.
@MainActor
@Test func aPressStopsTheKeysAfterIt() async throws {
    let f = try await Fixture.at(.lastInsert)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.stateAfter = (.shiftLeft, .tracking)
    let before = f.pages.sent.count
    await #expect(throws: PagesBridgeError.mouseUsed(pasted: false)) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.sent.count == before + 1)
    f.release(after: 0, caretTo: 1)
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures == ["x"])
}

/// Fast Insert: Cmd+S, then a click in the editor to go on. That press does not reach Pages, so it is
/// not counted, and the button that is down does not stop the Update. The same for a click that starts
/// the commit (the close button) when macOS tells its end late.
@MainActor
@Test func aPressInTheEditorDoesNotStopTheCommit() async throws {
    let f = try await Fixture.at(.lastInsert)
    defer { f.pasteboard.releaseGlobally() }
    let before = f.pages.sent.count
    f.host.mouse = { [pages = f.pages] in MouseState(presses: 7, isDown: pages.sent.count > before) }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// The button goes down while the commit waits for Pages. Its release moves the caret, and only presses
/// are counted: no key goes out before it is up.
@MainActor
@Test func aPressDuringTheFirstWaitIsWaitedFor() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.host.keysTimeout = 30
    var looks = 0, keysWhileDown = 0
    f.host.mouse = { [pages = f.pages] in
        looks += 1
        let isDown = (2...30).contains(looks) // up at the first look, then the press
        if isDown { keysWhileDown += pages.sent.count }
        return MouseState(presses: looks > 1 ? 1 : 0, isDown: isDown)
    }
    try await f.host.commit(pdf("x"))
    #expect(looks > 30)
    #expect(keysWhileDown == 0)
    #expect(f.pages.items == f.document("ab", "x", "cd"))
}

/// Where a press goes. The Dock and the Notification Center have clear windows over the whole screen.
@MainActor
@Test func onlyPressesInOurWindowsDoNotCount() {
    let me: pid_t = 1, pages: pid_t = 2, dock: pid_t = 3
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let editor = MousePresses.Window(pid: me, frame: CGRect(x: 100, y: 100, width: 500, height: 300))
    let document = MousePresses.Window(pid: pages, frame: CGRect(x: 0, y: 50, width: 900, height: 700))
    let pagesPanel = MousePresses.Window(pid: pages, frame: CGRect(x: 100, y: 100, width: 50, height: 50))
    let overlay = MousePresses.Window(pid: dock, frame: screen)
    let presses = MousePresses()
    _ = presses.tapStarted()
    func counts(_ x: Double, _ y: Double, _ windows: [MousePresses.Window], time: UInt64 = 1_000) -> Bool {
        let before = presses.seen(isDown: true)
        presses.press(at: CGPoint(x: x, y: y), time: time, start: 1_000, windows: windows, me: me, pages: [pages])
        return presses.seen(isDown: true) != before
    }
    #expect(!counts(200, 200, [overlay, editor, document]))
    #expect(counts(700, 200, [overlay, editor, document])) // next to the editor, in Pages
    #expect(counts(200, 200, [overlay, document, editor])) // Pages is above the editor
    #expect(counts(120, 120, [pagesPanel, editor, document]))
    #expect(counts(200, 10, [overlay, editor, document])) // the menu bar
    #expect(counts(200, 200, [])) // no list
    #expect(!counts(700, 200, [document], time: 999)) // the click that started the commit
    #expect(counts(700, 200, [document], time: 0)) // no time on the event
}

/// With no tap, or when macOS turned it off, a button that is down counts as one press.
@Test func withNoTapTheButtonStateCounts() {
    let presses = MousePresses()
    #expect([false, true, true, false, true].map { presses.seen(isDown: $0) } == [0, 1, 1, 1, 2])
    #expect(presses.seen(isDown: false) == 2)
    let tap = presses.tapStarted()
    #expect(presses.seen(isDown: true) == 2) // the tap tells where the press went
    #expect(presses.seen(isDown: false) == 2)
    presses.tapEnded(tap)
    #expect(presses.seen(isDown: true) == 3)
}

/// The app looks at the mouse only while it works in Pages, also when that stops.
@MainActor
@Test(arguments: [false, true])
func theMouseIsWatchedOnlyDuringACommit(fails: Bool) async throws {
    let input = FakeInput()
    try await LiveSystem.$testInput.withValue(input) {
        let f = try await Fixture.at(.object)
        defer { f.pasteboard.releaseGlobally() }
        let dialogs = FakeDialogs()
        f.host.dialogs = dialogs
        dialogs.shows = fails
        input.mouseWatches = []
        var watched: [[Bool]] = []
        f.host.activator = { watched.append(input.mouseWatches) }
        try? await f.host.commit(pdf("y"))
        try? await f.host.removeEquation()
        try? await f.host.insertNativeEquation(Equation(root: Slot(text: "y")), dialog: SelectionAtTheDialog(f.pages))
        #expect(watched == [[true], [true, false, true], [true, false, true, false, true]])
        #expect(input.mouseWatches == [true, false, true, false, true, false])
    }
}

/// A click after the first press of a Baseline Shift step: no other press goes out. The same when it
/// comes in the wait before the first one.
@MainActor
@Test(arguments: [0, 1, 2])
func aClickDuringABaselineStepStopsIt(after done: Int) throws {
    let input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        let mouse = NoClickSince()
        var pressed = 0
        if done == 0 { input.mouseState.presses += 1 }
        let press = {
            pressed += 1
            if pressed == done { input.mouseState.presses += 1 }
        }
        #expect(throws: PagesBridgeError.mouseUsed(pasted: true)) { try mouse.run([press, press, press]) }
        #expect(pressed == done)
    }
}

/// The button is down when the commit starts: it waits, and sends nothing.
@MainActor
@Test func aButtonThatIsDownStopsTheCommitBeforeItsFirstKey() async throws {
    let f = try await Fixture.at(.selection)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.state = .tracking
    let before = f.pages.sent.count
    await #expect(throws: PagesBridgeError.mouseUsed(pasted: false)) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.sent.count == before)
    // The user lets the button go while the next close waits.
    f.host.keysTimeout = 30
    f.pages.worksAfterLooks = 3
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// Pages gives no answer, and the user clicks because nothing happens: the click is not the reason (#665). A click
/// right at the start is.
@MainActor
@Test(arguments: [true, false])
func aClickAfterALongWaitIsNotTheReason(late: Bool) async throws {
    final class NoAnswer: SelectionReading { func hasSelection(pid: pid_t) -> Bool? { nil } }
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.host.selection = NoAnswer()
    f.host.selectionUnknown = true
    f.host.lateCopyTimeout = 30
    // Each look asks for the mouse two times, and the next look is 20 ms later: 300 is about 3 s.
    var looks = 0
    f.host.mouse = {
        looks += 1
        return MouseState(presses: looks > (late ? 300 : 4) ? 1 : 0)
    }
    await #expect(throws: late ? PagesBridgeError.noCopyAnswer : .mouseUsed(pasted: false)) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.pictures.isEmpty)
    #expect(looks > (late ? 300 : 4), "the click came, not the end of the wait")
}

/// After an Update the user clicks the new equation: an object. What Shift+arrow does then is not
/// known; the close replaces the equation, and takes no letter of the user's.
@MainActor
@Test(arguments: SlowPages.ShiftArrowOnAnObject.allCases, [false, true])
private func aClickOnTheUpdatedEquationReplacesIt(_ shiftArrow: SlowPages.ShiftArrowOnAnObject, remove: Bool) async throws {
    let f = try await Fixture.at(.lastInsert)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.shiftArrowOnAnObject = shiftArrow
    f.pages.clickPicture(2)
    if remove { try await f.host.removeEquation() } else { try await f.host.commit(pdf("y")) }
    #expect(f.pages.items == f.document("ab", remove ? nil : "y", "cd"))
}

/// Opened from a text selection, then clicked, or the other way round: still the same equation.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection])
func theEquationCanBeClickedOrSelected(_ target: PagesHost.Target) async throws {
    let f = try await Fixture.at(target, zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    if target == .selection { f.pages.clickPicture(2) } else { f.pages.drag(2..<4) }
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// An equation alone in the document, with no U+200B: Shift+arrow selects nothing on both sides. That
/// is not a busy Pages.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection], [false, true])
func anEquationAloneInTheDocument(_ target: PagesHost.Target, remove: Bool) async throws {
    let f = try await Fixture.editing(target, before: "", after: "")
    defer { f.pasteboard.releaseGlobally() }
    if remove { try await f.host.removeEquation() } else { try await f.host.commit(pdf("y")) }
    #expect(f.pages.items == f.document("", remove ? nil : "y", ""))
}

/// The user pressed Esc in Pages: a paste would make a floating object. The equation that was selected
/// is still there.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection, .lastInsert, .caret])
func withNothingSelectedNothingGoesIn(_ target: PagesHost.Target) async throws {
    let f = try await Fixture.at(target)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.click(2)
    f.pages.nothingSelected = true
    let before = f.pages.sent.count
    await #expect(throws: PagesBridgeError.noTextCaret) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.sent.count == before)
}

/// The user's caret in place of the selection is seen at once, not after `keysTimeout`.
@MainActor
@Test func aCaretIsSeenAtOnce() async throws {
    let f = try await Fixture.editing(.selection, after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.click(0)
    f.host.keysTimeout = 100_000
    try await f.host.commit(pdf("y"))
    #expect(f.pages.pictures == ["y", "x"])
}

/// A stop after the delete: the old equation is gone, the new one is not in. The message offers Edit >
/// Undo in Pages and a new close. A user who does one or both has one equation, the new one.
@MainActor
@Test(arguments: AfterTheStop.allCases)
private func undoAndACloseGiveOneEquation(_ user: AfterTheStop) async throws {
    let f = try await Fixture.at(.object, zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    let before = f.pages.items
    f.pages.onHandled = { [unowned f] in
        guard $0 == .backspace, f.pages.pictures.isEmpty else { return }
        f.pages.onHandled = nil
        f.host.dialogs = { let d = FakeDialogs(); d.shows = true; return d }()
    }
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: .pagesShowsDialog)) { try await f.host.commit(pdf("y")) }
    f.host.dialogs = FakeDialogs()
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures.isEmpty)
    if user != .closesOnly { f.pages.items = before } // Edit > Undo in Pages
    switch user {
    case .closesOnly: break
    case .undoSelectsIt: f.pages.drag(2..<4)
    case .undoAndAClickOnIt: f.pages.clickPicture(2)
    case .undoLeavesTheCaretAfterIt: f.pages.selected = 4..<4
    }
    try await f.host.commit(pdf("y"))
    #expect(f.seen == "ab[y]|cd") // with no Undo the old U+200B can stay
}

/// The same for a close with an empty equation: the old one that is back goes away again.
@MainActor
@Test func undoAndAnEmptyCloseRemoveTheEquation() async throws {
    let f = try await Fixture.at(.object)
    defer { f.pasteboard.releaseGlobally() }
    let before = f.pages.items
    f.pages.onHandled = { [unowned f] in
        guard $0 == .backspace else { return }
        f.pages.onHandled = nil
        f.pagesStalls(at: .copy, .blocked)
    }
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: .noCopyAnswer)) { try await f.host.removeEquation() }
    f.pagesWakes()
    f.pages.items = before
    f.pages.clickPicture(2)
    try await f.host.removeEquation()
    #expect(f.pages.items == f.document("ab", nil, "cd"))
}

/// A stop after the first Backspace never says that nothing was changed.
@MainActor
@Test func aStopAfterTheDeleteSaysSo() async throws {
    let f = try await Fixture.at(.object)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.onHandled = { [unowned f] in
        guard $0 == .backspace else { return }
        f.pages.onHandled = nil
        f.pagesStalls(at: .copy, .blocked)
    }
    await #expect(throws: PagesBridgeError.stoppedAfterTheDelete(cause: .noCopyAnswer)) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.pictures.isEmpty)
}

/// Each stop between the delete of a clicked equation and the paste of the new one: the message says how the old
/// one comes back, and the new one is still in the editor. The user does that, and closes again.
@MainActor
@Test(arguments: [false, true])
func theOldEquationComesBackAsTheMessageSays(zeroWidthSpace: Bool) async throws {
    var stops = 0
    for n in 1... {
        let f = try await Fixture.at(.object, zeroWidthSpace: zeroWidthSpace)
        defer { f.pasteboard.releaseGlobally() }
        let before = f.pages.items, first = f.pages.sent.count
        f.pagesLosesTheFront(afterKeys: n)
        var error: Error?
        do { try await f.host.commit(pdf("y")) } catch let e { error = e }
        let sent = f.pages.sent[first...]
        guard sent.contains(.backspace) else { continue }
        if sent.filter({ $0 == .paste }).count == 2 { break } // the equation is on its way
        stops += 1
        #expect(error as? PagesBridgeError == .stoppedAfterTheDelete(cause: .pagesLostFront(pasted: false)), "key \(n)")
        let info = CommitAlert.make(for: try #require(error), editorOpen: true, next: f.host.nextClose).info
        #expect(info.contains("choose Edit > Undo there until it is back"))
        #expect(info.contains("The equation is still in the editor."))
        #expect(info.contains(Advice.clickItIfItIsThere.text))
        #expect(f.pages.text == "abcd" && f.pages.pictures.isEmpty, "key \(n)")
        f.pages.items = before // Edit > Undo, for the mark and for the delete
        f.pagesIsBack()
        f.pages.clickPicture(2)
        try await f.host.commit(pdf("y"))
        #expect(f.pages.items == f.document("ab", "y", "cd"), "key \(n)")
    }
    #expect(stops > 5)
}
}

/// #476: each message is true. The test reads the text of the alert and does what it says.
@Suite(.noVisibleWindows, .noRealTime) struct WhatTheMessageSaysTests {}

/// A stop of a commit, at each of its keys.
private enum Stop: CaseIterable {
    case otherApp, mouse, dialog, stall, lostKeys, lostKey, clipboard, noCaret, noPermission, otherSelection, secondObject, shift

    /// The keys at which it can stop a commit: some are there from the start, or are no stop.
    var keys: Range<Int> {
        switch self {
        case .noCaret, .noPermission, .otherSelection, .secondObject: 0..<1
        case .shift: 0..<FailingShift.Step.allCases.count
        default: 0..<Int.max
        }
    }

    /// The references that its messages can have.
    var references: Set<String> {
        switch self {
        case .otherApp: ["MTR-305", "MTR-306", "MTR-403"]
        case .mouse: ["MTR-308", "MTR-403"]
        case .dialog: ["MTR-204", "MTR-402"]
        case .stall: ["MTR-301", "MTR-302", "MTR-401", "MTR-403"]
        case .lostKeys: ["MTR-301", "MTR-302", "MTR-401", "MTR-403"] // the Cmd+V too: the equation is not in
        case .lostKey: ["MTR-301", "MTR-302", "MTR-401", "MTR-403", "MTR-404"]
        case .clipboard: ["MTR-307", "MTR-401"]
        case .noCaret: ["MTR-206"]
        case .noPermission: ["MTR-101"]
        case .otherSelection, .secondObject: ["MTR-303"]
        case .shift: ["MTR-403"]
        }
    }
}

/// A sentence of the alert, and what it promises.
private enum Advice: CaseIterable {
    case clickTheOldOne, clickTheOneThatIsIn, clickItIfItIsThere
    case clickInTheText, clickInTheTextIfItIsNotThere, closeTwoTimesIfItIsNotThere

    var text: String {
        switch self {
        case .clickTheOldOne: "In Pages, click the old equation, then close the editor to replace it."
        case .clickTheOneThatIsIn: "In Pages, click the equation, then close the editor to replace it."
        case .clickItIfItIsThere: "If the equation is in the document, click it there, then close the editor to replace it."
        case .clickInTheText: "In Pages, click in the text where it goes, then close the editor to put it in."
        case .clickInTheTextIfItIsNotThere: "If it is not there, click in the text where it goes, then close the editor to put it in."
        case .closeTwoTimesIfItIsNotThere:
            "If it is not there, click in the text where it goes, then close the editor two times: the first close looks for the equation again (MTR-404), the second one puts it in."
        }
    }
    var replaces: Bool { [.clickTheOldOne, .clickTheOneThatIsIn, .clickItIfItIsThere].contains(self) }
}

extension Fixture {
    /// A commit of `y` that stops at its key `n`, and all is well again after it. nil: it did not stop.
    fileprivate func commitWithAStop(_ stop: Stop, at n: Int) async throws -> CommitAlert? {
        let first = pages.sent.count
        func atTheKey(_ act: @escaping () -> Void) {
            if n == 0 { return act() }
            pages.onHandled = { [unowned self] _ in
                guard pages.sent.count == first + n else { return }
                pages.onHandled = nil
                act()
            }
        }
        let dialogs = FakeDialogs()
        host.dialogs = dialogs
        host.lateCopyTimeout = stop == .stall ? 0.1 : 30 // else the wait ends when Pages is seen to be idle
        switch stop {
        case .otherApp: pagesLosesTheFront(afterKeys: n)
        case .mouse: atTheKey { [pages] in if pages.sent.count > first { pages.click(1) } }
        case .dialog: atTheKey { dialogs.shows = true }
        case .stall: atTheKey { [pages] in pages.state = .blocked }
        case .lostKeys: pages.thrownAway = first + n..<Int.max
        case .lostKey: pages.thrownAway = first + n..<first + n + 1
        case .clipboard: atTheKey { [unowned self] in anotherProgramWrites(100) }
        case .noCaret: pages.click(1); pages.nothingSelected = true
        case .noPermission: host.isTrusted = { false }
        case .otherSelection: pages.drag(0..<1)
        case .secondObject: if !pages.pictures.isEmpty { pages.clickPicture(2); pages.secondObjectSelected = true }
        case .shift: host.shifter = FailingShift(FailingShift.Step.allCases[n])
        }
        var error: Error?
        do { try await host.commit(pdf("y")) } catch let e { error = e }
        let next = host.nextClose
        pages.onHandled = nil
        pages.thrownAway = 0..<0
        pages.nothingSelected = false
        pages.secondObjectSelected = false
        dialogs.shows = false
        host.isTrusted = { true }
        host.shifter = NoShift()
        host.keysTimeout = 30
        pagesIsBack()
        pagesWakes()
        await pagesAsked(1) // the user needs a moment for the next close
        return error.map { CommitAlert.make(for: $0, editorOpen: true, next: next) }
    }
}

@MainActor
private final class NotConfirmed: NativeEquationDialog {
    func insert(latex: String, pid: pid_t) async throws { throw PagesBridgeError.insertNotConfirmed }
    func cancel(pid: pid_t) {}
}

extension WhatTheMessageSaysTests {

@MainActor
@Test(.manyCommits, arguments: Stop.allCases, [PagesHost.Target.caret, .object, .selection, .lastInsert])
private func whatTheMessageSaysIsWhatTheNextCloseDoes(_ stop: Stop, _ target: PagesHost.Target) async throws {
    let usual = try await Fixture.at(target, zeroWidthSpace: true)
    defer { usual.pasteboard.releaseGlobally() }
    let first = usual.pages.sent.count
    try await usual.host.commit(pdf("y"))
    var references: Set<String> = []
    for n in (0..<usual.pages.sent.count - first).clamped(to: stop.keys) {
        var left: [Advice]?
        repeat { // one time for each advice
            let f = try await Fixture.at(target, zeroWidthSpace: true)
            defer { f.pasteboard.releaseGlobally() }
            guard let alert = try await f.commitWithAStop(stop, at: n) else { break }
            let place: Comment = "\(stop) at key \(n), \(target): \(alert.info)"
            references.insert(String(try #require(alert.info.firstMatch(of: /Error (MTR-\d+)/)).1))
            let given = Advice.allCases.filter { alert.info.contains($0.text) }
            // After the paste "the equation" is the new one, before it the one to replace.
            let equation = alert.message == "The equation could not be put into the document." ? "x" : "y"
            // The document as it is has an advice.
            let isIn = f.pages.pictures.contains(equation)
            let oldOneStays = alert.info.contains("The old equation stays in the document")
            #expect(given.contains { $0.replaces } || !isIn || oldOneStays, place)
            #expect(given.contains { !$0.replaces } || isIn, place)
            #expect(f.pages.text == "abcd", place)
            left = left ?? given
            guard let advice = left?.popLast() else { break }
            let before = f.pages.items
            if advice.replaces {
                guard isIn || advice != .clickItIfItIsThere else { continue }
                f.pages.clickPicture(try #require(before.firstIndex(of: .picture(equation)), place))
                try await f.host.commit(pdf("z"))
                #expect(f.pages.items.filter { $0 != .zeroWidthSpace }
                        == before.map { $0 == .picture(equation) ? .picture("z") : $0 }.filter { $0 != .zeroWidthSpace }, place)
            } else {
                guard !isIn || advice == .clickInTheText else { continue }
                f.pages.click(1)
                if advice == .closeTwoTimesIfItIsNotThere {
                    await f.closeFindsNoEquation(try pdf("z"))
                    let second = CommitAlert.make(for: PagesBridgeError.equationNotFound, editorOpen: true, next: f.host.nextClose)
                    #expect(second.info.contains(Advice.clickInTheTextIfItIsNotThere.text), place)
                }
                try await f.host.commit(pdf("z"))
                let isSeen: (SlowPages.Item) -> Bool = { $0 != .zeroWidthSpace && $0 != .markEnd }
                #expect(f.pages.items.filter(isSeen) == [before[0], .picture("z")] + before.dropFirst().filter(isSeen), place)
            }
        } while left?.isEmpty == false
    }
    #expect(references.isSubset(of: stop.references), "\(references)")
    // With no equation that was opened, no selection is a wrong one.
    #expect(!references.isEmpty || [.otherSelection, .secondObject].contains(stop) && [.caret, .lastInsert].contains(target))
}

/// Pages quit, and runs again when the user closes the next time: a new Pages, where the app knows nothing of
/// the old equation.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection, .lastInsert])
func theMessageAfterPagesQuit(_ target: PagesHost.Target) async throws {
    let f = try await Fixture.at(target, zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    let old = f.host.app, new = try #require(NSWorkspace.shared.runningApplications.first { $0 != .current })
    f.host.findPages = { nil }
    f.host.isRunning = { $0 != old }
    await #expect(throws: PagesBridgeError.pagesNotRunning) { try await f.host.commit(pdf("y")) }
    let info = CommitAlert.make(for: PagesBridgeError.pagesNotRunning, editorOpen: true, next: f.host.nextClose).info
    #expect(info.contains(Advice.clickInTheText.text))
    #expect(!info.contains("replace"))
    f.host.findPages = { new }
    f.pages.click(1)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.pictures == ["y", "x"])
}

/// An empty equation, and the editor is gone: no message says to close it (MTR-404 did). It says that the
/// equation was not taken out, and how to do it.
@MainActor
@Test func theMessageAfterAnEmptyCloseThatFailed() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithADrop(from: 4, try pdf("x"))
    f.pages.click(1)
    await f.closeFindsNoEquation(nil)
    for e: PagesBridgeError in [.equationNotFound, .selectionChanged, .pagesShowsDialog, .insertNotConfirmed, .noTextCaret] {
        let alert = CommitAlert.make(for: e, editorOpen: false, next: f.host.nextClose, emptied: true)
        #expect(alert.message == "The equation could not be taken out of the document.")
        #expect(alert.info.contains("If the equation is still in the document, click it there and press Delete."))
        #expect(!alert.info.localizedCaseInsensitiveContains("close the editor"))
        #expect(!alert.info.contains("Cmd+E"))
    }
}

/// Insert as Pages Equation, and Pages does not say if it did it. The app cannot replace a Pages equation: a
/// close with the equation would put in a second one, and an empty close changes nothing.
@MainActor
@Test func theMessageWhenAPagesEquationIsNotConfirmed() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    let dialog = NotConfirmed()
    await #expect(throws: PagesBridgeError.insertNotConfirmed) {
        try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: dialog)
    }
    let info = CommitAlert.make(for: PagesBridgeError.insertNotConfirmed, editorOpen: true, next: f.host.nextClose).info
    #expect(info.contains("If the equation is in the document, empty the editor and close it. " + Advice.clickInTheTextIfItIsNotThere.text))
    try await f.host.removeEquation()
    #expect(f.pages.items == f.document("ab", nil, "cd"))
    f.pages.click(1)
    try await f.host.commit(pdf("x"))
    #expect(f.pages.items == f.document("a", "x", "bcd"))
}
}

/// The letters that the user typed during a commit that fails.
@Suite(.noVisibleWindows, .noRealTime) struct HeldKeysAfterAFailureTests {}

extension HeldKeysAfterAFailureTests {

/// The user's text is selected and the close refuses: the letter does not replace it.
@MainActor
@Test func heldLettersNeverReplaceTheUsersSelection() async throws {
    let f = try await Fixture.at(.selection)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.drag(0..<2)
    let hold = f.typeDuringTheCommit(), z = try letter()
    f.pages.onHandled = { if $0 == .copy { hold.take(z) } }
    await #expect(throws: PagesBridgeError.selectionChanged) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.text == "abcd")
    #expect(f.beeps == 1)
}

/// Pages stalls at our first Shift+Left (after an Update, the caret in the user's text), or at the one
/// after the paste: handled late, they select the user's letters or the new equation.
@MainActor
@Test(arguments: [PagesHost.Target.lastInsert, .caret], notHandled)
private func heldLettersDoNotGoOverALateSelection(_ target: PagesHost.Target, _ state: SlowPages.State) async throws {
    let f = try await Fixture.at(target)
    defer { f.pasteboard.releaseGlobally() }
    if target == .lastInsert { f.pages.click(2) }
    let hold = f.typeDuringTheCommit(), z = try letter()
    if target == .lastInsert {
        f.pagesStalls(at: .shiftLeft, state)
    } else {
        f.pages.onHandled = { [unowned f] in if f.pages.isTheEquation($0) { f.pagesStalls(at: .shiftLeft, state) } }
    }
    f.pages.onBlocked = { hold.take(z) }
    try await f.commitThatFails("x")
    f.pagesWakes()
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures == ["x"])
    #expect(f.beeps == 1)
}

/// A failure with a caret that is seen, and nothing in the document yet: the letters go in there.
@MainActor
@Test func heldLettersGoInAtAKnownCaret() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    let hold = f.typeDuringTheCommit()
    let dialogs = FakeDialogs()
    dialogs.shows = true
    f.host.dialogs = dialogs
    f.host.activator = { [z = try letter()] in hold.take(z) }
    await #expect(throws: PagesBridgeError.pagesShowsDialog) { try await f.host.commit(pdf("x")) }
    #expect(f.pages.text == "abzcd")
    #expect(f.beeps == 0)
}

/// The equation is in, not finished. A letter after it would hide it from the next close.
@MainActor
@Test func heldLettersDoNotHideAnUnfinishedEquation() async throws {
    struct NoShiftAtAll: BaselineShifting {
        func apply(points: Double, pid: pid_t) throws -> (before: String, after: String) {
            throw PagesBridgeError.axTimeout(.moreTextOptionsPopover)
        }
    }
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    let hold = f.typeDuringTheCommit(), z = try letter()
    f.pages.onHandled = { [pages = f.pages] in if pages.isTheEquation($0) { hold.take(z) } }
    f.host.shifter = NoShiftAtAll()
    try await f.commitThatFails("x")
    #expect(f.pages.items == f.document("ab", "x", "cd"))
    #expect(f.beeps == 1)
    f.host.shifter = NoShift()
    f.pages.onHandled = nil
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "y", "cd"))
}

/// The commit worked, and the user selects text before the letters go in: they do not replace it.
@MainActor
@Test func heldLettersAfterACommitThatWorkedDoNotReplaceASelection() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    let hold = f.typeDuringTheCommit(), z = try letter()
    var rights = 0
    f.pages.onHandled = { [unowned f] in
        if f.pages.isTheEquation($0) { hold.take(z) }
        if $0 == .right { rights += 1 }
        if rights == 2 { f.pages.drag(0..<2) } // after the last key
    }
    try await f.host.commit(pdf("x"))
    #expect(f.pages.items == f.document("ab", "x", "cd"))
    #expect(f.beeps == 1)
}

/// After a commit that worked they go in, in order.
@MainActor
@Test func heldLettersGoInAfterACommitThatWorked() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    let hold = f.typeDuringTheCommit(), z = try letter()
    f.pages.onHandled = { [pages = f.pages] in if pages.isTheEquation($0) { hold.take(z) } }
    try await f.host.commit(pdf("x"))
    #expect(f.pages.items == f.document("ab", "x", "zcd"))
}
}

/// The user's clipboard comes back, whatever happens.
@Suite(.noVisibleWindows, .noRealTime) struct ClipboardComesBackTests {}

extension ClipboardComesBackTests {

/// A click that waits behind our keys: Pages never shows our selection.
@MainActor
@Test(arguments: notHandled)
private func aClickQueuedBehindThePaste(_ state: SlowPages.State) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithNoAnswer(try pdf("x"), state)
    f.pages.state = .working
    f.pages.click(0)
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
    #expect(f.pages.pictures == ["x"])
}

/// The user goes to another app after the first Shift+Left. Pages' menus are off there.
@MainActor
@Test func aSwitchAfterTheFirstShiftLeft() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    let menus = f.menus
    f.pages.onHandled = { [pages = f.pages] in if $0 == .shiftLeft, !pages.pictures.isEmpty { menus.isFront = false } }
    await #expect(throws: PagesBridgeError.pagesLostFront(pasted: true)) { try await f.host.commit(pdf("x")) }
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// Our app quits while the paste waits: it waits for Pages, or gives the clipboard back after its
/// time.
@MainActor
@Test(arguments: [true, false])
func aQuitWhileThePasteWaits(pagesWakes: Bool) async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithNoAnswer(try pdf("x"), .blocked)
    let loan = ClipboardLoan.on(f.pasteboard)
    #expect(loan.isOut)
    if pagesWakes { f.pages.worksAfterLooks = 2 }
    await ClipboardAtQuit.giveBack([loan], within: pagesWakes ? .seconds(60) : .zero)
    #expect(f.clipboard == "OLD")
    #expect(!loan.isOut)
    #expect(f.pages.pictures == (pagesWakes ? ["x"] : []))
}

/// A new commit starts before the wait has run for the first time: the wait that it cancels gives
/// nothing back.
@MainActor
@Test func aCancelledWaitGivesNothingBack() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    let loan = ClipboardLoan.on(f.pasteboard)
    loan.borrow()
    write("equation", to: f.pasteboard)
    loan.wroteEquation()
    var runs = true
    loan.sent(.paste, to: .init(isRunning: { runs }, answers: { false }))
    loan.giveBack()
    let wait = try #require(loan.waiting)
    loan.borrow()
    runs = false // Pages quits: a wait that still counts would end now
    await wait.value
    #expect(f.clipboard == "equation")
    #expect(loan.isOut)
    loan.giveBack()
    #expect(f.clipboard == "OLD")
}

/// The user copies in another app while Pages is stuck on our Cmd+C. That copy stays, also when Pages'
/// answer comes over it.
@MainActor
@Test(arguments: [false, true])
func aNewCopyWhilePagesIsStuckOnOurs(pagesAnswers: Bool) async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pagesStalls(at: .copy, .blocked)
    if pagesAnswers { f.host.lateCopyTimeout = 30 }
    f.pages.onBlocked = { [unowned f] in
        write("NEW", to: f.pasteboard)
        guard pagesAnswers else { return }
        // After the app's next looks at the clipboard.
        Task { @MainActor in
            while f.pages.reads < 3 { await Task.yield(); _ = f.pages.reads }
            f.pages.state = .working
        }
        f.pages.reads = 0
    }
    if pagesAnswers { try await f.host.commit(pdf("y")) } else { try await f.commitThatFails("y") }
    #expect(f.clipboard == "NEW")
    f.pages.state = .working
    await f.clipboardWait()
    #expect(f.clipboard == "NEW")
}

/// The user copies in the moment before our equation goes on the clipboard.
@MainActor
@Test func aNewCopyJustBeforeOurWriteStays() async throws {
    final class CopyAtTheLastLook: DialogReading {
        let pasteboard: NSPasteboard
        var looks = 0
        init(_ pasteboard: NSPasteboard) { self.pasteboard = pasteboard }
        func showsDialog(pid: pid_t) -> Bool? {
            looks += 1
            if looks == 2 { write("NEW", to: pasteboard) } // the last step before the write
            return false
        }
    }
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    f.host.dialogs = CopyAtTheLastLook(f.pasteboard)
    try await f.host.commit(pdf("x"))
    #expect(f.pages.pictures == ["x"])
    #expect(f.clipboard == "NEW")
}

/// The commit gave up on a Cmd+C, and the user's clipboard is back. The late answer does not stay
/// over it.
@MainActor
@Test func aLateCopyAnswerDoesNotStay() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pagesStalls(at: .copy, .blocked)
    await #expect(throws: PagesBridgeError.noCopyAnswer) { try await f.host.commit(pdf("y")) }
    #expect(f.clipboard == "OLD")
    f.pagesWakes()
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// A clipboard manager writes our equation again, with a type of its own: not a copy of the user's.
@MainActor
@Test func ourEquationWrittenAgainIsNotANewCopy() async throws {
    let f = Fixture()
    defer { f.pasteboard.releaseGlobally() }
    await f.commitWithNoAnswer(try pdf("x"), .tracking)
    PasteboardSnapshot(f.pasteboard).restore(to: f.pasteboard)
    f.pasteboard.addTypes([.init("com.example.manager")], owner: nil)
    f.pages.state = .working
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
}

/// Cmd+E with a selection, and Pages answers the Cmd+C too late: the selection is not known, and the
/// close does not replace it. The late answer does not stay on the clipboard.
@MainActor
@Test func aLateAnswerAtTheOpenIsNotOnlyACaret() async throws {
    let f = try await Fixture.afterAnUpdate()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.selected = 0..<2
    f.pages.stateAfter = (.copy, .blocked)
    let pages = f.pages
    let host = try #require(try await PagesHost.editSelection(
        in: .current, keys: f.pages, pasteboard: f.pasteboard, selection: f.pages, isTrusted: true, copyTimeout: 0.1,
        pagesAnswers: { _ in await pages.answers() }))
    #expect(host.selectionUnknown)
    f.pages.state = .working
    await f.clipboardWait()
    #expect(f.clipboard == "OLD")
    f.setUp(host)
    try await host.commit(pdf("y"))
    #expect(f.pages.text == "ab")
    #expect(f.pages.pictures == ["y", "x"])
}
}

/// The mark that goes in before the equation (#554), and what a stop leaves of it.
@Suite(.noVisibleWindows, .noRealTime) struct MarkTests {}

extension MarkTests {

/// In a paragraph with no character Pages takes the style from the paste, "Default" and Helvetica 12. The
/// equation never goes into one: not a new one, and not in the place of one that was alone in its line.
@MainActor
@Test(arguments: [("", ""), ("a\n", ""), ("", "\nb"), ("a\n", "\nb")], [nil, PagesHost.Target.object, .selection, .lastInsert])
func theParagraphKeepsItsStyle(_ line: (before: String, after: String), _ target: PagesHost.Target?) async throws {
    for zeroWidthSpace in target == nil || target == .lastInsert ? [true] : [true, false] {
        let f: Fixture
        if let target, target != .lastInsert {
            f = try await Fixture.editing(target, before: line.before, after: line.after, zeroWidthSpace: zeroWidthSpace)
        } else {
            f = Fixture(before: line.before, after: line.after)
            if target == .lastInsert { try await f.host.commit(pdf("x")) }
        }
        defer { f.pasteboard.releaseGlobally() }
        try await f.host.commit(pdf("y"))
        #expect(f.pages.items == f.document(line.before, "y", line.after))
        #expect(f.pages.stylesLost == 0)
        #expect(f.clipboard == "OLD")
    }
}

/// #555: an equation alone in the document, with no U+200B. After the delete there was nothing to copy, and
/// the commit waited 3 s for an answer that cannot come. With the mark there is always something.
@MainActor
@Test func anEditOfAnEquationAloneWaitsForNoAnswer() async throws {
    let f = try await Fixture.editing(.object, before: "", after: "")
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.host.keysTimeout = 60
    f.host.objectCopyTimeout = 60
    let clock = LateClock(late: .zero) // no real time
    try await FreeTime.$clock.withValue(clock) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.items == f.document("", "y", ""))
    #expect(clock.passed < .milliseconds(300), "\(clock.passed)")
}

/// The text before the caret has a shift (#149): Use Default goes on the mark, so the equation and its U+200B
/// get none. One look at the mark tells it; with no shift there is no such step.
@MainActor
@Test(arguments: [false, true])
func aShiftOfTheTextBeforeGoesFromTheMark(hasAShift: Bool) async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.hasAShift = hasAShift
    let spy = SpyShift(f.pages)
    spy.after = { [pages = f.pages] _ in pages.hasAShift = false }
    f.host.shifter = spy
    try await f.host.commit(pdf("x"))
    #expect(f.pages.items == f.document("ab", "x", "cd"))
    #expect(spy.on == (hasAShift ? [[.zeroWidthSpace, .markEnd]] : []) + [[.picture("x")]])
}

/// Pages throws the Cmd+V of the mark away, and takes the next keys. The U+200B before the caret is the one of
/// another equation: it is not the mark, and nothing goes over it.
@MainActor
@Test func theZeroWidthSpaceOfAnotherEquationIsNotTheMark() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    try await f.host.commit(pdf("x"))
    f.host = PagesHost(app: FakePagesApp())
    f.setUp(f.host)
    let first = f.pages.sent.count
    f.pages.thrownAway = first..<first + 1
    await #expect(throws: PagesBridgeError.keysNotHandled) { try await f.host.commit(pdf("y")) }
    #expect(f.pages.items == f.document("ab", "x", "cd"))
    #expect(f.pages.selected == 4..<4)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("ab", "x", "") + f.document("", "y", "cd"))
}

/// The commit fails with the mark selected, and Pages still takes keys: the mark goes out at once.
@MainActor
@Test func aFailureBeforeThePasteTakesTheMarkOut() async throws {
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.hasAShift = true
    f.host.shifter = FailingShift(.useDefault)
    await #expect(throws: FailingShift.error) { try await f.host.commit(pdf("x")) }
    #expect(f.pages.items == f.document("ab", nil, "cd"))
    #expect(f.pages.selected == 2..<2)
    #expect(f.clipboard == "OLD")
}

/// Pages loses the front, or its keys, from each key on. The next close, with no click in between, leaves one
/// equation at the same place. Nothing of the mark stays when it was selected or directly before the caret.
@MainActor
@Test(.manyCommits, arguments: Situation.all, [false, true])
private func theNextCloseWithNoClick(_ s: Situation, keysAreLost: Bool) async throws {
    for n in 0... {
        let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
        defer { f.pasteboard.releaseGlobally() }
        f.host.lateCopyTimeout = 30
        let first = f.pages.sent.count
        if keysAreLost { f.pages.thrownAway = first + n..<Int.max } else { f.pagesLosesTheFront(afterKeys: n) }
        try? await f.host.commit(pdf("y"))
        let keys = f.pages.sent.count - first
        #expect(f.pages.text == "abcd", "key \(n)")
        // Up to the paste, an edit of selected text deletes nothing.
        if s.target == .selection || s.target == .lastInsert { #expect(f.pages.pictures.count == 1, "key \(n)") }
        let stopped = f.line
        f.pages.thrownAway = 0..<0
        f.pagesIsBack()
        await f.pagesAsked(1)
        var error = try await f.close("z")
        // Pages lost the paste over the mark and the old U+200B: the same three as after an equation. One message.
        let isThree = stopped == "ab<.~.>cd" && error == .equationNotFound
        if isThree { error = try await f.close("z") }
        #expect(error == nil, "key \(n): \(f.line) after \(stopped)")
        if s.target == .selection, !s.zeroWidthSpace {
            // The look at what follows a picture with no U+200B can move the caret away from it: it stays then.
            #expect(f.pages.text == "abcd" && f.pages.pictures.contains("z"), "key \(n)")
            #expect(!f.pages.items.contains(.markEnd), "key \(n)")
        } else {
            // Not each key of the look after a delete came: the caret can be after the character that follows.
            let isOver = s.target == .object && ["ab.~c|d", "ab.~<c>d", "ab.<~c>d"].contains(stopped)
            #expect(f.seen == (isOver ? "abc[z]|d" : "ab[z]|cd"), "key \(n): \(f.line) after \(stopped)")
            #expect(!f.line.contains("~") || isOver || isThree || stopped.contains("~.") || stopped.contains("~<"), "key \(n): \(f.line) after \(stopped)")
        }
        #expect(f.clipboard == "OLD", "key \(n)")
        if keys < n { break } // the commit has fewer keys
    }
}

/// Two stops, then a double-click on the equation in a cell: it selects the U+200B of the equation and the mark of the
/// first stop. That is not "the mark is still selected, so the equation is not in".
@MainActor
@Test(.manyCommits, arguments: 5...12)
func aDoubleClickAfterTwoStopsAddsNoEquation(_ n: Int) async throws {
    let f = try await Fixture.stoppedAtTheMark("", "")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.click(0)
    f.pagesLosesTheFront(afterKeys: n)
    _ = try await f.close("x")
    f.pagesIsBack()
    guard let i = f.pages.items.firstIndex(of: .picture("x")) else { return } // the stop was before the paste
    f.pages.drag(i + 1..<f.pages.items.count)
    let place = f.line
    #expect(try await f.close("y") == .equationNotFound, "\(place) -> \(f.line)")
    #expect(f.pages.pictures == ["x"], "\(place) -> \(f.line)")
}

/// In a list item, macOS puts the label into the rich text of each copy: a tab, the marker, a tab. Only a real
/// label goes: the user's text can look the same.
@MainActor
@Test func onlyTheLabelOfAListItemIsNotText() {
    func without(_ text: String, _ format: String, selected: Int? = nil, rtf: String = "{\\listtext") -> String {
        let style = NSMutableParagraphStyle()
        style.textLists = [NSTextList(markerFormat: .init(format), options: 0)]
        return PagesHost.Copied.withoutLabel(.init(string: text, attributes: [.paragraphStyle: style]), of: Data(rtf.utf8),
                                             characters: selected).string
    }
    let equation = "\u{FFFC}\u{200B}", mark = "\u{200B}\u{200B}"
    // The user's selection: the marker of the list.
    for (format, marker) in [("{disc}", "\u{2022}"), ("{decimal}.", "1."), ("{decimal}.", "12."), ("{upper-alpha}.", "C."),
                             ("{upper-roman}.", "XIV."), ("{hyphen}", "\u{2043}"), ("", "")] {
        #expect(without("\t\(marker)\t" + equation, format) == equation, "\(format)")
        // The label, then text of the user that looks like one.
        #expect(without("\t\(marker)\ta\tb\t" + equation, format) == "a\tb\t" + equation, "\(format)")
        // A reader of rich text that leaves the label out.
        #expect(without("\tb\t" + equation, format) == "\tb\t" + equation, "\(format)")
    }
    // The app's own selection: more characters than it selected, so there is a label, of any form.
    #expect(without("\t1.1.\t" + mark, "{decimal}.", selected: 2) == mark)
    #expect(without("\t\t" + mark, "{disc}", selected: 2) == mark)
    #expect(without("\t\t", "{disc}", selected: 2) == "\t\t")
    #expect(without("\t1.\t" + mark, "{decimal}.", rtf: "") == "\t1.\t" + mark, "not a list in the RTF")
}

/// Seen on screen: `a`, a tab, `b`, a tab and the equation, selected from the first tab, in a list item. Pages
/// puts its own label before it, and Cmd+E says that there is more than the equation.
@MainActor
@Test func textInAListThatLooksLikeALabelIsText() async throws {
    let f = Fixture(before: "a\tb\t", after: "")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.list = NSTextList(markerFormat: .disc, options: 0)
    try await f.host.commit(pdf("x"))
    #expect(f.pages.items == f.document("a\tb\t", "x", ""))
    let before = f.pages.items
    f.pages.drag(1..<6)
    await #expect(throws: PagesBridgeError.selectionNotOnlyEquation) { _ = try await f.open() }
    #expect(f.pages.items == before)
    // The equation alone opens, and a close replaces it.
    f.pages.drag(4..<6)
    f.host = try #require(try await f.open())
    f.setUp(f.host)
    try await f.host.commit(pdf("y"))
    #expect(f.pages.items == f.document("a\tb\t", "y", ""))
}
}

/// A stop, then something that the user does, then the next close. In a line: `|` the caret, `<>` the selection,
/// `.` a U+200B, `~` the second U+200B of a mark, `'` a U+200C, `[x]` an equation.
@Suite(.noVisibleWindows, .noRealTime) struct AfterAStopTests {}

extension Fixture {
    fileprivate var line: String {
        let s = pages.selected
        var out = ""
        for (i, item) in pages.items.enumerated() {
            if i == s.upperBound, !s.isEmpty { out += ">" }
            if i == s.lowerBound { out += s.isEmpty ? "|" : "<" }
            switch item {
            case .text(let c): out.append(c)
            case .picture(let p): out += "[\(p)]"
            case .zeroWidthSpace: out += "."
            case .markEnd: out += "~"
            case .nonJoiner: out += "'"
            }
        }
        if s.upperBound == pages.items.count { out += s.isEmpty ? "|" : ">" }
        return out
    }

    /// What the user sees: `line` with no invisible character.
    fileprivate var seen: String { line.filter { $0 != "." && $0 != "~" } }

    /// `nil`: a close with an empty equation.
    fileprivate func close(_ text: String?) async throws -> PagesBridgeError? {
        do {
            if let text { try await host.commit(pdf(text)) } else { try await host.removeEquation() }
            return nil
        } catch let e as PagesBridgeError { return e }
    }

    /// `ab|cd`, and a stop with the mark in: another app is in front. `ab<.~>cd`.
    fileprivate static func stoppedAtTheMark(_ before: String = "ab", _ after: String = "cd") async throws -> Fixture {
        let f = Fixture(before: before, after: after)
        f.pagesLosesTheFront(afterKeys: 4)
        #expect(try await f.close("x") == .pagesLostFront(pasted: false))
        #expect(f.line == before + "<.~>" + after)
        f.pagesIsBack()
        return f
    }
}

/// Another program writes to the clipboard directly before Pages gets the key number `n`.
@MainActor
private final class WriteBefore: KeySending {
    let pages: SlowPages, n: Int
    init(_ pages: SlowPages, _ n: Int) { (self.pages, self.n) = (pages, n) }
    func send(_ key: KeySender.Key) throws {
        if key != .forTheMenus, pages.sent.count == n { write("NEW", to: pages.pasteboard) }
        try pages.send(key)
    }
}

extension AfterAStopTests {

/// The equation goes where the caret is. The mark goes out only when it is directly before the caret, or still
/// selected: a search for it put the equation into another line, or into a word.
@MainActor
@Test(arguments: [("", "ab[x].|cd"), (".~|", "ab[x].|cd"), (".~z|", "ab.~z[x].|cd"), (".~c|", "ab.~c[x].|d"),
                  (".~zz zz|", "ab.~zz zz[x].|cd"), (".~\n|", "ab.~\n[x].|cd"), (".~\nz|", "ab.~\nz[x].|cd"),
                  ("|", "ab[x].|.~cd"), ("a|", "a[x].|b.~cd"), ("|ab", "[x].|ab.~cd"), ("cd|", "ab.~cd[x].|")])
func theEquationGoesWhereTheUserPutsTheCaret(_ caret: (place: String, result: String)) async throws {
    let f = try await Fixture.stoppedAtTheMark()
    defer { f.pasteboard.releaseGlobally() }
    switch caret.place {
    case "": break // the mark is still selected
    case "|": f.pages.click(2)
    case "a|": f.pages.click(1)
    case "|ab": f.pages.click(0)
    case "cd|": f.pages.click(6)
    case ".~c|": f.pages.click(5)
    default: // typed after the mark
        f.pages.click(4)
        for c in caret.place.dropFirst(2).dropLast() { f.pages.type(c) }
    }
    #expect(try await f.close("x") == nil)
    #expect(f.line == caret.result)
}

/// The same after the delete of a clicked equation, with the character after the mark selected too: the place is
/// before that character, but not when the user has put the caret after it, or typed.
@MainActor
@Test(arguments: [("nothing", "ab[y].|cd"), ("click", "ab.~c[y].|d"), ("Right and z", "ab.~cz[y].|d")])
func theAppsOwnRightDoesNotMoveThePlace(_ user: (does: String, result: String)) async throws {
    let f = try await Fixture.editing(.object, before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pagesLosesTheFront(afterKeys: 8)
    #expect(try await f.close("y") != nil)
    #expect(f.line == "ab<.~c>d")
    f.pagesIsBack()
    switch user.does {
    case "nothing": break
    case "click": f.pages.click(5)
    default: try f.pages.send(.right); f.pages.type("z")
    }
    #expect(try await f.close("y") == nil)
    #expect(f.line == user.result)
}

/// #603: another equation is directly before or after the one that the user selected as text.
@MainActor
@Test(arguments: [("", "[q].", "cd", 1), ("", "[q]", "", 1), ("[p]", "", "cd", 1), ("[p]", "", "", 1), ("[p]", "[q]", "", 1),
                  ("", "[q].", "", 2), ("", "[x]", "cd", 1)])
func anEquationNextToTheOldOne(_ before: String, _ after: String, _ end: String, _ length: Int) async throws {
    let f = try await Fixture.editing(.selection, before: "ab", after: end, zeroWidthSpace: length == 2)
    defer { f.pasteboard.releaseGlobally() }
    if !after.isEmpty { f.pages.put(String(after.dropFirst().first!), try pdf(String(after.dropFirst().first!)), at: 2 + length, zeroWidthSpace: after.hasSuffix(".")) }
    if !before.isEmpty { f.pages.put("p", try pdf("p"), at: 2, zeroWidthSpace: false) }
    let i = before.isEmpty ? 2 : 3
    f.pages.selected = i..<i + length
    f.host = try #require(try await f.open())
    f.setUp(f.host)
    if after == "[x]" { // two equal ones: no guess, and nothing changes
        #expect(try await f.close("y") == .selectionChanged)
        #expect(f.line == "ab[x][x]|cd")
        return
    }
    #expect(try await f.close("y") == nil)
    #expect(f.line == "ab" + before + "[y].|" + after + end)
}

/// #592: the close finds something else selected, and says that the old equation stays (MTR-303). The user clicks the
/// old equation, or selects it as text, and closes again: it is replaced. Each close said that Pages has no
/// insertion point. A click in the text puts the new one in there.
@MainActor
@Test(arguments: [PagesHost.Target.object, .selection], ["click", "selection", "text"])
func aClickOnTheOldEquationAfterAWrongSelection(_ target: PagesHost.Target, then: String) async throws {
    let f = try await Fixture.at(target, zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.drag(0..<1)
    #expect(try await f.close("y") == .selectionChanged)
    let info = CommitAlert.make(for: PagesBridgeError.selectionChanged, editorOpen: true, next: f.host.nextClose).info
    #expect(info.contains(Advice.clickItIfItIsThere.text) && info.contains(Advice.clickInTheTextIfItIsNotThere.text))
    switch then {
    case "click": f.pages.clickPicture(2)
    case "selection": f.pages.drag(2..<4)
    default: f.pages.click(6)
    }
    #expect(try await f.close("y") == nil)
    #expect(f.line == (then == "text" ? "ab[x].cd[y].|" : "ab[y].|cd"))
}

/// The user clicks another equation instead: that one stays, and Pages has no insertion point.
@MainActor
@Test func aClickOnAnotherEquationReplacesNothing() async throws {
    let f = try await Fixture.at(.object, zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.click(6)
    let host = f.host
    f.host = PagesHost(app: FakePagesApp())
    f.setUp(f.host)
    try await f.host.commit(pdf("z"))
    f.host = host
    f.pages.drag(0..<1)
    #expect(try await f.close("y") == .selectionChanged)
    f.pages.clickPicture(6)
    #expect(try await f.close("y") == .noTextCaret)
    #expect(f.pages.pictures == ["x", "z"])
}

/// A selection that starts with the mark, or has it in it, is the user's: it stays.
@MainActor
@Test(arguments: [(0, 7, ".~hello[x].|"), (0, 3, ".~h[x].|ello"), (3, 7, ".~hello[x].|")])
func aSelectionWithTheMarkInItIsTheUsers(_ s: (from: Int, to: Int, result: String)) async throws {
    let f = try await Fixture.stoppedAtTheMark("", "hello")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.drag(s.from..<s.to)
    #expect(try await f.close("x") == nil)
    #expect(f.line == s.result)
}

/// The label of the next item of a list is no character in Pages: it moves no place.
@MainActor
@Test(arguments: ["\ncdef", "c\ndef", "\n"])
func aStopInAListItem(_ after: String) async throws {
    for place in ["selected", "before the mark", "after the mark"] {
        let f = try await Fixture.stoppedAtTheMark("hello", after)
        defer { f.pasteboard.releaseGlobally() }
        f.pages.list = NSTextList(markerFormat: .disc, options: 0)
        if place != "selected" { f.pages.click(place == "before the mark" ? 5 : 7) }
        #expect(try await f.close("x") == nil)
        #expect(f.line == "hello[x].|" + (place == "before the mark" ? ".~" : "") + after)
    }
}

/// A mark that stayed in the text changes nothing next to it: a new equation, an edit of an equation before or
/// after it, clicked or selected with it, and an empty close.
@MainActor
@Test(arguments: [(false, false), (false, true), (true, false), (true, true)], [PagesHost.Target.object, .selection])
func aMarkThatStayedChangesNothing(_ mark: (isBefore: Bool, remove: Bool), _ target: PagesHost.Target) async throws {
    let (isBefore, remove) = mark
    let f = try await Fixture.editing(target, before: "ab", after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.items.insert(contentsOf: [.zeroWidthSpace, .markEnd], at: isBefore ? 2 : 4)
    // The user cannot see that the selection has the mark in it.
    if target == .object { f.pages.clickPicture(isBefore ? 4 : 2) } else { f.pages.drag(2..<6) }
    f.host = try #require(try await f.open())
    f.setUp(f.host)
    if remove { try await f.host.removeEquation() } else { try await f.host.commit(pdf("y")) }
    #expect(f.seen == (remove ? "ab|cd" : "ab[y]|cd"))
    let next = PagesHost(app: FakePagesApp())
    f.setUp(next)
    try await next.commit(pdf("z"))
    #expect(f.seen == (remove ? "ab[z]|cd" : "ab[y][z]|cd"))
}

/// The Cmd+V of the equation waits in Pages while a mouse button is down, and the release puts the caret at another
/// place: the equation goes in there, and the mark is still where the caret was. The close there does not put a
/// second one in without a word.
@MainActor
@Test(arguments: [false, true])
func theMarkIsNoProofThatTheEquationIsNotIn(remove: Bool) async throws {
    let f = try await Fixture.commitWithTheButtonDownOnTheText()
    defer { f.pasteboard.releaseGlobally() }
    f.release(after: 0, caretTo: 0)
    f.pages.click(6)
    #expect(f.line == "[x].ab.~|cd")
    let info = CommitAlert.make(for: PagesBridgeError.insertNotConfirmed, editorOpen: true, next: f.host.nextClose).info
    #expect(info.contains(Advice.closeTwoTimesIfItIsNotThere.text))
    await f.closeFindsNoEquation(remove ? nil : try pdf("x"))
}

/// The Right after a look at the mark is lost, and the menus still show an old caret: that is no caret after
/// the Right, and no letter goes.
@MainActor
@Test(.manyCommits, arguments: [0, 5], [false, true])
func anOldCaretDeletesNoLetterForTheMark(reads: Int, atTheNextClose: Bool) async throws {
    let f = atTheNextClose ? try await Fixture.stoppedAtTheMark() : Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    if atTheNextClose { f.pages.click(4) } else { (f.pages.hasAShift, f.host.shifter) = (true, FailingShift(.useDefault)) }
    let first = f.pages.sent.count
    for n in 0... { // each Right of the close
        let g = atTheNextClose ? try await Fixture.stoppedAtTheMark() : f
        defer { if atTheNextClose { g.pasteboard.releaseGlobally() } }
        if atTheNextClose { g.pages.click(4) }
        g.pages.thrownAway = first + n..<first + n + 1
        g.pages.onHandled = { [unowned g] in if $0 == .copy { g.menus.showsACaretForReads = reads } }
        _ = try await g.close("x")
        #expect(g.pages.text == "abcd", "key \(n)")
        if g.pages.sent.count <= first + n || !atTheNextClose { break }
    }
}

/// The same for the empty close, which deletes the old equation from the caret after it.
@MainActor
@Test(.manyCommits, arguments: [PagesHost.Target.selection, .lastInsert], [false, true])
func anOldCaretDeletesNoLetterAtAnEmptyClose(_ target: PagesHost.Target, zeroWidthSpace: Bool) async throws {
    for n in 0... {
        let f = try await Fixture.at(target, zeroWidthSpace: zeroWidthSpace)
        defer { f.pasteboard.releaseGlobally() }
        let first = f.pages.sent.count
        f.pages.thrownAway = first + n..<first + n + 1
        f.pages.onHandled = { [unowned f] in if $0 == .copy { f.menus.showsACaretForReads = 5 } }
        try? await f.host.removeEquation()
        #expect(f.pages.text == "abcd", "key \(n)")
        if f.pages.sent.count <= first + n { break }
    }
}

/// Pages throws the Cmd+V of the equation away while the menus still show the caret of before. The next closes
/// know what was there, and there is one equation at the end.
@MainActor
@Test(arguments: [(PagesHost.Target.caret, 4), (.selection, 1), (.lastInsert, 3)], [0, 5])
func aLostPasteBehindAnOldCaret(_ start: (target: PagesHost.Target, key: Int), reads: Int) async throws {
    let f = try await Fixture.at(start.target, zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    let first = f.pages.sent.count
    f.pages.thrownAway = first + start.key..<first + start.key + 1
    f.pages.onHandled = { [unowned f] in if $0 == .copy { f.menus.showsACaretForReads = reads } }
    #expect(try await f.close("y") != nil)
    f.pages.onHandled = nil
    f.menus.showsACaretForReads = 0
    if try await f.close("y") != nil { #expect(try await f.close("y") == nil) }
    #expect(f.line == "ab[y].|cd")
}

/// Pages shows a caret after the Right that leaves the user's selection, and then the selection again: the
/// equation does not go over it.
@MainActor
@Test func aSelectionThatComesBackIsNotReplaced() async throws {
    final class Back: SelectionReading {
        let pages: SlowPages
        var carets = 1
        init(_ pages: SlowPages) { self.pages = pages }
        func hasSelection(pid: pid_t) -> Bool? {
            if pages.sent.isEmpty { return true }
            carets -= 1
            return carets < 0
        }
    }
    let f = Fixture(before: "ab", after: "cd")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.drag(0..<2)
    f.host.selectionUnknown = true
    f.host.selection = Back(f.pages)
    #expect(try await f.close("x") == .keysNotHandled)
    #expect(f.pages.sent == [.right])
    f.host.selection = f.menus
    #expect(try await f.close("x") == nil)
    #expect(f.line == "ab[x].|cd")
}

/// The look at what follows a clicked equation, at an empty close: Pages does not answer, another program writes each
/// time, or the Cmd+C is lost. The equation goes and the text stays; at worst its U+200B stays too.
@MainActor
@Test(arguments: ["stall", "writes", "lost"])
func anEmptyCloseWithNoClearAnswerKeepsTheText(_ why: String) async throws {
    let f = try await Fixture.editing(.object, before: "ab", after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.host.selectionUnchanged = true
    f.host.lateCopyTimeout = 30
    let first = f.pages.sent.count
    switch why {
    case "stall": f.pagesStalls(at: .copy, .blocked)
    case "writes": f.anotherProgramWrites(PagesCopy.attempts)
    default: f.pages.thrownAway = first + 2..<first + 3
    }
    do { try await f.host.removeEquation() } catch PagesBridgeError.stoppedAfterTheDelete(.noCopyAnswer) where why == "stall" {}
    f.pagesWakes()
    #expect(f.pages.text == "abcd")
    #expect(f.pages.pictures.isEmpty)
    #expect(f.pages.selected.isEmpty || why == "stall")
}

/// An empty close after a stop, and Pages has no caret: no equation of ours is in the document, so there is no message.
@MainActor
@Test func anEmptyCloseWithOnlyAMarkSaysNothing() async throws {
    let f = try await Fixture.stoppedAtTheMark()
    defer { f.pasteboard.releaseGlobally() }
    f.pages.nothingSelected = true
    f.host.keysTimeout = 0.1
    try await f.host.removeEquation()
    #expect(f.pages.text == "abcd")
}

/// Insert as Pages Equation after a stop: the mark goes out first.
@MainActor
@Test func thePagesEquationGoesInWithNoMark() async throws {
    let f = try await Fixture.stoppedAtTheMark()
    defer { f.pasteboard.releaseGlobally() }
    let dialog = SelectionAtTheDialog(f.pages)
    try await f.host.insertNativeEquation(Equation(root: Slot(text: "x")), dialog: dialog)
    #expect(f.line == "ab|cd")
    #expect(dialog.selected == [2..<2])
}

/// A stop after the delete of a clicked equation. The user puts the caret between another equation and its
/// U+200B: that one stays.
@MainActor
@Test func theZeroWidthSpaceOfAnotherEquationStays() async throws {
    let f = try await Fixture.editing(.object, before: "ab", after: "cd", zeroWidthSpace: true)
    defer { f.pasteboard.releaseGlobally() }
    f.pages.click(6)
    let host = f.host
    f.host = PagesHost(app: FakePagesApp())
    f.setUp(f.host)
    try await f.host.commit(pdf("z"))
    f.host = host
    f.pages.clickPicture(2)
    f.pagesLosesTheFront(afterKeys: 2)
    #expect(try await f.close("y") != nil)
    f.pagesIsBack()
    f.pages.click(try #require(f.pages.items.firstIndex(of: .picture("z"))) + 1)
    #expect(f.line == "ab.cd[z]|.")
    #expect(try await f.close("y") == nil)
    #expect(f.line == "ab.cd[z][y].|.")
}

/// Another program writes to the clipboard directly before a key of ours. Pages pastes that text only at a Cmd+V:
/// the message says so, and the next close puts the equation in at the same place. The new copy stays.
@MainActor
@Test(.manyCommits, arguments: Situation.all)
private func aWriteBetweenOurWriteAndTheCmdV(_ s: Situation) async throws {
    for n in 0... {
        let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
        defer { f.pasteboard.releaseGlobally() }
        f.host.lateCopyTimeout = 0.5
        let first = f.pages.sent.count
        f.host.keys = WriteBefore(f.pages, first + n)
        let error = try await f.close("y")
        guard f.pages.sent.count - first > n else { break } // the commit has fewer keys
        await f.clipboardWait()
        guard f.pages.sent[first + n] == .paste else {
            #expect(error == nil && f.pages.items == f.document("ab", "y", "cd"), "key \(n)")
            continue
        }
        let deleted = s.target == .object && f.pages.sent[first...].filter { $0 == .paste }.count == 1
        #expect(error == (deleted ? .stoppedAfterTheDelete(cause: .otherTextPasted) : .otherTextPasted), "key \(n)")
        #expect(f.pages.text == "abNEWcd", "key \(n)")
        #expect(f.pages.selected == 5..<5 || deleted, "key \(n): \(f.line)") // there one Right more
        #expect(f.clipboard == "NEW", "key \(n)")
        f.host.keys = f.pages
        for _ in 0..<2 where try await f.close("y") == nil { break }
        #expect(f.pages.text == "abNEWcd" && f.pages.pictures == ["y"], "key \(n): \(f.line)")
    }
}

/// What stops a commit at a key.
fileprivate enum Halt: CaseIterable { case otherApp, lostKeys, lostKey, twoLostKeys, blocked, tracking, click0, click2 }
/// What the user does before the next close.
fileprivate enum Then: CaseIterable { case nothing, types, clicksAtTheStart, clicksAtTheEnd, selectsAll, clicksTheEquation, clicksAt5 }

/// All of it together: each way to stop at each key, then each thing that the user does, then closes until one works.
/// No letter of the user goes, and the equation is where the user put the caret. A second one is there only after a
/// message.
@MainActor
@Test(.manyCommits, arguments: Situation.all, [false, true])
private func noStopAndNothingTheUserDoesLosesALetter(_ s: Situation, hasRightToLeftKeyboard: Bool) async throws {
    try await KeyLayout.$testHasRightToLeftKeyboard.withValue(hasRightToLeftKeyboard) { // one more look (#630)
        try await SteppedPasteboard.$looks.withValue(0) { try await sweep(s) } // the steps of a copy have their own tests
    }
}

@MainActor
private func sweep(_ s: Situation) async throws {
    var states: Set<String> = [] // what a stop leaves: each one needs the actions of the user one time
    for halt in Halt.allCases {
        var isOver = false
        for n in 0... {
            if isOver { break }
            var isNew = true
            for then in Then.allCases where isNew {
                let f = try await Fixture.at(s.target, zeroWidthSpace: s.zeroWidthSpace)
                defer { f.pasteboard.releaseGlobally() }
                let sent = f.pages.sent.count
                let stopped = try await f.closeWithAStop(halt, at: n)
                if then == .nothing {
                    isOver = f.pages.sent.count - sent <= n && stopped == nil // the commit has fewer keys
                    isNew = stopped != nil && states.insert("\(f.line) \(stopped.debugDescription) \(f.host.memory)").inserted
                }
                guard let stopped else { continue }
                let place = f.line, letters = f.pages.text
                f.theUser(then)
                let moved = f.line, seen = f.seen, typed = f.pages.text
                var closes: [String] = [], isGood = false
                while !isGood, closes.count < 4 {
                    isGood = try await f.close("y") == nil
                    closes.append(f.line)
                }
                let what: Comment = "\(halt) at key \(n), \(then): \(place) -> \(moved) -> \(closes)"
                #expect(isGood, what)
                #expect(typed.count == letters.count + (then == .types && place.contains("|") ? 1 : 0), what)
                #expect(f.pages.text == typed, what)
                #expect(f.pages.pictures.contains("y") && f.pages.pictures.count <= 2, what)
                guard !seen.contains("[") else { continue }
                // After the caret, or after what is selected.
                let caret = seen.contains("|") ? seen.replacingOccurrences(of: "|", with: "[y]|")
                    : seen.replacingOccurrences(of: "<", with: "").replacingOccurrences(of: ">", with: "[y]|")
                // The app's own look after the delete of a clicked equation: the character after the mark is selected too.
                let isTheLook = s.target == .object && moved == place && moved.contains("<.~c>")
                #expect(f.seen == (isTheLook ? "ab[y]|cd" : caret), what)
            }
        }
    }
}
}

extension Fixture {
    /// A close with `y` that `halt` stops at its key `n`, and all is well again after it.
    fileprivate func closeWithAStop(_ halt: AfterAStopTests.Halt, at n: Int, remove: Bool = false) async throws -> PagesBridgeError? {
        host.keysTimeout = 0.03
        host.copyTimeout = 0.03
        host.objectCopyTimeout = 0.03
        host.lateCopyTimeout = 0.35
        let first = pages.sent.count
        func atTheKey(_ act: @escaping () -> Void) {
            var handled = 0
            pages.onHandled = { _ in handled += 1; if handled == n { act() } }
            if n == 0 { act() }
        }
        func click(_ i: Int) { if pages.sent.count > first { pages.click(min(i, pages.items.count)) } }
        switch halt {
        case .otherApp: pagesLosesTheFront(afterKeys: n)
        case .lostKeys: pages.thrownAway = first + n..<Int.max
        case .lostKey: pages.thrownAway = first + n..<first + n + 1
        case .twoLostKeys: pages.thrownAway = first + n..<first + n + 2
        case .blocked, .tracking:
            host.lateCopyTimeout = 0.1
            atTheKey { [unowned self] in pages.state = halt == .blocked ? .blocked : .tracking }
        case .click0: atTheKey { click(0) }
        case .click2: atTheKey { click(2) }
        }
        let error = try await close(remove ? nil : "y")
        pages.onHandled = nil
        pages.thrownAway = 0..<0
        pagesIsBack()
        pages.state = .working
        host.lateCopyTimeout = 30
        await pagesAsked(1)
        return error
    }

    fileprivate func theUser(_ then: AfterAStopTests.Then) {
        switch then {
        case .nothing: break
        case .types: if pages.selected.isEmpty { pages.type("z") }
        case .clicksAtTheStart: pages.click(0)
        case .clicksAtTheEnd: pages.click(pages.items.count)
        case .selectsAll: pages.drag(0..<pages.items.count)
        case .clicksTheEquation: if let i = pages.items.firstIndex(where: { if case .picture = $0 { true } else { false } }) { pages.clickPicture(i) }
        case .clicksAt5: pages.click(min(5, pages.items.count))
        }
    }
}

extension AfterAStopTests {

/// A U+200C of the user, which the app did not put in, is text: Pages can delete it together with the character
/// before the equation. A whole mark counts as nothing.
@MainActor
@Test(arguments: [("'", false), (".~", true), ("..~", true), (".'", false), ("'.", false)])
func aNonJoinerOfTheUserIsText(_ after: String, isOurs: Bool) async throws {
    let f = try await Fixture.editing(.selection, before: "abc", after: "")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.items += after.map { $0 == "." ? .zeroWidthSpace : $0 == "~" ? .markEnd : .nonJoiner }
    f.pages.selected = 3..<f.pages.items.count
    if isOurs {
        f.host = try #require(try await f.open())
        f.setUp(f.host)
        try await f.host.removeEquation()
        #expect(f.pages.text == "abc")
        #expect(f.pages.pictures.isEmpty)
    } else {
        await #expect(throws: PagesBridgeError.selectionNotOnlyEquation) { _ = try await f.open() }
    }
}

}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension AfterAStopTests {

/// Random documents with letters, lines, equations and marks everywhere, up to two stops, and random acts of the
/// user in between. No letter and no other equation goes, the new one is at the caret, and a second one is there
/// only after a message.
@MainActor
@Test(.manyCommits, arguments: 0..<4)
func randomDocumentsWithStops(_ part: Int) async throws {
    try await KeyLayout.$testHasRightToLeftKeyboard.withValue(part % 2 == 1) {
        try await SteppedPasteboard.$looks.withValue(0) {
            for seed in 0..<150 { try await randomDocument(UInt64(part * 1000 + seed)) }
        }
    }
}
}

@MainActor
private func randomDocument(_ seed: UInt64) async throws {
    var g = Seeded(state: seed)
    func chance(_ n: Int) -> Bool { Int.random(in: 0..<n, using: &g) == 0 }
    let f = Fixture("")
    defer { f.pasteboard.releaseGlobally() }
    f.pages.joins = chance(2)
    var letters = Array("abcdefgh"), names = ["p", "q", "x"]
    for _ in 0..<Int.random(in: 1...9, using: &g) {
        switch Int.random(in: 0..<10, using: &g) {
        case 0..<4: f.pages.items.append(.text(letters.isEmpty ? " " : letters.removeFirst()))
        case 4: f.pages.items.append(.text("\n"))
        case 5, 6: f.pages.items += [.zeroWidthSpace, .markEnd]
        case 7 where chance(3): f.pages.items.append(.nonJoiner)
        default: if let n = names.popLast() { f.pages.put(n, try pdf(n), at: f.pages.items.count, zeroWidthSpace: !chance(4)) }
        }
    }
    // Cmd+E: on an equation, clicked or selected as text with invisible characters around it, or at a caret.
    var original: String?
    let pictures = f.pages.items.indices.filter { if case .picture = f.pages.items[$0] { true } else { false } }
    if let i = pictures.randomElement(using: &g), !chance(3) {
        if case .picture(let name) = f.pages.items[i] { original = name }
        if chance(2) {
            f.pages.clickPicture(i)
        } else {
            let isInvisible: (Int) -> Bool = { [f] in [.zeroWidthSpace, .markEnd, .nonJoiner].contains(f.pages.items[$0]) }
            var range = i..<i + 1
            while range.lowerBound > 0, isInvisible(range.lowerBound - 1), chance(2) { range = range.lowerBound - 1..<range.upperBound }
            while range.upperBound < f.pages.items.count, isInvisible(range.upperBound), !chance(4) { range = range.lowerBound..<range.upperBound + 1 }
            f.pages.drag(range)
        }
    } else {
        f.pages.click(Int.random(in: 0...f.pages.items.count, using: &g))
    }
    var log = "seed \(seed): \(f.line)"
    do { f.host = try await f.open() ?? PagesHost(app: FakePagesApp()) } catch { return } // it says what is wrong with the selection
    f.setUp(f.host)
    let others = f.pages.pictures.filter { $0 != original }, remove = chance(4), stops = Int.random(in: 0...2, using: &g)
    var hadAMessage = false, expected = original == nil ? f.seen.replacingOccurrences(of: "|", with: "[y]|") : nil
    for k in 0...stops + 3 {
        let text = f.pages.text
        var error: PagesBridgeError?
        if k < stops {
            let halt = AfterAStopTests.Halt.allCases.randomElement(using: &g)!
            error = try await f.closeWithAStop(halt, at: Int.random(in: 0..<20, using: &g), remove: remove)
        } else {
            error = try await f.close(remove ? nil : "y")
        }
        log += " -> \(f.line) \(error.map { "\($0)" } ?? "ok")"
        let what = Comment(rawValue: log)
        #expect(f.pages.text == text, what)
        #expect(others.allSatisfy(f.pages.pictures.contains), what)
        #expect(hadAMessage || f.pages.pictures.filter { $0 == "y" }.count <= 1, what)
        if error == nil {
            #expect(remove || f.pages.pictures.contains("y"), what)
            if k >= stops, !remove, let expected { #expect(f.seen == expected, what) }
            return
        }
        #expect(k < stops + 3, what)
        hadAMessage = true
        switch Int.random(in: 0..<5, using: &g) {
        case 0: break
        case 1 where f.pages.selected.isEmpty: f.pages.type("z")
        case 2:
            if let i = f.pages.items.firstIndex(of: .picture(original ?? "y")) { f.pages.clickPicture(i) }
        case 3 where f.pages.items.count > 1:
            let a = Int.random(in: 0..<f.pages.items.count, using: &g)
            f.pages.drag(a..<Int.random(in: a + 1...f.pages.items.count, using: &g))
        default: f.pages.click(Int.random(in: 0...f.pages.items.count, using: &g))
        }
        // With none of ours in, the place is the caret.
        let isIn = f.pages.pictures.contains("y") || original.map(f.pages.pictures.contains) ?? false
        let hasACaret = !f.pages.objectSelected && f.pages.selected.isEmpty
        expected = !isIn && hasACaret ? f.seen.replacingOccurrences(of: "|", with: "[y]|") : nil
        log += " user \(f.line)"
    }
}

/// #610: in a table cell a double-click on an equation selects only the U+200B after it, and Pages draws the highlight
/// over the picture too. Cmd+E opens the equation, and the close goes over it.
@Suite(.noVisibleWindows, .noRealTime) struct InvisibleSelectionTests {}

extension InvisibleSelectionTests {

/// In a line, `<>` is the double-click. Also with the mark of a stop after the equation.
@MainActor
@Test(arguments: [("ab", ".", ""), ("ab", ".", "cd"), ("", ".", ""), ("ab\n", ".", "\ncd"), ("ab", ".~", "cd"), ("ab", "..~", "cd")],
      [false, true])
func aDoubleClickInACellOpensTheEquation(_ cell: (before: String, invisible: String, after: String), remove: Bool) async throws {
    let f = try await Fixture.editing(.selection, before: cell.before, after: cell.after)
    defer { f.pasteboard.releaseGlobally() }
    let i = cell.before.count + 1
    f.pages.items.insert(contentsOf: cell.invisible.map { $0 == "." ? .zeroWidthSpace : .markEnd }, at: i)
    for first in i..<i + cell.invisible.count where f.pages.items[first] == .zeroWidthSpace {
        f.pages.selected = first..<i + cell.invisible.count
        let host = try #require(try await f.open(), "\(f.line)")
        #expect(host.original == Equation(root: Slot(text: "x")))
        #expect(f.pages.selected == i - 1..<i + cell.invisible.count)
        #expect(f.clipboard == "OLD")
        f.host = host
    }
    f.setUp(f.host)
    #expect(try await f.close(remove ? nil : "y") == nil)
    #expect(f.line == cell.before + (remove ? "|" : "[y].|") + cell.after)
}

/// No equation directly before it: the selection is as it was, and Cmd+E opens an empty editor. The close puts the
/// equation after it: nothing shows that each key of the look came.
@MainActor
@Test(arguments: ["ab<.>cd", "<.>cd", "ab\n<.>", "<.~>", "ab<.~>c", "[x].b<.>c", "[x]b.<.>", "[x]\n<.>", "<.>[x]."])
func anInvisibleSelectionOfTheUserStays(_ line: String) async throws {
    let f = try Fixture.showing(line)
    defer { f.pasteboard.releaseGlobally() }
    f.host = try #require(try await f.open())
    #expect(f.host.original == nil && f.host.selectionUnknown)
    #expect(f.line == line)
    #expect(f.clipboard == "OLD")
    #expect(!f.pages.sent.contains { $0 == .backspace || $0 == .paste })
    f.setUp(f.host)
    #expect(try await f.close("y") == nil)
    #expect(f.line == line.replacingOccurrences(of: "<", with: "").replacingOccurrences(of: ">", with: "[y].|"))
}

/// A click, a drag, lost keys or a stall at each key of the look. The look does not know then what is selected: the
/// close puts the equation after it. No letter goes, and there is one new equation.
@MainActor
@Test(.manyCommits, arguments: ["ab[x]<.>cd", "ab[x].<.~>cd", "a[p].b<.>cd", "ab<.~>cd", "<.~>cd"])
func aStopOfThatLookLosesNoLetter(_ line: String) async throws {
    for halt in ["click", "drag", "lost key", "two lost keys", "stall"] {
        for n in 0...16 {
            let f = try Fixture.showing(line)
            defer { f.pasteboard.releaseGlobally() }
            let text = f.pages.text
            var keys = 0
            func atTheKey(_ act: @escaping () -> Void) { f.pages.onHandled = { _ in keys += 1; if keys == n { act() } } }
            switch halt {
            case "click": atTheKey { f.pages.click(1) }
            case "drag": atTheKey { f.pages.drag(0..<1) }
            case "lost key": f.pages.thrownAway = n..<n + 1
            case "two lost keys": f.pages.thrownAway = n..<n + 2
            default: atTheKey { f.pages.state = .blocked }
            }
            let host = try? await f.open(copyTimeout: 0.05)
            f.pages.onHandled = nil
            f.pages.thrownAway = 0..<0
            f.pages.state = .working
            await f.pagesAsked(1)
            let place = f.line
            f.host = host ?? PagesHost(app: FakePagesApp())
            f.setUp(f.host)
            var closes = 1
            while try await f.close("y") != nil, closes < 3 { closes += 1 }
            let what: Comment = "\(halt) at key \(n): \(place) -> \(f.line)"
            #expect(f.pages.text == text, what)
            #expect(f.pages.pictures.filter { $0 == "y" }.count == 1, what)
        }
    }
}

/// Any other Cmd+E sends one Cmd+C and nothing else, as before.
@MainActor
@Test(arguments: ["ab<[x].>cd", "ab<[x]>.cd", "a<b>cd"])
func anotherCmdEIsAsFastAsBefore(_ line: String) async throws {
    let f = try Fixture.showing(line)
    defer { f.pasteboard.releaseGlobally() }
    _ = try await f.open()
    #expect(f.pages.sent == [.copy])
}

/// A selected cell, and not its text: Pages has no insertion point. No key, which would go to another cell.
@MainActor
@Test func aSelectedCellGetsNoKeys() async throws {
    let f = try Fixture.showing("ab[x]<.>")
    defer { f.pasteboard.releaseGlobally() }
    f.menus.aCellIsSelected = true
    #expect(try await f.open() == nil)
    #expect(f.pages.sent == [.copy])
}
}

extension Fixture {
    /// The document of a `line`, with what is selected.
    fileprivate static func showing(_ line: String) throws -> Fixture {
        let f = Fixture("")
        var start = 0, end = 0, name: String?
        for c in line {
            switch c {
            case "[": name = ""
            case "]":
                f.pages.put(name!, try pdf(name!), at: f.pages.items.count, zeroWidthSpace: false)
                name = nil
            case _ where name != nil: name!.append(c)
            case "<": start = f.pages.items.count
            case ">": end = f.pages.items.count
            default: f.pages.items.append(c == "." ? .zeroWidthSpace : c == "~" ? .markEnd : .text(c))
            }
        }
        f.pages.selected = start..<end
        return f
    }
}

/// #625: the mark is selected exactly, also directly after a word of the other direction. With a U+200C in the
/// mark, Shift+Left went over the whole word in Pages, and the insert stopped with MTR-301.
@Suite(.noVisibleWindows, .noRealTime) struct MixedDirectionTests {}

extension MixedDirectionTests {
@MainActor
@Test(arguments: [("שלום", ""), ("של", "ום"), ("שלום", " abc"), ("שלום", "abc"), ("abc", "שלום"), ("שלום 12", ""), ("abc", "")])
func anInsertNextToHebrew(_ before: String, _ after: String) async throws {
    let f = Fixture(before: before, after: after)
    defer { f.pasteboard.releaseGlobally() }
    #expect(try await f.close("x") == nil)
    #expect(f.line == before + "[x].|" + after)
    let edit = try await Fixture.editing(.object, before: before, after: after, zeroWidthSpace: true)
    defer { edit.pasteboard.releaseGlobally() }
    #expect(try await edit.close("y") == nil)
    #expect(edit.line == before + "[y].|" + after)
}

/// #630: Pages draws an equation over a Hebrew word that is directly before it in a left-to-right line. A thin space
/// between the two prevents that. It goes in only there, and only for a user with a right-to-left keyboard.
@MainActor
@Test(arguments: [("The word שלום", ""), ("של", "ום"), ("שָׁ", " is"), ("مرحبا", ".")])
func aThinSpaceKeepsTheEquationOffAHebrewWord(_ before: String, _ after: String) async throws {
    for (keyboard, lineIsRightToLeft, space) in [(true, false, "\u{200A}"), (false, false, ""), (true, true, "")] {
        let f = Fixture(before: before, after: after)
        defer { f.pasteboard.releaseGlobally() }
        f.pages.isRightToLeft = lineIsRightToLeft
        try await KeyLayout.$testHasRightToLeftKeyboard.withValue(keyboard) {
            let e = try await f.close("x")
            #expect(e == nil)
        }
        #expect(f.line == before + space + "[x].|" + after)
        // An Update goes over the equation: no second space.
        try await KeyLayout.$testHasRightToLeftKeyboard.withValue(keyboard) {
            let e = try await f.close("y")
            #expect(e == nil)
        }
        #expect(f.line == before + space + "[y].|" + after)
    }
}

@MainActor
@Test(arguments: ["|", "ab|", "ab |cd", "שלום |", "12|", "ab[p].|", "ab[p].|cd", "a..|b", "ab\n|"])
func otherPlacesGetNoThinSpace(_ line: String) async throws {
    let f = try Fixture.showing(line.replacingOccurrences(of: "|", with: "<>"))
    defer { f.pasteboard.releaseGlobally() }
    try await KeyLayout.$testHasRightToLeftKeyboard.withValue(true) {
            let e = try await f.close("x")
            #expect(e == nil)
        }
    #expect(f.line == line.replacingOccurrences(of: "|", with: "[x].|"))
}

/// The mark is two U+200B: directly after the U+200B of another equation, exactly the two new ones are the mark. A
/// U+200C of the user next to the caret stays.
@MainActor
@Test(arguments: ["ab[p].|", "ab[p].|cd", "ab[p].|.cd", "ab[p]|.", "می'|خواهم", "می|'خواهم", "ab..~|cd"])
func anInsertNextToOtherInvisibleCharacters(_ line: String) async throws {
    let f = try Fixture.showing(line.replacingOccurrences(of: "|", with: "<>"))
    defer { f.pasteboard.releaseGlobally() }
    #expect(try await f.close("x") == nil)
    #expect(f.line == line.replacingOccurrences(of: "|", with: "[x].|"))
}
}
