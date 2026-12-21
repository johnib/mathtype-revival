import AppKit
import Diagnostics

/// The user's clipboard while the app uses the pasteboard for Pages: kept from `borrow` to
/// `giveBack`.
///
/// A key posted to Pages cannot be taken back. A Cmd+V that Pages has not handled yet pastes
/// what is on the pasteboard when Pages gets to it, also long after the commit gave up. With
/// the user's clipboard back by then, their old text went into the document. So our equation
/// stays on the pasteboard until one of these:
/// - Pages has handled the Cmd+V: the user's clipboard goes back.
/// - Pages quit, and the key with it: the same.
/// - The user copied something: that stays, nothing goes back.
/// - The next use for Pages borrows again; it still has the user's clipboard to give back.
///
/// With no sign that Pages handled it, there is no time limit: a clipboard that is not back
/// does less harm than wrong text in the document.
///
/// One for each pasteboard, not for each editor: the next editor can open while a Cmd+V waits.
@MainActor
final class ClipboardLoan {
    private static var loans: [NSPasteboard.Name: ClipboardLoan] = [:]

    static func on(_ pasteboard: NSPasteboard) -> ClipboardLoan {
        if let loan = loans[pasteboard.name] { return loan }
        let loan = ClipboardLoan(pasteboard)
        loans[pasteboard.name] = loan
        return loan
    }

    /// How to ask the Pages that got the Cmd+V.
    struct Pages {
        var isRunning: @MainActor () -> Bool
        /// Answers Accessibility now. Asked first: a busy Pages takes the whole timeout of a
        /// read, and `hasSelection` runs on the main thread.
        var answers: @MainActor () async -> Bool
        var hasSelection: @MainActor () -> Bool?
        /// For a Cmd+V into Pages' equation dialog: the text there shows that Pages handled it.
        /// A selection or a caret in the document says nothing then.
        var pasted: (@MainActor () -> Bool)?
    }

    /// A Cmd+V sent to Pages, with no sign yet that Pages handled it.
    private struct Paste {
        var pages: Pages
        /// Our keys so far leave a selection (Shift+arrow), not a caret.
        var selects = false
        /// Pages showed something other than a selection since the Cmd+V. Only then does a
        /// selection come from our keys: in a mouse-tracking loop Pages answers Accessibility
        /// with the user's own selection, while its keys wait.
        var sawNoSelection = false
    }

    private let pasteboard: NSPasteboard
    private var saved: PasteboardSnapshot?
    /// The pasteboard's change count with our equation on it.
    private var equationCount: Int?
    private var paste: Paste?
    /// Waits for Pages after a `giveBack` that could not give back yet (tests await it).
    private(set) var waiting: Task<Void, Never>?
    /// How long Pages must answer, with a caret, before a Cmd+V with no Shift+arrow after it
    /// counts as handled. A Pages that was busy answers a moment before it handles the key.
    var quiet: Duration = .milliseconds(500)

    private init(_ pasteboard: NSPasteboard) { self.pasteboard = pasteboard }

    /// Pages may still paste what is on the pasteboard.
    var pasteMayComeLate: Bool { paste?.pages.isRunning() == true }

    /// Keeps the user's clipboard. Still not given back from before: that one, not our equation.
    func borrow() {
        waiting?.cancel()
        waiting = nil
        if saved != nil, equationCount == pasteboard.changeCount { return }
        saved = PasteboardSnapshot(pasteboard)
        equationCount = nil
    }

    /// Our equation is on the pasteboard now.
    func wroteEquation() { equationCount = pasteboard.changeCount }

    func sent(_ key: KeySender.Key, to pages: @autoclosure () -> Pages) {
        switch key {
        case .paste: paste = Paste(pages: pages())
        case .copy: break
        default: paste?.selects = key == .shiftLeft || key == .shiftRight
        }
    }

    /// Pages' selection was read. Pages handles keys in order: a selection from our Shift+arrow
    /// says that it handled the Cmd+V before it.
    func saw(selection: Bool?) {
        if selection != true { paste?.sawNoSelection = true }
        if selection == true, let p = paste, p.selects, p.sawNoSelection { paste = nil }
    }

    /// For a paste with its own sign (`Pages.pasted`): looks for it now. True: no Cmd+V waits.
    func lookForThePaste() async -> Bool {
        if let p = paste, let pasted = p.pages.pasted, await p.pages.answers(), !Task.isCancelled, pasted() { paste = nil }
        return paste == nil
    }

    /// Pages answered a Cmd+C: it handled the keys before it, and its copy is on the pasteboard.
    func pagesCopied() {
        paste = nil
        equationCount = nil
    }

    /// Pages cannot be asked: the paste counts as handled, as before.
    func assumeHandled() { paste = nil }

    /// The app is done with the pasteboard: the user's clipboard goes back, now or when Pages
    /// has handled the Cmd+V.
    func giveBack() {
        guard let saved else { return }
        if let equationCount {
            guard pasteboard.changeCount == equationCount else {
                Diag.log(.commit, .info, "a new copy is on the clipboard: it stays")
                return end()
            }
            if pasteMayComeLate {
                Diag.log(.commit, .notice, "Pages may still paste: the equation stays on the clipboard")
                waiting = Task { await waitForPages(equationCount) }
                return
            }
        }
        saved.restore(to: pasteboard)
        if waiting != nil { Diag.log(.commit, .notice, "Pages is done with the paste: the user's clipboard is back") }
        end()
    }

    private func end() {
        saved = nil
        equationCount = nil
        waiting = nil
    }

    private func waitForPages(_ count: Int) async {
        var quietSince: ContinuousClock.Instant?
        while let p = paste, p.pages.isRunning(), pasteboard.changeCount == count {
            if p.pages.pasted != nil {
                if await lookForThePaste() { break }
                if Task.isCancelled { return }
            } else {
                let answers = await p.pages.answers()
                if Task.isCancelled { return }
                let selected = answers ? p.pages.hasSelection() : nil
                saw(selection: selected)
                if answers, !p.selects, selected != true {
                    let since = quietSince ?? .now
                    quietSince = since
                    if ContinuousClock.now - since >= quiet { paste = nil }
                } else {
                    quietSince = nil
                }
                if paste == nil { break }
            }
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { return }
        }
        giveBack()
    }
}
