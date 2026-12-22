import AppKit
import EditorUI
import MathCore
import MathExport
import Diagnostics

public enum Pages {
    /// From /Applications/Pages Creator Studio.app/Contents/Info.plist.
    public static let bundleID = "com.apple.Pages"

    public static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    /// The version of the Pages at `bundleURL` (numbers only), for the traces (#319).
    public static func version(at bundleURL: URL?) -> AppVersion? {
        guard let url = bundleURL,
              let s = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { return nil }
        return AppVersion(s)
    }

    /// The language Pages shows its menus in, from its localizations and the user's
    /// preferred languages: English or another (#320). The app finds Pages' menus by their
    /// English titles.
    public static func uiLanguage(at bundleURL: URL?, preferred: [String]? = nil) -> PagesUILanguage? {
        guard let url = bundleURL, let bundle = Bundle(url: url), !bundle.localizations.isEmpty else { return nil }
        let first = Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: preferred).first
        return first.map { $0 == "en" || $0.hasPrefix("en-") || $0 == "English" ? .english : .other }
    }

    /// The App Store Pages, or the Creator Studio one ("Pages Creator Studio.app").
    public static func variant(at bundleURL: URL?) -> PagesVariant {
        bundleURL?.lastPathComponent.localizedCaseInsensitiveContains("Creator Studio") == true ? .creatorStudio : .pages
    }
}

/// The editor's host for Pages. Needs Accessibility permission (key events and AX).
///
/// Commit: RTFD + PDF on the pasteboard, Cmd+V (the picture and a U+200B after it), Left,
/// Shift+Left (selects the picture as text), Baseline Shift = -descent through AX (#1), Right,
/// Right (caret after the U+200B). The user's clipboard is put back afterwards, once Pages has
/// handled the Cmd+V (`ClipboardLoan`).
///
/// The U+200B stays after the picture with Baseline Shift 0: Pages gives text typed at a caret
/// the attributes of the character before it, so text typed after the equation, then or later,
/// takes the U+200B's 0 and not the picture's shift (#31, #133). The paste takes the attributes
/// of the character before the caret (not the caret's); when that brought a shift (the picture's
/// value before ours is not 0), the U+200B is selected and set to 0 too (#149). Two edits in
/// Pages: one Cmd+Z takes the shift back, the next the picture (#134).
///
/// Where the paste goes (`Target`):
/// - `.caret`: a new equation at the caret.
/// - `.selection`: edit again; Pages still has our picture selected as text (`selectedLength`
///   characters, with its U+200B). Right, then Backspace for each deletes it from the caret,
///   then the new one goes in there (no paste over the selection: it would take the old
///   picture's shift).
/// - `.object`: edit again; the picture is selected as an object (a click on it). A paste over
///   an object selection does nothing in Pages, so Delete removes it first and leaves the
///   caret in its place.
/// - `.lastInsert`: after a commit (File > Update) the caret is right after our picture and
///   its U+200B; Shift+Left twice selects them again, so the next commit replaces them. The caret is checked first
///   with Cmd+C: if the selection is not that picture (the user moved the caret), Right
///   puts the caret back and the commit goes in at the caret instead.
///
/// A selection is replaced or deleted only after Cmd+C showed our picture in it, in the same
/// commit. A commit that stops before or after that look leaves a `target` that the next commit
/// looks at again: Pages can handle a late Shift+arrow, or the user can click, in between. Once the
/// old picture is deleted, `target` is `.caret`, so a failed step does not delete again (#76).
@MainActor
public final class PagesHost: EquationHost {
    public enum Target: Equatable, Sendable { case caret, selection, object, lastInsert }

    public private(set) var app: NSRunningApplication
    public private(set) var target: Target
    /// `.selection`: how many characters are selected (the picture, and its U+200B if in).
    public private(set) var selectedLength: Int
    /// The equation read from the selected picture (edit again), else nil.
    public let original: Equation?
    public var keys: any KeySending = KeySender()
    public var shifter: any BaselineShifting = BaselineShifter()
    /// Tells when Pages has handled the keys before a Baseline Shift step (#114).
    public var selection: any SelectionReading = MenuSelectionReader()
    /// How long to wait for Pages to handle those keys.
    public var keysTimeout: TimeInterval = 8.0 // a long Pages stall took 5.5 s (#188)
    /// Holds the user's keys while we type into Pages; they go in after (#96).
    public var keyboardHold: any KeyboardHolding = KeyboardHold()
    /// The pasteboard used for the paste (the user's clipboard is put back on it).
    public var pasteboard: NSPasteboard = UserClipboard.pasteboard
    public var isTrusted: @MainActor () -> Bool = { AccessibilityPermission.isGranted }
    public var isRunning: @MainActor (NSRunningApplication) -> Bool = { !$0.isTerminated }
    /// Brings Pages to the front before the keys (nil: `activatePages`).
    public var activator: (@MainActor () async throws -> Void)?
    /// The PDF the last commit put in (for `.lastInsert`).
    private var lastInsertPDF: Data?
    /// The keys that select that picture from where the last commit stopped: two Shift+Left
    /// from the caret after its U+200B. A stop on the commit's last keys (another app came to
    /// the front, #218) leaves the picture selected, or the caret right after it, or its
    /// U+200B selected.
    static let selectFromAfter: [KeySender.Key] = [.shiftLeft, .shiftLeft]
    /// From a selection that ends after the U+200B (the picture and it, #231).
    static let selectWithItsZeroWidthSpace: [KeySender.Key] = [.right, .shiftLeft, .shiftLeft]
    var lastInsertSelect: [KeySender.Key] = selectFromAfter
    /// Nothing reached Pages since the editor opened (the editor kept the keyboard all the
    /// time): the clicked picture is still the selection, so the Cmd+C check before Backspace
    /// is skipped (it takes about 1.1 s for a picture, #170). Only for the first try: after it,
    /// Pages had the keyboard.
    public var selectionUnchanged = false
    /// Pages came to the front for a commit, a removal or a native insert before.
    private var pagesHadTheFront = false
    /// The open could not read Pages' selection (Pages busy, #169, or another program wrote to
    /// the clipboard each time it asked): something may be selected,
    /// maybe one of our pictures. The commit must not paste over it (#178).
    public var selectionUnknown = false
    /// The key that leaves an unknown selection without replacing it: Right (after it) for the
    /// user's selection (#178); Left (back to the caret) when the selection may be the
    /// character our look-ahead selected (#202).
    var unknownSelectionExit: KeySender.Key = .right
    /// Finds Pages again after it quit and came back (a crash and relaunch, #182).
    public var findPages: @MainActor () -> NSRunningApplication? = { Pages.running }
    /// Pages is the front app now (tests replace it). Every key of a commit or a removal goes
    /// only to Pages: a key posted with another app in front goes to that app (#191).
    public var pagesIsFront: @MainActor () -> Bool = { true }
    /// Our own app has the keyboard now (tests replace it).
    public var ourAppHasKeyboard: @MainActor () -> Bool = { KeyboardFocus.pid() == getpid() }
    /// How long to wait for the keyboard to go from the Fast Insert panel to Pages.
    public var keyboardTimeout: TimeInterval = 1.0
    public var editorTakesKeyboardBack: (@MainActor (_ hostHasFront: @MainActor () -> Bool) -> Bool)?
    /// The commit's moves (written as arrows in this file: Left is back, Right is forward in
    /// the text) go to Pages in text order, Control+B / Control+F, so they also select the
    /// picture in a right-to-left paragraph (#376). False: the arrow keys themselves.
    public var movesInTextOrder = true
    /// The paste was sent in this commit (for an honest error if Pages loses the front).
    private var pasteSent = false
    /// The PDF of this commit's paste.
    private var pastedPDF: Data?
    /// Tells when Pages shows a sheet or a dialog: keys would go into it, not the text (#180).
    public var dialogs: any DialogReading = PagesDialogReader()
    /// Whether Pages has a text insertion point (#449; tests replace it).
    public var textCaret: any TextCaretReading = MenuTextCaretReader()
    /// How long to wait for Pages to answer a Cmd+C.
    public var copyTimeout: TimeInterval = 1.0
    /// The same for the checks of the picture to replace (clicked, or after Update): right
    /// after Pages comes back to the front it took 1.2-1.3 s to answer (#132).
    public var objectCopyTimeout: TimeInterval = 3.0
    /// How long to wait for a late answer to a Cmd+C before the paste (#175).
    public var lateCopyTimeout: TimeInterval = 10.0
    /// The pasteboard change count before a Cmd+C that Pages has not answered yet. Pages
    /// handles keys in order: its late answer would replace our picture on the pasteboard
    /// just before our Cmd+V, and the paste put in a U+200B, not the equation (#175).
    private var unansweredCopy: Int?
    /// The user's clipboard, while the pasteboard is used for Pages.
    private var clipboard: ClipboardLoan { .on(pasteboard) }
    /// Pages answers Accessibility now. Asked off the main thread: a busy Pages takes the whole
    /// timeout, and the editor is open again by then.
    public var pagesAnswers: @Sendable (pid_t) async -> Bool = { await AXElement.appAnswers($0) }
    public var activationTimeout: TimeInterval = 2.0
    /// Time for Pages to finish the paste before the next keys. 0: Pages handles keys in
    /// order, and the steps after the paste wait for the selection state (#137, checked on
    /// screen: 6 commits in a row, all on the baseline).
    public var pasteSettle: TimeInterval = 0

