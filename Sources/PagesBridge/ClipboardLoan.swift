// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import EditorUI

/// The user's clipboard while the app uses the pasteboard for Pages: kept from `borrow` to
/// `giveBack`. And the keys sent to Pages with no sign yet that Pages handled them.
///
/// A key posted to Pages cannot be taken back. A Cmd+V that Pages has not handled yet pastes
/// what is on the pasteboard when Pages gets to it, also long after the commit gave up. With
/// the user's clipboard back by then, their old text went into the document. So our equation
/// stays on the pasteboard until one of these:
/// - Pages has handled its keys: the user's clipboard goes back.
/// - Pages quit, and the keys with it: the same.
/// - The user copied something: that stays, nothing goes back.
/// - The next use for Pages borrows again; it still has the user's clipboard to give back.
/// - Our app quits: it waits some seconds for Pages, then the user's clipboard goes back.
///
/// A Cmd+C with no answer yet: the user's clipboard goes back at once, and once more if the
/// answer comes over it.
///
/// Pages' answer has no mark, so a clipboard manager records it when it looks in that time, and
/// Universal Clipboard brings it to other devices. The user's clipboard goes back over it as soon as
/// the app has read it (`copyIsRead`), also between two looks of one commit (#479).
///
/// For a copy, Pages clears the pasteboard first and writes its types some ms later, all under one change
/// count (seen on screen). The app can look at any moment of that. So what is kept as the user's is never
/// an empty pasteboard in place of what is kept already, and never what Pages wrote for a Cmd+C of ours
/// (#486).
///
/// Pages has handled its keys when it answers a Cmd+C, or when it answers Accessibility for a
/// moment (`quiet`) and no mouse button is down. While a button is down in the text, Pages answers
/// Accessibility and keeps the keys for later (seen on screen).
///
/// One for each pasteboard, not for each editor: the next editor can open while a key waits.
@MainActor
final class ClipboardLoan {
    private static var loans: [NSPasteboard.Name: ClipboardLoan] = [:]

    static func on(_ pasteboard: NSPasteboard) -> ClipboardLoan {
        if let loan = loans[pasteboard.name] { return loan }
        let loan = ClipboardLoan(pasteboard)
        loans[pasteboard.name] = loan
        return loan
    }

    /// How to ask the Pages that got the keys.
    struct Pages {
        var isRunning: @MainActor () -> Bool
        /// Answers Accessibility now (asked off the main thread: a busy Pages takes the whole
        /// timeout).
        var answers: @MainActor () async -> Bool
        var mouse: @MainActor () -> MouseState = { LiveSystem.input.mouse() }
        /// For a Cmd+V into Pages' equation dialog: the text there shows that Pages handled it.
        var pasted: (@MainActor () -> Bool)?
    }

    private let pasteboard: NSPasteboard
    private var saved: PasteboardSnapshot?
    /// What `saved` was before a new copy that came while a Cmd+C of ours was out, and the change count of
    /// that copy. When it turns out to be Pages' copy, not whole yet, this counts again.
    private var replaced: (saved: PasteboardSnapshot, count: Int)?
    /// The loan is over; only a late Cmd+C answer is waited for.
    private var restored = false
    /// At `ours`, the user's clipboard is on the pasteboard, not something of ours or of Pages.
    private var isBack = false
    /// The pasteboard's change count after the last write that is not another program's: the
    /// user's clipboard at the start, our equation, Pages' answer to our Cmd+C.
    private var ours = 0
    /// Our equation, while it is on the pasteboard.
    private var written: (type: NSPasteboard.PasteboardType, data: Data)?

    /// The Pages with keys of ours that it may not have handled yet.
    private var pages: Pages?
    private var pasteWaits = false
    private var copyWaits = false
    /// A Cmd+C of ours went out since `borrow`, answered or not.
    private var copyWasSent = false
    /// How many times another program or the user wrote to the pasteboard while the app used it.
    private(set) var newCopies = 0
    /// The change count when our Cmd+C counted as handled, with something new on the pasteboard that was not
    /// Pages' copy yet: under this count Pages may still write its types.
    private var countOfTheCopy: Int?

    /// Waits for Pages after a `giveBack` that could not give back yet (tests await it).
    private(set) var waiting: Task<Void, Never>?
    /// How long Pages must answer, with no mouse button down, before its keys count as handled. A
    /// Pages that was busy answers a moment before it handles them.
    var quiet: Duration = .milliseconds(500)

    private init(_ pasteboard: NSPasteboard) { self.pasteboard = pasteboard }

    // MARK: The keys