    public init(app: NSRunningApplication, editing original: Equation? = nil, target: Target? = nil,
                selectedLength: Int = 1) {
        self.app = app
        self.original = original
        self.selectedLength = selectedLength
        self.target = target ?? (original == nil ? .caret : .selection)
        pagesIsFront = { [unowned self] in KeyboardFocus.pid() == self.app.processIdentifier }
        // The held keys go only to this Pages (also after a relaunch: `app` is read each
        // time) or to our own app (#186).
        if let hold = keyboardHold as? KeyboardHold {
            hold.isStartKey = KeyboardHold.isCommitKey
            hold.allowedFront = { [weak self] pid in
                pid == self?.app.processIdentifier || pid == ProcessInfo.processInfo.processIdentifier
            }
        }
    }

    public convenience init() throws {
        guard let app = Pages.running else { throw PagesBridgeError.pagesNotRunning }
        self.init(app: app)
    }

    public var returnTitle: String { "Close and Return to Pages" }

    public func load() -> Equation? { original }

    /// Its steps go on the running flow (Close and Return, Update, the test insert, #311);
    /// with none, the commit is its own.
    public func commit(_ pdf: EquationPDF) async throws {
        if let flow = Flow.current { return try await commitSteps(pdf, flow: flow) }
        // Its own trace: a test insert or a caller with no flow.
        let flow = Flow.begin(.commit)
        do {
            try await Flow.$current.withValue(flow) { try await commitSteps(pdf, flow: flow) }
            flow.end()
        } catch {
            flow.end(error: error)
            throw error
        }
    }

    private func commitSteps(_ pdf: EquationPDF, flow: Span) async throws {
        // Keys typed during the commit go in after it, at the caret after the picture (#96).
        // Released after the clipboard is back, so a held Cmd+V pastes the user's clipboard.
        // Also on the early errors: willCommit may have started the hold (#181).
        holdKeys()
        var failure: Error?
        do { try await commitWithKeysHeld(pdf, flow: flow) } catch { failure = error }
        let toEditor = await giveKeyboardBack()
        keyboardHold.release(toEditor: toEditor)
        let counts = keyboardHold.lastCounts
        if let c = counts {
            flow.set(.keyholdKept, .int(Telemetry.count(c.kept)))
            flow.set(.keyholdDroppedShortcuts, .int(Telemetry.count(c.droppedShortcuts)))
        }
        if let failure {
            // The editor gets its keys before the alert's sheet can take them.
            if toEditor, let counts, counts.kept > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            throw failure
        }
    }

    /// After a File > Update the editor takes the keyboard back; true: the held keys are for it.
    /// Not with another app in front: that app keeps the keyboard (#195), and the held keys go to
    /// no app. An app that comes to the front just after this: `EditorFocus`.
    private func giveKeyboardBack() async -> Bool {
        guard let editorTakesKeyboardBack else { return false }
        var taken = false
        let forEditor = editorTakesKeyboardBack {
            taken = pagesIsFront()
            return taken
        }
        // Fast Insert off: our app has to become the active one, which takes longer.
        if taken { await waitForKeyboard(activationTimeout) { ourAppHasKeyboard() } }
        return forEditor
    }