    /// Pages may still have to handle keys of ours.
    var keysMayWait: Bool { pages?.isRunning() == true }

    /// Pages may still paste what is on the pasteboard.
    var pasteMayComeLate: Bool { pasteWaits && keysMayWait }

    /// The same, and it is our equation, not the mark that goes in before it.
    var equationMayComeLate: Bool { pasteMayComeLate && [.pdf, PagesNativeCopy.pdfType].contains(written?.type) }

    func sent(_ key: KeySender.Key, to pages: @autoclosure () -> Pages) {
        if self.pages == nil || key == .paste { self.pages = pages() }
        if key == .paste { pasteWaits = true }
        if key == .copy { (copyWaits, copyWasSent) = (true, true) }
    }

    /// Pages answered a Cmd+C: it handled the keys before it, and its copy is on the pasteboard.
    func pagesCopied() {
        keysHandled() // also takes back what was kept of this copy
        ours = pasteboard.changeCount
        written = nil
        isBack = false
    }

    /// The app has read Pages' answer: the user's clipboard goes back over it. The answer showed that no
    /// Cmd+V of ours waits, so nothing can paste it. When another program wrote after the answer, that stays
    /// for now: the next step sees whether it is a new copy.
    func copyIsRead() {
        guard let saved, !isBack, written == nil, pages == nil, pasteboard.changeCount == ours else { return }
        restore(saved)
    }

    /// Pages has handled all keys, or cannot be asked.
    func keysHandled() {
        dropWhatPagesWrote()
        if isLateAnswer {
            ours = pasteboard.changeCount
            written = nil
            restored = false
            isBack = false
        }
        if copyWaits, pasteboard.changeCount != ours { countOfTheCopy = pasteboard.changeCount }
        pages = nil
        pasteWaits = false
        copyWaits = false
    }

    /// Waits until Pages has handled its keys. False: not in `limit`.
    func waitForTheKeys(_ limit: TimeInterval) async throws -> Bool {
        var time = FreeTime()
        let end = time.now + .seconds(limit)
        var look = QuietLook(quiet: quiet)
        while keysMayWait {
            if await handled(&look, at: time.now) { break }
            guard time.now < end else { return false }
            try await time.pause(.milliseconds(20))
        }
        keysHandled()
        return true
    }

    /// For a paste with its own sign (`Pages.pasted`): looks for it now. True: no Cmd+V waits.
    func lookForThePaste() async -> Bool {
        if let p = pages, let pasted = p.pasted, await p.answers(), !Task.isCancelled, pasted() { keysHandled() }
        return !pasteWaits
    }

    /// How long Pages has answered with no mouse button down.
    private struct QuietLook {
        let quiet: Duration
        var since: ContinuousClock.Instant?
        var mouse: MouseState?

        mutating func isOver(answers: Bool, mouse now: MouseState, at time: ContinuousClock.Instant) -> Bool {
            let same = mouse == nil || mouse == now
            mouse = now
            guard answers, !now.isDown, same else {
                since = nil
                return false
            }
            let start = since ?? time
            since = start
            return time - start >= quiet
        }
    }

    private func handled(_ look: inout QuietLook, at time: ContinuousClock.Instant) async -> Bool {
        guard let p = pages, p.isRunning() else { return true }
        if isLateAnswer { return true }
        guard p.pasted == nil else { return await lookForThePaste() }
        let answers = await p.answers()
        return look.isOver(answers: answers, mouse: p.mouse(), at: time)
    }

    // MARK: The clipboard

    /// Starts the read of a copy from another device. nil (a test run): it is read as any other copy.
    static var liveFetch: (@MainActor (NSPasteboard.Name) -> ClipboardFetch?)?
    lazy var fetch = Self.liveFetch
    /// The longest wait for the other device. The user's keys are held in this time.
    var fetchLimit: TimeInterval = 3
    /// The change count of a copy from another device that is on this Mac now.
    private var fetched: Int?
    /// A read that goes on. After a commit that did not wait for it to the end, the next one takes it up.
    private var fetching: (count: Int, fetch: ClipboardFetch)?

    /// A copy from another device that is not on this Mac yet: a read would wait for it.
    private var isElsewhere: Bool {
        fetch != nil && pasteboard.changeCount != fetched && (pasteboard.types ?? []).contains(ClipboardMarks.fromAnotherDevice)
    }

    /// The same wait for Edit > Paste in the editor. A paste and a commit share one read.
    static let forThePaste = OtherDevice(isElsewhere: { on($0).isElsewhere },
                                         bring: { try await on($0).waitForTheOtherDevice(toKeepIt: false) })

    /// Before `borrow`. The content of a copy from another device must be here before the app writes to the
    /// clipboard: that write ends the offer of the other device. The app does not stand still in the wait.
    /// Throws when it takes too long: nothing was sent and the clipboard is as it was. The user can also copy
    /// something else: that ends the wait.
    ///
    /// `toKeepIt`: the app writes to the clipboard after this. Throws at once for a file, such as a photo: it lies
    /// in a folder that macOS keeps closed, so its address does not go back on the clipboard (#484, measured).
    func waitForTheOtherDevice(toKeepIt: Bool = true) async throws {
        if toKeepIt { try refuseAFile() }
        var time = FreeTime()
        let start = time.now
        while isElsewhere {
            let count = pasteboard.changeCount
            if fetching?.count != count {
                fetching?.fetch.stop()
                fetching = fetch?(pasteboard.name).map { (count, $0) }
            }
            guard let now = fetching else { return fetched = count } // no process: read as any other copy
            while now.fetch.state() == .running, pasteboard.changeCount == count {
                guard time.now - start < .seconds(fetchLimit) else {
                    Diag.log(.commit, .error, "the clipboard is from another device and not here in time: nothing sent")
                    throw PagesBridgeError.clipboardNotHere
                }
                try await time.pause(.milliseconds(20))
            }
            guard pasteboard.changeCount == count else {
                if toKeepIt { try refuseAFile() }
                continue
            }
            fetching = nil
            guard now.fetch.state() == .done else {
                Diag.log(.commit, .error, "the clipboard is from another device and does not come: nothing sent")
                throw PagesBridgeError.clipboardNotHere
            }
            fetched = count
            Diag.log(.commit, .info, "the clipboard came from another device in \(PagesHost.ms(since: start)) ms")
        }
        fetching?.fetch.stop() // for a copy that is gone
        fetching = nil
    }

    private func refuseAFile() throws {
        let types = pasteboard.types ?? []
        guard types.contains(ClipboardMarks.fromAnotherDevice), types.contains(.fileURL) else { return }
        Diag.log(.commit, .notice, "the clipboard has a file from another device: nothing sent")
        throw PagesBridgeError.clipboardHasAFile
    }

    /// Keeps the user's clipboard. Still not given back from before: that one, not our equation.
    func borrow() {
        waiting?.cancel()
        waiting = nil
        copyWasSent = false
        if saved != nil, !isNewCopy { return }
        keepTheClipboard()
    }

    private func keepTheClipboard() {
        // Before the read: it can take seconds (a copy from another device), and what the user copies
        // in that time is a new copy.
        ours = pasteboard.changeCount
        saved = PasteboardSnapshot(pasteboard)
        restored = false
        isBack = true
        written = nil
        replaced = nil
    }

    /// Before the app writes to the pasteboard, or Pages does for it: what the user copied since
    /// `borrow` is their clipboard now.
    /// Throws when that is a copy from another device that is not here yet: it stays, and the commit stops.
    func keepNewCopy() throws {
        dropWhatPagesWrote()
        guard let old = saved else { return }
        if isNewCopy {
            if isElsewhere { throw PagesBridgeError.clipboardNotHere }
            keepTheClipboard()
            newCopies += 1
            if copyWasSent { replaced = (old, ours) }
        } else if isBack, old.items.isEmpty, pasteboard.changeCount == ours, !isEmpty {
            keepTheClipboard() // the user's own copy was not whole yet at `borrow`
        }
    }

    /// What was kept as a new copy of the user's is Pages' answer to our Cmd+C: the same change count, so the
    /// same writer, and now it has Pages' types.
    private func dropWhatPagesWrote() {
        guard let r = replaced, pasteboard.changeCount == r.count, PagesSelection.isFromPages(pasteboard) else { return }
        Diag.log(.commit, .notice, "the new copy on the clipboard was from Pages, for the app: not kept")
        saved = r.saved
        newCopies -= 1
        replaced = nil
        isBack = false
    }

    /// Nothing on the pasteboard: another program is about to write, or it was cleared.
    private var isEmpty: Bool { (pasteboard.types ?? []).isEmpty }

    /// Our equation, or the mark before it, is on the pasteboard now.
    func wroteEquation() {
        ours = pasteboard.changeCount
        restored = false
        isBack = false
        let type = [NSPasteboard.PasteboardType.pdf, PagesNativeCopy.pdfType, .string].first { pasteboard.data(forType: $0) != nil }
        written = type.flatMap { t in pasteboard.data(forType: t).map { (t, $0) } }
    }