    /// The window server moves the keyboard between the editor and Pages a moment after we ask
    /// for it.
    private func waitForKeyboard(_ timeout: TimeInterval, _ there: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(timeout)
        while !there(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func commitWithKeysHeld(_ pdf: EquationPDF, flow: Span) async throws {
        defer {
            flow.step(nil)
            Diag.log(.commit, .notice, "commit times (ms): \(flow.stepTimes)")
        }
        // What the commit starts from (#320): closed tokens and flags only.
        flow.set(.commitTarget, .token(CommitTarget(target)))
        flow.set(.selectionUnknown, .bool(selectionUnknown))
        flow.set(.baselinePath, .token(BaselinePath.none))
        pasteSent = false
        do {
            try await commitBody(pdf, flow: flow)
            flow.set(.commitPasted, .bool(pasteSent))
        } catch {
            // The step that failed carries the error, and the root its AX step (#320).
            flow.set(.commitPasted, .bool(pasteSent))
            flow.failStep(error)
            if let e = error as? PagesBridgeError {
                if let s = e.axStep { flow.set(.axStep, .token(s)) }
                if let a = e.axErrorCode { flow.set(.axError, .int(a)) }
            }
            throw error
        }
    }

    private func commitBody(_ pdf: EquationPDF, flow: Span) async throws {
        let relaunched = !isRunning(app)
        try usePagesThatRuns()
        flow.set(.pagesRelaunched, .bool(relaunched))
        flow.setPages(version: Pages.version(at: app.bundleURL), variant: Pages.variant(at: app.bundleURL))
        if let language = Pages.uiLanguage(at: app.bundleURL) { flow.set(.pagesUILanguage, .token(language)) }
        let trusted = isTrusted()
        flow.set(.axGranted, .bool(trusted))
        guard trusted else { throw PagesBridgeError.noAccessibilityPermission }
        flow.step(.front)
        clipboard.borrow()
        defer { clipboard.giveBack() }
        try await bringPagesToFront()
        try refuseIfPagesShowsADialog()
        try await refuseIfPagesHasNoTextCaret()
        flow.step(.select)
        // Keys that change the selection before the paste: the old picture's select or
        // delete (any target but a caret), or the Right past an unknown selection. Only then
        // is a caret expected.
        let replacing = target != .caret
        try await selectTarget()
        flow.step(.caret)
        try await deleteSelection()
        let movedPast = try await keepAnUnknownSelection()
        let movedSelection = replacing || movedPast
        // A caret: the old picture is gone, or there was none. Pages still busy with those
        // keys: stop, nothing pasted. Going on put the paste and the shift on the old
        // selection, and the edit was lost without a word (#188).
        // A new equation over the user's own selection (text) keeps it: the paste replaces
        // it, there is no caret to wait for.
        if movedSelection, try await waitForSelection(false) == false {
            try stopIfThePasteMayComeLate()
            target = .caret
            selectionUnknown = true
            throw PagesBridgeError.keysNotHandled
        }
        // No reset at the caret: the paste takes the attributes of the character before the
        // caret, not the caret's (checked on screen, #149). A shift it brings is cleared from the
        // U+200B below.
        flow.step(.paste)
        // No Cmd+C of ours may still be waiting for Pages: its answer would replace the
        // picture on the pasteboard just before the paste (#175).
        try await settleCopies()
        try refuseIfPagesShowsADialog()
        EquationClipboard.write(pdf, to: pasteboard)
        clipboard.wroteEquation()
        pastedPDF = pdf.data
        lastInsertSelect = Self.selectFromAfter
        try sendToPages(.paste)
        try await Task.sleep(for: .seconds(pasteSettle))
        // The caret is after the U+200B: Left, then Shift+Left selects the picture. The paste
        // not handled in time: its result is not known, say so (#188).
        guard try await waitForSelection(false) != false else {
            pasteNotConfirmed(pdf)
            throw PagesBridgeError.insertNotConfirmed
        }
        flow.step(.default)
        // A sheet that came up during the paste took the keys: the paste may not be in, and
        // the next keys would go into the sheet too (#180).
        if dialogs.showsDialog(pid: app.processIdentifier) == true {
            Diag.log(.commit, .error, "Pages showed a dialog during the paste")
            target = .caret
            throw PagesBridgeError.pagesShowedDialogDuringInsert
        }
        // The paste takes the shift of the text before (#149), the picture and its U+200B
        // both. Use Default on the two together, then Lower on the picture alone: the U+200B
        // is reset with no extra Cmd+Z step. The menu cannot tell the shift before, so a
        // reset only when it was not 0 never ran (#231).
        try sendAfterThePicture(.shiftLeft, leaves: Self.selectWithItsZeroWidthSpace)
        try sendAfterThePicture(.shiftLeft, leaves: Self.selectWithItsZeroWidthSpace)
        var inherited = false
        // The selection after the paste seen: Pages handled the paste (it handles keys in
        // order), the picture is in (#242).
        var pictureIn = false
        do {
            try await waitForTheSelectionAfterThePaste(pdf)
            pictureIn = true
            let reset = try shifter.reset(pid: app.processIdentifier)
            Diag.log(.baseline, .info, "baseline of the picture and its U+200B: \(reset)")
            flow.step(.selectPicture)
            try sendAfterThePicture(.right, leaves: Self.selectFromAfter)
            try sendAfterThePicture(.left, leaves: [.shiftLeft])
            try sendAfterThePicture(.shiftLeft, leaves: [])
            try await waitForTheSelectionAfterThePaste(pdf)
            flow.step(.baseline)
            let r = try shifter.applyFromDefault(points: -pdf.descent, pid: app.processIdentifier)
            flow.set(.baselinePath, .token(r.after.hasSuffix("(menu)") ? BaselinePath.menu : .popover))
            flow.step(nil)
            Diag.log(.baseline, .info, "baseline shift on the picture: \(r.before) -> \(r.after)")
            inherited = (BaselineShifter.parse(r.before) ?? 0) != 0
        } catch let e as PagesBridgeError where e == .insertNotConfirmed || e.isLostFront {
            // No more keys: Pages is busy, or another app is in front. The next close checks
            // with Cmd+C from where the keys stopped (`lastInsertSelect`).
            pasteNotConfirmed(pdf)
            guard pictureIn else { throw e }
            throw PagesBridgeError.insertedButNotFinished(stage: .baseline, cause: e)
        } catch {
            // The picture is in; do not leave it selected (the next key would replace it). Right
            // until the caret is after its U+200B.
            if lastInsertSelect == [] { try? sendAfterThePicture(.right, leaves: [.shiftLeft]) }
            if lastInsertSelect != Self.selectFromAfter { try? sendAfterThePicture(.right, leaves: Self.selectFromAfter) }
            target = .lastInsert
            lastInsertPDF = pdf.data
            throw PagesBridgeError.insertedButNotFinished(stage: .baseline, cause: error as? PagesBridgeError)
        }
        // The picture is in, on the baseline. Another app in front now: stop (#191), but it is
        // in, and the next close replaces it from where the keys stopped (#218).
        target = .lastInsert
        lastInsertPDF = pdf.data
        lastInsertSelect = []
        do {
            try await finishAfterTheShift(inherited: inherited)
        } catch let e as PagesBridgeError where e.isLostFront {
            target = .lastInsert
            lastInsertPDF = pdf.data
            throw PagesBridgeError.insertedButNotFinished(stage: .lastStep, cause: e)
        }
    }

    /// The keys after the picture's shift: the caret after the picture and its U+200B.
    private func finishAfterTheShift(inherited: Bool) async throws {
        // Right: the caret after the picture; Right: after the U+200B (its shift is 0).
        try sendAfterThePicture(.right, leaves: [.shiftLeft])
        if inherited {
            // The paste took a shift from the text before (the picture's "before" was not 0): the
            // U+200B has it too, and the text typed after it would take it, then the next
            // equation (#149). Select the U+200B and set 0.
            try sendAfterThePicture(.shiftRight, leaves: [.left, .shiftLeft])
            do {
                guard try await waitForSelection(true) != false else {
                    throw PagesBridgeError.axTimeout(.zeroWidthSpaceSelect)
                }
                let r = try shifter.apply(points: 0, pid: app.processIdentifier)
                Diag.log(.baseline, .info, "baseline shift on the U+200B: \(r.before) -> \(r.after)")
            } catch let e as PagesBridgeError where e.isLostFront {
                throw e
            } catch {
                try? sendAfterThePicture(.right, leaves: Self.selectFromAfter)
                throw PagesBridgeError.insertedButNotFinished(stage: .zeroWidthSpaceShift,
                                                              cause: error as? PagesBridgeError)
            }
        }
        try sendAfterThePicture(.right, leaves: Self.selectFromAfter)
    }

    /// The shift must go on the selection, not on the caret before Shift+Left is handled.
    private func waitForTheSelectionAfterThePaste(_ pdf: EquationPDF) async throws {
        switch try await waitForSelection(true) {
        case false:
            // Pages did not handle Shift+Left: maybe not the paste either. Not known (#191).
            pasteNotConfirmed(pdf)
            throw PagesBridgeError.insertNotConfirmed
        case nil:
            try await Task.sleep(for: .milliseconds(100)) // cannot tell: give it time
            clipboard.assumeHandled()
        case true: break
        }
    }

    /// A key after the picture is in; `select` selects the picture from where it leaves the
    /// caret (#218).
    private func sendAfterThePicture(_ key: KeySender.Key, leaves select: [KeySender.Key]) throws {
        try sendToPages(key)
        lastInsertSelect = select
    }

    /// The paste was sent, its result is not known: the next commit checks with Cmd+C whether
    /// our picture is before the caret (`.lastInsert`) and replaces it only then, so it never
    /// goes in twice and never replaces anything else.
    func pasteNotConfirmed(_ pdf: EquationPDF) {
        target = .lastInsert
        lastInsertPDF = pdf.data
    }

    /// The last commit's paste still waits in Pages, and the keys just sent (Shift+Left twice)
    /// after it: they will select that picture. Not "the caret moved": the next close checks for
    /// it from there, else it added a second equation.
    private func stopIfThePasteMayComeLate() throws {
        guard clipboard.pasteMayComeLate else { return }
        Diag.log(.commit, .error, "the last paste may still come: stop")
        target = .lastInsert
        lastInsertSelect = Self.selectWithItsZeroWidthSpace
        throw PagesBridgeError.insertNotConfirmed
    }

    /// Sends `key` to Pages, only while Pages is the front app. With another app in front the
    /// key would go there (the user switched apps right after Cmd+W, #191): stop instead.
    func sendToPages(_ key: KeySender.Key) throws {
        try stopIfPagesLostTheFront()
        let posted = movesInTextOrder ? key.inTextOrder : key
        // To Pages' process only, never to the front app (#191).
        if let k = keys as? KeySender { try k.posting(to: app.processIdentifier).send(posted) } else { try keys.send(posted) }
        if key == .paste { pasteSent = true }
        clipboard.sent(key, to: pagesToAsk)
    }

    private func stopIfPagesLostTheFront() throws {
        guard !pagesIsFront() else { return }
        Diag.log(.commit, .error, "Pages is no longer in front: stop")
        if pasteSent { target = .lastInsert; lastInsertPDF = pastedPDF } // checked next time
        throw PagesBridgeError.pagesLostFront(pasted: pasteSent)
    }

    private var pagesToAsk: ClipboardLoan.Pages {
        let app = app, isRunning = isRunning, answers = pagesAnswers, selection = selection
        return .init(isRunning: { isRunning(app) }, answers: { await answers(app.processIdentifier) },
                     hasSelection: { selection.hasSelection(pid: app.processIdentifier) })
    }

    /// Pages quit since the editor opened: use the Pages that runs now, if any. Its document
    /// came back from a restore, so our old picture and selection are not known there: the
    /// equation goes in at its caret, after any selection (#182).
    func usePagesThatRuns() throws {
        guard !isRunning(app) else { return }
        guard let now = findPages(), isRunning(now) else { throw PagesBridgeError.pagesNotRunning }
        Diag.log(.commit, .notice, "Pages was relaunched (pid \(app.processIdentifier) -> \(now.processIdentifier)): insert at its caret")
        app = now
        target = .caret
        lastInsertPDF = nil
        selectionUnknown = true
    }

    /// With no text insertion point in Pages (nothing selected, after Esc), a paste goes in as
    /// a floating object in the middle of the page (#449): stop before any key. A clicked picture
    /// (`.object`) has the focus on the picture, not in text. No answer: go on as before.
    ///
    /// Pages also says "no insertion point" while it is not the active app, or not yet again
    /// after it comes to the front. So a "no" counts only when Pages repeats it, in front before
    /// and after each read.
    func refuseIfPagesHasNoTextCaret() async throws {
        guard target != .object, textCaret.hasTextFocus(pid: app.processIdentifier) == false else { return }
        for _ in 1...3 {
            try await Task.sleep(for: .milliseconds(50))
            try stopIfPagesLostTheFront()
            guard textCaret.hasTextFocus(pid: app.processIdentifier) == false else { return }
            try stopIfPagesLostTheFront()
        }
        Diag.log(.commit, .error, "Pages has no text insertion point: nothing pasted")
        throw PagesBridgeError.noTextCaret
    }

    /// A sheet or dialog in Pages (its close sheet after a Cmd+W, #180) takes the keys: then
    /// nothing is sent and the equation stays in the editor.
    func refuseIfPagesShowsADialog() throws {
        guard dialogs.showsDialog(pid: app.processIdentifier) == true else { return }
        Diag.log(.commit, .error, "Pages shows a dialog: nothing pasted")
        throw PagesBridgeError.pagesShowsDialog
    }

    /// The open could not read the selection (#178): read it now. A selection stays: Right
    /// puts the caret after it and the equation goes in there. No answer at all: nothing is
    /// pasted (`noCopyAnswer`), the equation stays in the editor.
    /// True when it sent Right.
    @discardableResult
    func keepAnUnknownSelection() async throws -> Bool {
        guard selectionUnknown, target == .caret else { return false }
        let pid = app.processIdentifier
        let end = ContinuousClock.now + .seconds(lateCopyTimeout)
        var selected = selection.hasSelection(pid: pid)
        while selected == nil, selection.canRead, ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(20))
            selected = selection.hasSelection(pid: pid)
        }
        switch selected {
        case true?:
            Diag.log(.commit, .info, "a selection not known: leave it, nothing replaced")
            try sendToPages(unknownSelectionExit)
            selectionUnknown = false
            unknownSelectionExit = .right
            return true
        case false?:
            break
        case nil:
            guard !selection.canRead else {
                Diag.log(.commit, .error, "Pages did not answer: nothing pasted")
                throw PagesBridgeError.noCopyAnswer
            }
        }
        selectionUnknown = false
        unknownSelectionExit = .right
        return false
    }