    /// The answer to our Cmd+C, not seen yet.
    private var isLateAnswer: Bool {
        copyWaits && pasteboard.changeCount != ours && PagesSelection.isFromPages(pasteboard)
    }

    /// The user copied something. Not an empty pasteboard: Pages, or another program, writes in a moment.
    /// Not what Pages wrote for a Cmd+C of ours, answered or not. Not our equation, written again by a
    /// clipboard manager. Two writes while a Cmd+C of ours is out: Pages' answer, and a program that acted
    /// on it.
    private var isNewCopy: Bool {
        guard pasteboard.changeCount != ours, !isEmpty else { return false }
        if isElsewhere { return true } // no program of this Mac wrote it, and a look at the content would wait
        if copyWaits || copyWasSent || pasteboard.changeCount == countOfTheCopy,
           PagesSelection.isFromPages(pasteboard) { return false }
        if let written, pasteboard.data(forType: written.type) == written.data { return false }
        return !copyWaits || restored || pasteboard.changeCount == ours + 1
    }

    /// The app is done with the pasteboard: the user's clipboard goes back, now or when Pages
    /// has handled the Cmd+V.
    func giveBack() {
        dropWhatPagesWrote()
        guard let saved else { return }
        let isNewCopy = isNewCopy
        copyWasSent = false // from here on the user can copy in Pages
        if isNewCopy {
            Diag.log(.commit, .info, "a new copy is on the clipboard: it stays")
            return end()
        }
        if pasteMayComeLate {
            Diag.log(.commit, .notice, "Pages may still paste: the equation stays on the clipboard")
            waiting = Task { await waitForPages() }
            return
        }
        if !isThere(saved) { restore(saved) }
        restored = true
        if copyWaits, keysMayWait {
            waiting = Task { await waitForPages() } // its answer would replace the user's clipboard
            return
        }
        if waiting != nil { Diag.log(.commit, .notice, "Pages is done: the user's clipboard is back") }
        end()
    }

    /// The user's content is on the pasteboard.
    private func isThere(_ saved: PasteboardSnapshot) -> Bool {
        isBack && pasteboard.changeCount == ours && (saved.items.isEmpty || !isEmpty)
    }

    private func restore(_ saved: PasteboardSnapshot) {
        saved.restore(to: pasteboard)
        if !saved.items.isEmpty, isEmpty { // another program cleared it in the same moment
            Diag.log(.commit, .error, "the user's clipboard is not back: written again")
            saved.restore(to: pasteboard)
        }
        ours = pasteboard.changeCount
        fetched = ours
        written = nil
        isBack = true
    }

    private func end() {
        saved = nil
        written = nil
        restored = false
        isBack = false
        replaced = nil
        copyWasSent = false
        countOfTheCopy = nil
        waiting = nil
    }

    private func waitForPages() async {
        var look = QuietLook(quiet: quiet)
        var time = FreeTime()
        let watch = LiveSystem.input.watchMouse()
        defer { watch?.stop() }
        while !isNewCopy {
            let done = await handled(&look, at: time.now)
            // A new commit has the pasteboard now, also when it came before the first look here.
            if Task.isCancelled { return }
            if done {
                keysHandled()
                break
            }
            try? await time.pause(.milliseconds(250))
            if Task.isCancelled { return }
        }
        if Task.isCancelled { return }
        giveBack()
    }

    // MARK: Quit

    static var all: [ClipboardLoan] { Array(loans.values) }

    /// The app still has the user's clipboard.
    var isOut: Bool { saved != nil }

    /// Our app quits: the user's clipboard goes back in any case, now.
    func giveBackNow() {
        dropWhatPagesWrote()
        guard let saved else { return }
        waiting?.cancel()
        if !isNewCopy, !isThere(saved) { restore(saved) }
        end()
    }
}

/// The user's clipboard when the app quits while Pages still has to handle a paste.
@MainActor
public enum ClipboardAtQuit {
    /// The app still has the user's clipboard.
    public static var isNeeded: Bool { ClipboardLoan.all.contains(where: \.isOut) }

    /// Waits for Pages up to `limit`. After that the user's clipboard goes back all the same: with
    /// the app gone, nobody else has it.
    public static func giveBack() async { await giveBack(ClipboardLoan.all, within: .seconds(5)) }

    static func giveBack(_ loans: [ClipboardLoan], within limit: Duration) async {
        let clock = FreeTime.clock
        let end = clock.now + limit
        while loans.contains(where: \.isOut), clock.now < end { try? await clock.sleep(for: .milliseconds(50)) }
        for loan in loans { loan.giveBackNow() }
    }
}