    /// Pages lost the front in the middle of the old picture's delete or look-ahead (#202), or did
    /// not handle the look-ahead's Shift+Right:
    /// Pages may have a caret or the character after it selected. The next commit reads the
    /// selection and takes the caret back (Left) before it pastes, so it never replaces or
    /// deletes the user's text.
    func lostFrontWithALookAheadSelection() {
        target = .caret
        selectionUnknown = true
        unknownSelectionExit = .left
    }

    /// `.selection`: Right, then Backspace for each selected character, from the caret.
    /// Backspace on the selection made Pages' smart delete take the space before it too
    /// (#109), and a paste over it took the old picture's shift.
    func deleteSelection() async throws {
        guard target == .selection else { return }
        do {
            try sendToPages(.right)
        } catch {
            // Still selected; the next commit looks at it again, as after an Update.
            if lastInsertPDF != nil { target = .lastInsert }
            throw error
        }
        // Pages lost the front from here on: the caret is no longer on the old selection, a
        // retry's Right and Backspace would delete the user's next character (#202).
        do {
            try await deleteAfterRight()
        } catch let e as PagesBridgeError where e.isLostFront {
            lostFrontWithALookAheadSelection()
            throw e
        }
        target = .caret
    }

    private func deleteAfterRight() async throws {
        // Only the picture was selected: its U+200B may follow. Look now, with the caret right
        // after the picture (a stable anchor): after the Backspace, at the end of the document
        // the caret went back before the letter in front of the picture, and the look's Left
        // put the paste there (#179).
        if selectedLength < 2 { try await dropZeroWidthSpaceAhead(pictureBefore: true) }
        for _ in 0..<max(selectedLength, 1) { try sendToPages(.backspace) }
    }

    /// Shift+Right and Cmd+C on the character after the caret; its U+200B is deleted.
    /// - one U+200B: Right, Backspace.
    /// - one character + U+200B: at the end of the document, Shift+Right over a last U+200B
    ///   takes the character before it too (#187). It is still that U+200B: Right, Backspace,
    ///   and the caret is where it was.
    /// - anything else: Left takes the caret back (the left edge of the selection); with our
    ///   picture in it (`pictureBefore`), nothing is deleted: `selectionChanged`.
    /// - nothing selected (end of the text): the caret stays there.
    /// Returns true when the U+200B was deleted. The log has counts only (#189).
    @discardableResult
    func dropZeroWidthSpaceAhead(pictureBefore: Bool) async throws -> Bool {
        let start = ContinuousClock.now
        try sendToPages(.shiftRight)
        do {
            return try await checkAhead(pictureBefore: pictureBefore, start: start)
        } catch let e as PagesBridgeError where e.isLostFront {
            // The character after the caret may still be selected (#202).
            lostFrontWithALookAheadSelection()
            throw e
        }
    }

    private func checkAhead(pictureBefore: Bool, start: ContinuousClock.Instant) async throws -> Bool {
        if try await waitForSelection(true) == false {
            if try await isAtTheEndOfTheText() { return false }
            // Handled late, the Shift+Right selects the character after the caret, which can be the
            // user's: no Backspace and no paste now, and the next commit looks first.
            if pictureBefore {
                target = .lastInsert
                lastInsertSelect = Self.selectWithItsZeroWidthSpace
            } else {
                lostFrontWithALookAheadSelection()
            }
            throw PagesBridgeError.keysNotHandled
        }
        // The first Cmd+C after Pages comes to the front can take over a second (#132).
        let answer: PagesCopy.Answer<[Unicode.Scalar]>
        do {
            answer = try await copy(timeout: objectCopyTimeout) { Array(Self.copiedText($0).unicodeScalars) }
        } catch let e as PagesBridgeError where !e.isLostFront {
            try leaveTheLookAhead(pictureBefore: pictureBefore)
            throw e
        }
        var copied = false
        var text: [Unicode.Scalar] = []
        switch answer {
        case .read(let t): (copied, text) = (true, t)
        case .none: break
        case .unclear:
            // The old picture is gone already: the new one goes in here all the same. At worst its
            // old U+200B stays, which nobody sees.
            guard pictureBefore else { break }
            try leaveTheLookAhead(pictureBefore: true)
            throw PagesBridgeError.clipboardChanged
        }
        let zw = EquationClipboard.zeroWidthSpace.unicodeScalars.first!
        let isZW = text == [zw] || (text.count == 2 && text[1] == zw && text[0] != zw)
        Diag.log(.commit, .info, "U+200B check: \(Self.ms(since: start)) ms, copied: \(copied), \(text.count) characters, U+200B: \(isZW ? "yes" : "no")")
        if isZW {
            try sendToPages(.right)
            try sendToPages(.backspace)
            Diag.log(.commit, .info, "the old picture's U+200B removed")
            return true
        }
        if pictureBefore, text.contains("\u{FFFC}") {
            Diag.log(.commit, .error, "the selection in Pages is not what was expected: nothing deleted")
            lostFrontWithALookAheadSelection()
            throw PagesBridgeError.selectionChanged
        }
        try sendToPages(.left)
        return false
    }

    /// The look-ahead's Shift+Right gave no selection: there is no text after the caret, or Pages
    /// has not handled the key yet. Shift+Left tells: at the end of the text it selects the
    /// character before the caret, and the Cmd+C after it is answered. Else it takes the late
    /// selection back. True: at the end, and the caret is there again.
    private func isAtTheEndOfTheText() async throws -> Bool {
        guard selection.hasSelection(pid: app.processIdentifier) == false else { return false }
        try sendToPages(.shiftLeft)
        guard try await waitForSelection(true) == true else { return false }
        do {
            guard case .read = try await copy(timeout: objectCopyTimeout, read: { _ in }) else { return false }
        } catch let e as PagesBridgeError where !e.isLostFront {
            return false
        }
        try sendToPages(.right)
        return true
    }

    /// No clear answer to the look-ahead's Cmd+C, and nothing more is deleted. With the picture
    /// before it, what is selected is most likely its U+200B: Right puts the caret after it, and
    /// the next commit looks from there for the picture. Else Left: the caret is where it was.
    private func leaveTheLookAhead(pictureBefore: Bool) throws {
        try sendToPages(pictureBefore ? .right : .left)
        if pictureBefore {
            target = .lastInsert
            lastInsertSelect = Self.selectFromAfter
        } else {
            target = .caret
            selectionUnknown = true
        }
    }

    /// The old picture is gone and the caret is where it was: if its U+200B follows, delete it
    /// too, so the new picture's U+200B is the only one (#141). Shift+Right, Cmd+C: a U+200B
    /// alone is deleted (Right, Backspace); any other character stays (Left puts the caret
    /// back). Nothing selected (end of the text) or no answer: nothing to do.
    func dropZeroWidthSpaceAfterCaret() async throws {
        try await dropZeroWidthSpaceAhead(pictureBefore: false)
    }

    /// The copied text (rich text when there, else plain), for the log.
    static func copiedText(_ pb: NSPasteboard) -> String {
        let rich = [flatRTFD, .rtfd].lazy.compactMap { pb.data(forType: $0) }
            .compactMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }.first
        return rich?.string ?? pb.string(forType: .string) ?? ""
    }

    /// The copied text is one U+200B.
    static func isOnlyZeroWidthSpace(_ pb: NSPasteboard) -> Bool {
        let rich = [flatRTFD, .rtfd].lazy.compactMap { pb.data(forType: $0) }
            .compactMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }.first
        return (rich?.string ?? pb.string(forType: .string)) == EquationClipboard.zeroWidthSpace
    }

    /// Waits until Pages has a selection (`want` true) or a caret (false): the keys sent
    /// before are handled. nil when the state cannot be read (the step goes on as before),
    /// false on timeout.
    func waitForSelection(_ want: Bool) async throws -> Bool? {
        let pid = app.processIdentifier
        let end = ContinuousClock.now + .seconds(keysTimeout)
        while true {
            let now = selection.hasSelection(pid: pid)
            clipboard.saw(selection: now)
            // No answer at all (no Accessibility): go on as before. No answer now (Pages busy,
            // #188): keep asking; Pages has not handled the keys yet.
            if now == nil, !selection.canRead { return nil }
            if now == want { return true }
            guard ContinuousClock.now < end else {
                Diag.log(.commit, .error, "Pages did not handle the keys in time (selection: \(now.map { "\($0)" } ?? "no answer"), expected \(want))")
                return false
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// The editor closed with an empty equation: delete our picture, as MathType deletes an
    /// equation whose window closes empty (#85). `selectTarget` finds it: after File > Update
    /// (`.lastInsert`) Shift+Left and a Cmd+C check, then Backspace; edit again: Backspace on
    /// the selected picture. If the caret moved since Update, or there is no picture of ours
    /// (`.caret`), nothing is deleted.
    /// Holds the user's keys from the Cmd+W (or Update) on: the close gives Pages the front
    /// before the commit task runs, and a key typed in that moment went in before the picture or
    /// was lost (#181). The commit or removal releases it.
    public func willCommit(closing: Bool) {
        announcedHolds += 1
        keyboardHold.hold(keepAppKeys: closing)
    }

    public func editorHasKeyboard(_ has: Bool) {
        if has { keyboardHold.arm() } else { keyboardHold.disarm() }
    }

    /// Holds started by `willCommit` that no commit or removal has taken yet. Each commit or
    /// removal takes one (or holds itself) and releases it, so the hold of a File > Update
    /// lasts through a close's commit queued behind it (#203).
    private var announcedHolds = 0

    /// The hold for one commit or removal: `willCommit`'s, else a new one. Release it once.
    private func holdKeys() {
        if announcedHolds > 0 { announcedHolds -= 1 } else { keyboardHold.hold() }
    }

    public func removeEquation() async throws {
        holdKeys()
        defer { keyboardHold.release() }
        Flow.current?.set(.commitTarget, .token(CommitTarget(target)))
        Flow.current?.set(.axGranted, .bool(isTrusted()))
        guard target != .caret else {
            Diag.log(.commit, .notice, "empty equation: nothing of ours to remove")
            return
        }
        try usePagesThatRuns()
        guard target != .caret else { return } // a new Pages: our picture is not known there
        guard isTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
        clipboard.borrow()
        defer { clipboard.giveBack() }
        try await bringPagesToFront()
        let deleted = try await selectTarget() // .object: deleted here
        if target == .selection {
            try await deleteSelection()
        } else if !deleted {
            try stopIfThePasteMayComeLate()
            Diag.log(.commit, .notice, "empty equation: our picture is not at the caret, nothing removed")
            return
        }
        lastInsertPDF = nil
        Diag.log(.commit, .notice, "empty equation: picture removed")
    }

    /// Finds the old picture and looks at it with Cmd+C. Then it is selected as text (`target` is
    /// `.selection`), or deleted (`.object`), or left as it is, with the caret for the new one
    /// (`.caret`). So a commit or a native insert that fails after this does not send the key again
    /// into the user's text (#76). When this throws, `target` makes the next commit look again.
    /// Uses `pasteboard`; the caller restores it.
    ///
    /// `.lastInsert`: Shift+Left, then Cmd+C must give the picture the last commit put in.
    /// If not (the user clicked elsewhere in Pages, #79), Right puts the caret back and the
    /// commit goes in at the caret.
    ///
    /// `.object`, `.selection` (edit again): Cmd+C must give the picture that was selected at the
    /// open, the same way (#97). With no selection the commit goes in at the caret; with another
    /// selection nothing is sent and `selectionChanged` is thrown (the next commit goes in after
    /// that selection).
    /// Returns true when the old picture was deleted here (`.object`).
    @discardableResult
    func selectTarget(lookAgain: Bool = true) async throws -> Bool {
        switch target {
        case .lastInsert:
            // The picture and its U+200B; or only the picture, from where the last commit
            // stopped (#218): its U+200B is then deleted after it (`deleteSelection`).
            var select = lastInsertSelect
            // The last commit's keys leave a selection, and there is none: the user clicked, or
            // Pages has not handled the keys yet, or it threw them away (a mouse button down on one
            // of its controls). A key that takes the selection back would move the caret, past the
            // end of the line.
            if selection.canRead, selection.hasSelection(pid: app.processIdentifier) != true {
                select = select.isEmpty ? Self.selectFromAfter : select.filter { $0 == .shiftLeft }
            }
            let moves = select.filter { $0 == .shiftLeft }
            for key in select {
                try sendToPages(key)
                // From here until the Cmd+C shows our picture, the selection can be the user's text.
                lastInsertSelect = moves.isEmpty ? [] : [.right] + moves
            }
            // Nothing selected (the caret is at the start of the text): not our picture.
            if try await waitForSelection(true) == false {
                try stopIfThePasteMayComeLate()
                try stopIfPagesIsBusy()
                Diag.log(.commit, .info, "the caret moved since the last commit: insert at the caret")
                // Does nothing at the start of the text. But Pages can answer and still not have
                // handled the Shift+Left: the paste must not go over what that selects.
                if !moves.isEmpty { try sendToPages(.left) }
                target = .caret
                return false
            }
            // Pages can take over a second to answer right after it comes to the front (#132).
            let found: (equation: Equation?, hasMore: Bool, end: [Unicode.Scalar])
            do {
                found = try await copy(timeout: objectCopyTimeout) {
                    (PagesSelection.equationPDF(on: $0)?.contents.equation, Self.hasMoreThanThePicture($0),
                     Array(Self.copiedText($0).unicodeScalars.suffix(2)))
                }.value()
            } catch let error as PagesBridgeError where !error.isLostFront {
                Diag.log(.commit, .error, "no clear answer to Cmd+C: nothing changed")
                try sendToPages(.right)
                // Right leaves the caret at the selection's end: after the U+200B, or right
                // after the picture (#218).
                lastInsertSelect = moves == Self.selectFromAfter ? Self.selectFromAfter : [.shiftLeft]
                throw error
            }
            let last = lastInsertPDF.flatMap(PDFReader.read)?.equation ?? original
            // Our picture at the end of a selection that is too long: Pages handled more or fewer
            // keys of the last commit than it seemed. Look once more, from that end: "the caret
            // moved" would put a second equation in.
            if lookAgain, last != nil, found.equation == last, found.hasMore,
               found.end.last == "\u{FFFC}" || found.end == ["\u{FFFC}", "\u{200B}"] {
                try sendToPages(.right)
                lastInsertSelect = found.end.last == "\u{FFFC}" ? [.shiftLeft] : Self.selectFromAfter
                return try await selectTarget(lookAgain: false)
            }
            guard last != nil, found.equation == last, !found.hasMore else {
                Diag.log(.commit, .info, "the caret moved since the last commit: insert at the caret")
                try sendToPages(.right)
                target = .caret
                return false
            }
            selectedLength = moves == Self.selectFromAfter ? 2 : 1
            target = .selection
        case .selection where selectionUnchanged: break
        case .object where selectionUnchanged:
            target = .caret
            try sendBackspaceOnTheClickedPicture()
            try await dropZeroWidthSpaceAfterCaret()
            return true
        case .object, .selection:
            // A caret (Edit > Copy off): the user clicked into the text; insert there.
            if try await waitForSelection(true) == false {
                try stopIfPagesIsBusy()
                Diag.log(.commit, .info, "the picture is no longer selected (a caret): insert at the caret")
                target = .caret
                return false
            }
            // Cmd+C first: Backspace must only delete our picture (#97). Pages can take
            // over a second to answer right after it comes to the front (#132). Without an
            // answer nothing is pasted: a paste over the selected picture makes a floating copy.
            let copyStart = ContinuousClock.now
            let answer = try await copy(timeout: objectCopyTimeout) {
                (picture: PagesSelection.equationPDF(on: $0), hasMore: Self.hasMoreThanThePicture($0),
                 characters: Self.selectedCharacters($0))
            }
            Diag.log(.commit, .info, "selected picture check: Cmd+C answered in \(Self.ms(since: copyStart)) ms")
            let copied = try answer.value() // no clear answer: nothing changed
            let asObject = target == .object
            guard let found = copied.picture, found.isObjectSelection == asObject, found.contents.equation == original,
                  asObject || !copied.hasMore else {
                Diag.log(.commit, .error, "the selection in Pages changed: nothing deleted")
                target = .caret
                selectionUnknown = true // the next commit must not paste over it
                throw PagesBridgeError.selectionChanged
            }
            guard asObject else {
                selectedLength = copied.characters
                return false
            }
            target = .caret
            try sendBackspaceOnTheClickedPicture()
            try await dropZeroWidthSpaceAfterCaret()
            return true
        case .caret: break
        }
        return false
    }

    /// Backspace on the clicked picture. Pages lost the front: nothing was sent, the picture
    /// is still selected; the retry must delete it, not paste over it (#202).
    private func sendBackspaceOnTheClickedPicture() throws {
        do {
            try sendToPages(.backspace)
        } catch let e as PagesBridgeError where e.isLostFront {
            target = .object
            throw e
        }
    }

    /// After a wait for a selection that did not come. Pages did not answer, or it handles the keys
    /// only now: that is not "nothing is selected". Nothing is pasted, and `target` stays.
    private func stopIfPagesIsBusy() throws {
        guard selection.hasSelection(pid: app.processIdentifier) != false else { return }
        throw PagesBridgeError.keysNotHandled
    }

    static func ms(since t: ContinuousClock.Instant) -> Int { Int((ContinuousClock.now - t) / .milliseconds(1)) }

    /// Cmd+C on `pasteboard`; `read` gets Pages' answer from it. With no answer in `timeout` it
    /// waits for a late one, so that decides too and cannot land on our paste (#175).
    func copy<Value>(timeout: TimeInterval,
                     read: @MainActor (NSPasteboard) -> Value) async throws -> PagesCopy.Answer<Value> {
        // The late answer to a Cmd+C of the last commit is not the answer to this one.
        try await settleCopies()
        return try await PagesCopy(keys: FrontGuardedKeys(host: self), pasteboard: pasteboard, timeout: timeout,
                                   settle: { [self] start in
                                       unansweredCopy = start
                                       return try await settleCopies()
                                   },
                                   answered: { [clipboard] in clipboard.pagesCopied() }).ask(read)
    }

    /// Waits until a Cmd+C with no answer is answered late, or Pages shows it will not answer
    /// (it answers AX again, so it has handled the keys before, and still no copy). True when
    /// the late answer came: the pasteboard has Pages' copy. Throws `noCopyAnswer` when Pages
    /// stays busy past `lateCopyTimeout`: then nothing may be pasted (#175).
    @discardableResult
    func settleCopies() async throws -> Bool {
        guard let start = unansweredCopy else { return false }
        let answered: Bool
        do {
            answered = try await PagesCopy.settle(on: pasteboard, since: start, pid: app.processIdentifier,
                                                  selection: selection, limit: lateCopyTimeout)
        } catch let e as PagesBridgeError {
            Diag.log(.commit, .error, "Pages did not answer a Cmd+C: nothing pasted")
            throw e
        }
        unansweredCopy = nil
        if answered {
            clipboard.pagesCopied()
            Diag.log(.commit, .info, "a late Cmd+C answer came in")
        }
        return answered
    }

    func bringPagesToFront() async throws {
        if pagesHadTheFront { selectionUnchanged = false }
        pagesHadTheFront = true
        if let activator { try await activator() } else { try await activatePages() }
        // Fast insert: our panel may still have the keyboard for a moment, with Pages the active
        // app. A third app is not waited for: `sendToPages` stops.
        await waitForKeyboard(keyboardTimeout) { pagesIsFront() || !ourAppHasKeyboard() }
    }

    /// Activates Pages and waits until it is the front app.
    public func activatePages() async throws {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return }
        Activation.yieldAndActivate(app)
        let end = ContinuousClock.now + .seconds(activationTimeout)
        while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
            guard ContinuousClock.now < end else { throw PagesBridgeError.pagesNotFrontmost }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    // MARK: Edit again

    /// Reads the equation selected in Pages (Pages must be in front): Cmd+C, then our PDF
    /// from the pasteboard. Only a selected picture (clicked, or selected as text) is edited.
    /// A plain caret, even right after one of our pictures, gives nil: a new equation at the
    /// caret, as in MathType (#123).
    /// Returns a host that replaces the picture, or nil (no equation selected). The selection
    /// is left on the picture. The clipboard is put back.
    ///
    /// A text selection with more than our picture in it (text, or a second picture) throws
    /// `selectionNotOnlyEquation`: the commit would paste over all of it and delete the text.
    public static func editSelection(in app: NSRunningApplication, keys: any KeySending = KeySender(),
                                     pasteboard pb: NSPasteboard = UserClipboard.pasteboard,
                                     selection: any SelectionReading = MenuSelectionReader(),
                                     isTrusted: Bool = AccessibilityPermission.isGranted,
                                     copyTimeout: TimeInterval = 3.0,
                                     selectionTimeout: TimeInterval = 0.6) async throws -> PagesHost? {
        // What the read found goes on its span, `mtr.edit_again.read` (#319): a token, never
        // the selection itself.
        let span = Flow.current
        do {
            let host = try await readSelection(in: app, keys: keys, pasteboard: pb, selection: selection,
                                               isTrusted: isTrusted, copyTimeout: copyTimeout,
                                               selectionTimeout: selectionTimeout)
            span?.set(.selectionState, .token(host.map { h in
                h.selectionUnknown ? SelectionState.unknownBusy : h.target == .object ? .object : .text
            } ?? SelectionState.none))
            return host
        } catch PagesBridgeError.selectionNotOnlyEquation {
            span?.set(.selectionState, .token(SelectionState.mixed))
            throw PagesBridgeError.selectionNotOnlyEquation
        } catch {
            span?.set(.selectionState, .token(SelectionState.error))
            throw error
        }
    }

    private static func readSelection(in app: NSRunningApplication, keys: any KeySending, pasteboard pb: NSPasteboard,
                                      selection: any SelectionReading, isTrusted: Bool, copyTimeout: TimeInterval,
                                      selectionTimeout: TimeInterval) async throws -> PagesHost? {
        guard isTrusted else { throw PagesBridgeError.noAccessibilityPermission }
        // Edit > Copy off: a plain caret, a new equation at once (no Cmd+C, no wait). With a
        // selection, Cmd+C may take a while if Pages is still busy with the keys that made it
        // (0.3 s missed a picture + U+200B selection, #143).
        // A read with no answer (Pages busy, each read gives up after 0.5 s) is read again
        // for a moment (#169).
        let end = ContinuousClock.now + .seconds(selectionTimeout)
        var selected = selection.hasSelection(pid: app.processIdentifier)
        while selected == nil, selection.canRead, ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(20))
            selected = selection.hasSelection(pid: app.processIdentifier)
        }
        if selected == false { return nil }
        func unknownSelection() -> PagesHost {
            let host = PagesHost(app: app)
            host.selection = selection
            host.selectionUnknown = true
            return host
        }
        // Still no answer (Pages busy): a new equation at once, with no Cmd+C. A Cmd+C on a
        // caret is never answered, and waiting for it made these opens 1.6-2.7 s (#169).
        if selected == nil, selection.canRead { return unknownSelection() }
        let clipboard = ClipboardLoan.on(pb)
        clipboard.borrow()
        defer { clipboard.giveBack() }

        // Our Cmd+C goes to this Pages only (#191).
        let keys = (keys as? KeySender)?.posting(to: app.processIdentifier) ?? keys
        let copy = PagesCopy(keys: keys, pasteboard: pb, timeout: copyTimeout, settle: { start in
            // Nothing on the pasteboard: no answer. Another program's data: Pages may still answer.
            guard pb.changeCount != start else { return false }
            return try await PagesCopy.settle(on: pb, since: start, pid: app.processIdentifier, selection: selection,
                                              limit: copyTimeout)
        }, answered: { clipboard.pagesCopied() })
        var answer: PagesCopy.Answer<(picture: PagesSelection.Found?, hasMore: Bool, characters: Int)>
        do {
            answer = try await copy.ask { (PagesSelection.equationPDF(on: $0), hasMoreThanThePicture($0), selectedCharacters($0)) }
        } catch PagesBridgeError.noCopyAnswer {
            answer = .unclear
        }
        switch answer {
        case .read(let copied):
            guard let found = copied.picture else { return nil }
            if !found.isObjectSelection, copied.hasMore { throw PagesBridgeError.selectionNotOnlyEquation }
            return PagesHost(app: app, editing: found.contents.equation,
                             target: found.isObjectSelection ? .object : .selection,
                             selectedLength: found.isObjectSelection ? 1 : copied.characters)
        case .none:
            // No selection, only a caret: a new equation at the caret, even right after one of
            // ours. Like MathType, only a selected picture is edited again (#123).
            return nil
        case .unclear:
            // Something is selected, not known what: the commit must not replace it (#178).
            return unknownSelection()
        }
    }

    /// The text Pages copied has more than our one picture: other text or a second picture.
    /// The rich text (flat RTFD) has U+FFFC for each picture; the plain text is not reliable
    /// (Pages writes a picture as a space, and drops it at the ends of a selection).
    static func hasMoreThanThePicture(_ pb: NSPasteboard) -> Bool {
        let rich = [flatRTFD, .rtfd].lazy.compactMap { pb.data(forType: $0) }
            .compactMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }.first
        guard let s = rich?.string ?? pb.string(forType: .string) else { return false }
        let rest = s.unicodeScalars.filter { $0 != "\u{200B}" }
        if rich != nil { return rest.count > 1 || (rest.count == 1 && rest.first != "\u{FFFC}") }
        return rest.count > 1
    }

    static let flatRTFD = NSPasteboard.PasteboardType("com.apple.flat-rtfd")

    /// How many characters the copied text selection has (the picture, and its U+200B when
    /// selected too). 1 when the rich text is not there.
    static func selectedCharacters(_ pb: NSPasteboard) -> Int {
        let rich = [flatRTFD, .rtfd].lazy.compactMap { pb.data(forType: $0) }
            .compactMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }.first
        return max(rich?.length ?? 1, 1)
    }
}

/// Time of each commit step, for the log (#137): "front 40, select 120, ..." in ms.
struct StepTimes: CustomStringConvertible {
    private var last = ContinuousClock.now
    private let start = ContinuousClock.now
    private(set) var steps: [(String, Int)] = []

    mutating func mark(_ name: String) {
        let now = ContinuousClock.now
        steps.append((name, Int((now - last) / .milliseconds(1))))
        last = now
    }

    var description: String {
        let total = Int((ContinuousClock.now - start) / .milliseconds(1))
        return (steps.map { "\($0.0) \($0.1)" } + ["total \(total)"]).joined(separator: ", ")
    }
}

/// The host's keys, through its front check (for the static Cmd+C helper).
@MainActor
struct FrontGuardedKeys: KeySending {
    let host: PagesHost
    func send(_ key: KeySender.Key) throws { try host.sendToPages(key) }
}

extension CommitTarget {
    /// The token of a host target (#320).
    init(_ t: PagesHost.Target) {
        switch t {
        case .caret: self = .caret
        case .selection: self = .selection
        case .object: self = .object
        case .lastInsert: self = .lastInsert
        }
    }
}
