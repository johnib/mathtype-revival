// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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

    /// As Finder and System Settings show it: "Pages" or "Pages Creator Studio".
    @MainActor
    public static var name: String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return "Pages" }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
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
    /// English titles. `preferred` nil: those of Pages itself, which can have a language of its own (#665).
    public static func uiLanguage(at bundleURL: URL?, preferred: [String]? = nil) -> PagesUILanguage? {
        guard let url = bundleURL, let bundle = Bundle(url: url), !bundle.localizations.isEmpty else { return nil }
        // Pages' own list, else the one of the Mac.
        let languages = preferred ?? CFPreferencesCopyAppValue("AppleLanguages" as CFString, bundleID as CFString) as? [String]
        let first = Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: languages).first
        return first.map { $0 == "en" || $0.hasPrefix("en-") || $0 == "English" ? .english : .other }
    }

    /// The App Store Pages, or the Creator Studio one ("Pages Creator Studio.app").
    public static func variant(at bundleURL: URL?) -> PagesVariant {
        bundleURL?.lastPathComponent.localizedCaseInsensitiveContains("Creator Studio") == true ? .creatorStudio : .pages
    }
}

/// The editor's host for Pages. Needs Accessibility permission (key events and AX).
///
/// Commit at a caret: `mark` as plain text on the pasteboard, Cmd+V, Shift+Left twice and Cmd+C (the
/// mark is the selection, #554). RTFD + PDF on the pasteboard, Cmd+V over the mark (the picture and a
/// U+200B after it), Left, Shift+Left and Cmd+C (the picture is the selection, as text), Baseline
/// Shift = -descent through AX (#1), Right, Right (caret after the U+200B). The user's clipboard is
/// put back afterwards, once Pages has handled the Cmd+V (`ClipboardLoan`).
///
/// Over a selection there is no mark. The paste takes the shift of what it replaces: Shift+Left twice and
/// Cmd+C (the picture and its U+200B are the selection), Use Default, Right, then as above.
///
/// The U+200B stays after the picture with Baseline Shift 0: Pages gives text typed at a caret
/// the attributes of the character before it, so text typed after the equation, then or later,
/// takes the U+200B's 0 and not the picture's shift (#31, #133). The mark takes the attributes
/// of the character before the caret; when the copy of it shows a shift, Use Default goes on the
/// mark (#149). Three edits in Pages: Cmd+Z takes back the shift, the picture, the mark.
///
/// Where the paste goes (`Target`):
/// - `.caret`: a new equation at the caret.
/// - `.selection`: edit again; Pages still has our picture selected as text (`selectedLength`
///   characters, with its U+200B). The new one goes over it. An empty close: Right, then
///   Backspace for each deletes it from the caret.
/// - `.object`: edit again; the picture is selected as an object (a click on it). A paste over
///   an object selection does nothing in Pages, so Backspace removes it first and leaves the
///   caret in its place. The mark goes in there, and the new one over the mark and the old U+200B.
/// - `.lastInsert`: after a commit (File > Update) the caret is right after our picture and
///   its U+200B; Shift+Left twice selects them again, so the next commit replaces them. The same
///   after a commit that stopped somewhere in between: what Cmd+C copies tells where the caret is.
///
/// One rule for each key that deletes, replaces or pastes, and for each Baseline Shift step: this
/// commit has seen, with Pages in front, what is selected or that there is only a caret, and since
/// then nobody but the app did anything (`stopIfTheUserActed`, asked before each key).
/// - What is selected: Cmd+C. The answer also says that Pages has handled all keys before it. One
///   exception: a clicked picture with Fast Insert, see `selectionUnchanged`.
/// - Between two keys there is no pause: Pages handles them in order.
/// - Only a caret: Edit > Copy is off and Insert > Line Break is on. Copy alone says nothing:
///   in the background all of Pages' menu items are off.
/// - A commit starts only when Pages has handled the keys of the commit before it.
/// Without the proof the commit stops. `target` makes the next commit look again.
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
    /// The last commit stopped, and our equation is or can be in the document. If the next commit
    /// does not find it, it says so and stops: no second equation without a word.
    private var mustFindTheEquation = false
    /// This commit sent a Backspace for the old picture.
    private var deleteStarted = false
    /// The equation that `.selection` shows.
    private var selectedEquation: Equation?
    /// `.caret`: the equation that was opened is still in the document.
    private var theOldOneStays = false
    /// The old equation that the last paste went over. Still there: Pages threw the paste away.
    private var pastedOver: Equation?
    /// Nothing reached Pages since the editor opened (the editor kept the keyboard all the
    /// time): the clicked picture is still the selection. The Cmd+C check before its Backspace
    /// is skipped (it takes about 1.1 s for a picture, #170) when the menus show that an object is
    /// selected, not text. Only for the first try: after it, the user can have clicked in Pages.
    public var selectionUnchanged = false
    /// This host began a commit, a removal or a native insert before.
    private var triedBefore = false
    /// The open could not read Pages' selection (Pages busy, #169, or another program wrote to
    /// the clipboard each time it asked), or a commit stopped before the paste and the user had time
    /// to select something: something may be selected, maybe one of our pictures. The commit must
    /// not paste over it (#178).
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
    /// What the mouse has done (tests replace it).
    public var mouse: @MainActor () -> MouseState = { LiveSystem.input.mouse() }
    /// The same when this commit began to look at Pages.
    private var mouseAtStart: MouseState? { didSet { mouseWatchedSince = .now } }
    private var mouseWatchedSince = ContinuousClock.now
    /// Sees the mouse presses while a commit, a removal or a native insert runs.
    private var mouseWatch: (any MouseWatch)?
    /// Pages shows a caret for this long after a Shift+arrow: there is nothing to select there.
    static let nothingToSelect: TimeInterval = 1.0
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
    /// `ClipboardLoan.newCopies` when the app put the equation on the pasteboard.
    private var copiesAtThePaste = 0
    /// Tells when Pages shows a sheet or a dialog: keys would go into it, not the text (#180).
    public var dialogs: any DialogReading = PagesDialogReader()
    /// The dialog that stopped this commit, for its message (#480).
    public private(set) var seenDialog: PagesDialog?
    /// Whether Pages has a text insertion point (#449; tests replace it).
    public var textCaret: any TextCaretReading = MenuTextCaretReader()
    /// The pause after the last key: see `pauseAfterTheLastKey`. nil: that of the real keys (tests replace it).
    var pause: (@MainActor () -> Void)?
    private var needsAPause = false
    /// Pages showed that the paste is done, and nothing was selected: a look costs 0.05 s, as Pages draws now (#682).
    private var caretIsProven = false
    /// Pages may write a copy in steps (tests replace it).
    var pauseForTheRestOfACopy: @MainActor () async throws -> Void = PagesCopy.pauseForTheRest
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
        pauseAfterTheLastKey()
        let toEditor = await giveKeyboardBack()
        releaseKeys(toEditor: toEditor, failed: failure != nil)
        let counts = keyboardHold.lastCounts
        if let c = counts {
            flow.set(.keyholdKept, .int(Telemetry.count(c.kept)))
            flow.set(.keyholdDroppedShortcuts, .int(Telemetry.count(c.droppedShortcuts)))
        }
        if let failure {
            // The editor gets its keys before the alert's sheet can take them.
            if toEditor, let counts, counts.kept > 0 { try? await FreeTime.sleep(for: .milliseconds(100)) }
            throw failure
        }
    }

    /// Ends the hold. The held keys go into Pages only at a caret: over a selection (the user's
    /// text, or the new equation) they would replace it. After a failure the caret must be seen, all our
    /// keys handled, and the equation not in: after a letter the next close would not find it. Else
    /// the keys are dropped with a beep. They were typed for the text, so they never go into the
    /// editor that comes back after a failed close.
    func releaseKeys(toEditor: Bool = false, failed: Bool) {
        pauseAfterTheLastKey()
        let mayType = if toEditor {
            true
        } else if failed {
            target == .caret && !clipboard.keysMayWait && (try? look()) == .caret
        } else {
            caretIsProven && mouse().presses == mouseAtStart?.presses || selection.hasSelection(pid: app.processIdentifier) != true
        }
        mouseAtStart = nil
        mouseWatch?.stop()
        mouseWatch = nil
        if mayType { keyboardHold.release(toEditor: toEditor) } else { keyboardHold.releaseWithoutTyping() }
    }

    /// Nothing in Pages' menus shows that it has handled the last key: there is a caret before and after a
    /// Right or a Backspace. The keys of the user, held or not, come to Pages another way than ours, so
    /// they could be handled first. And Pages must still have the keyboard for it.
    private func pauseAfterTheLastKey() {
        guard needsAPause else { return }
        needsAPause = false
        if let pause { pause() } else if let k = keys as? KeySender { Thread.sleep(forTimeInterval: k.gap) }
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
        var time = FreeTime()
        let end = time.now + .seconds(timeout)
        while !there(), time.now < end { try? await time.pause(.milliseconds(10)) }
    }

    private func commitWithKeysHeld(_ pdf: EquationPDF, flow: Span) async throws {
        defer {
            flow.step(nil)
            Diag.log(.commit, .notice, "commit times (ms): \(flow.stepTimes)")
        }
        startOver()
        // What the commit starts from (#320): closed tokens and flags only.
        flow.set(.commitTarget, .token(CommitTarget(target)))
        flow.set(.selectionUnknown, .bool(selectionUnknown))
        flow.set(.baselinePath, .token(BaselinePath.none))
        do {
            try await commitBody(pdf, flow: flow)
            flow.set(.commitPasted, .bool(pasteSent))
        } catch {
            let error = stopped(by: error)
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

    /// The error of a commit, a removal or a native insert, with the truth about the old equation.
    /// Edit > Undo in Pages can bring it back, as the message says: the next one looks for it.
    func stopped(by error: Error) -> Error {
        guard deleteStarted, !pasteSent, let e = error as? PagesBridgeError else { return error }
        if target == .caret { target = .lastInsert }
        return PagesBridgeError.stoppedAfterTheDelete(cause: e)
    }

    /// All that a stop leaves for the next commit (for the tests).
    var memory: String {
        "\(target) \(selectedLength) \(selectionUnknown) \(unknownSelectionExit.code) \(mustFindTheEquation) \(markMayBeThere) "
            + "\(pastedOver != nil) \(theOldOneStays) \(lastInsertPDF != nil) \(selectedEquation != nil)"
    }

    /// What the next close does, for the message after a stop: from what `selectTarget` goes by, so the
    /// text cannot say another thing.
    public var nextClose: NextClose {
        guard isRunning(app) else { return .putsItIn } // `usePagesThatRuns`
        return switch target {
        case .caret: theOldOneStays ? .replacesItOrPutsItIn : .putsItIn
        case .object, .selection: deleteStarted ? .replacesItOrPutsItIn : .replacesTheOldOne
        case .lastInsert: mustFindTheEquation ? .looksForItFirst : .replacesItOrPutsItIn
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
        flow.set(.axPages, .token(trusted ? .granted : AccessibilityPermission.access))
        guard trusted else { throw PagesBridgeError.noAccessibilityPermission }
        flow.step(.front)
        try await clipboard.waitForTheOtherDevice()
        clipboard.borrow()
        defer { clipboard.giveBack() }
        try await bringPagesToFront()
        try refuseIfPagesShowsADialog()
        try await waitUntilPagesIsReady()
        try await refuseIfPagesHasNoTextCaret()
        flow.step(.select)
        // Keys that change the selection before the paste: the old picture's select or
        // delete (any target but a caret), or the Right past an unknown selection. Only then
        // is a caret expected.
        let markIsSelected = try await lookForTheMarkOfAStop()
        goesInWithNoSelection = canInsertWithNoSelection(pdf)
        let first = target
        let replacing = first != .caret
        try await selectTarget(forAPaste: true)
        flow.step(.caret)
        var overASelection = false, overTheOldOne = false
        if markIsSelected {
            Diag.log(.commit, .info, "the mark of the last commit is still selected")
        } else if target == .selection {
            // The paste goes over the old picture: nothing is deleted before the new one is in.
            if goesInWithNoSelection { target = .lastInsert } else { try await selectTheOldPictureAlone() }
            _ = try await waitForSelection(true) // as for the mark
            (overASelection, overTheOldOne) = (true, true)
            pastedOver = selectedEquation
        } else {
            let movedPast = try await keepAnUnknownSelection()
            let movedSelection = replacing || movedPast
            // A caret: the old picture is gone, or there was none. Going on over a selection put the
            // paste and the shift on it, and the edit was lost without a word (#188).
            // A new equation over the user's own selection (text) keeps it: the paste replaces
            // it, there is no caret to wait for.
            if try await steadyLook(expecting: .caret) == .selection {
                guard !movedSelection else {
                    insertAtTheCaret(theOldOneStays: theOldOneStays)
                    throw PagesBridgeError.keysNotHandled
                }
                overASelection = true
            }
        }
        // No Cmd+C of ours may still be waiting for Pages: its answer would replace the
        // picture on the pasteboard just before the paste (#175).
        try await settleCopies()
        try refuseIfPagesShowsADialog()
        var mayFollowARightToLeftWord = false
        if goesInWithNoSelection, !markIsSelected, !overASelection || overTheOldOne {
            do {
                if try await insertWithNoSelection(pdf, overTheOldOne: overTheOldOne, flow: flow) { return }
                // Its U+200B may be in, and hides the word before it.
                mayFollowARightToLeftWord = !deleteStarted && KeyLayout.hasRightToLeftKeyboard
                if overTheOldOne {
                    if try await steadyLook(expecting: .selection) == .selection {
                        deleteStarted = false
                        try await selectTheOldPictureAlone()
                        _ = try await waitForSelection(true)
                    } else {
                        overASelection = false
                    }
                }
            } catch {
                // As below: the next close looks for the equation of the last commit again.
                if first == .lastInsert, !pasteSent { target = first }
                throw error
            }
        }
        if !overASelection {
            flow.step(.default)
            do {
                if !markIsSelected { try await pasteTheMark() }
                try resetTheShiftOfTheMark()
            } catch {
                await takeTheMarkOut(after: error)
                // The equation of the last commit was not at the caret. The next close looks again.
                if first == .lastInsert, !deleteStarted { target = first }
                throw error
            }
        }
        flow.step(.paste)
        do {
            try refuseIfPagesShowsADialog()
            try clipboard.keepNewCopy()
            EquationClipboard.write(pdf, to: pasteboard, temporary: true,
                                    afterThinSpace: !overASelection && (needsThinSpace || mayFollowARightToLeftWord))
            clipboard.wroteEquation()
            pastedPDF = pdf.data
            copiesAtThePaste = clipboard.newCopies
            try sendToPages(.paste)
        } catch {
            await takeTheMarkOut(after: error)
            throw error
        }
        // After a paste over a selection, Pages' menus show the caret 1.1 s later, or 0.2 s with this key.
        try sendToPages(.forTheMenus)
        try await FreeTime.sleep(for: .seconds(pasteSettle))
        // The paste not handled in time: its result is not known, say so (#188).
        do {
            guard try await waitForSelection(false, stopsAtADialog: true) != false else {
                throw PagesBridgeError.insertNotConfirmed
            }
        } catch let e as PagesBridgeError where !e.stopsTheKeys {
            pasteNotConfirmed(pdf)
            throw e
        }
        // A sheet that came up during the paste took the keys: the paste may not be in, and
        // the next keys would go into the sheet too (#180).
        if dialogs.showsDialog(pid: app.processIdentifier) == true {
            noteTheDialog("Pages showed a dialog during the paste")
            pasteNotConfirmed(pdf)
            throw PagesBridgeError.pagesShowedDialogDuringInsert
        }
        var inherited = false
        // The selection after the paste seen: Pages handled the paste (it handles keys in
        // order), the picture is in (#242).
        var pictureIn = false
        // From the selection, how many Right to the caret after the U+200B.
        var rights = 2
        do {
            if !overASelection { // the mark had the default shift
                // The caret is after the U+200B: Left, then Shift+Left selects the picture.
                flow.step(.selectPicture)
                try sendToPages(.left)
                try sendToPages(.shiftLeft)
                try await waitForTheSelectionAfterThePaste(pdf)
                try await checkThatThePictureIsSelected(pdf, alone: true)
                pictureIn = true
                (pastedOver, markMayBeThere) = (nil, false)
            } else {
                // The paste took the shift of what it replaced, the picture and its U+200B both. Use
                // Default on the two together, then Lower on the picture alone: the U+200B is reset with
                // no extra Cmd+Z step. The menu cannot tell the shift before (#231).
                flow.step(.default)
                try sendToPages(.shiftLeft)
                try sendToPages(.shiftLeft)
                rights = 1
                try await waitForTheSelectionAfterThePaste(pdf)
                try await checkThatThePictureIsSelected(pdf)
                pictureIn = true
                pastedOver = nil
                let reset = try shift { try shifter.reset(pid: app.processIdentifier) }
                Diag.log(.baseline, .info, "baseline of the picture and its U+200B: \(reset)")
                flow.step(.selectPicture)
                // Each step is seen before the next: with the selection of before, the shift went on the
                // U+200B too.
                try sendToPages(.right)
                rights = 0
                try await waitForTheCaret()
                try sendToPages(.left)
                try sendToPages(.shiftLeft)
                rights = 2
                try await waitForTheSelectionAfterThePaste(pdf)
            }
            flow.step(.baseline)
            let r = try shift { try shifter.applyFromDefault(points: -pdf.descent, pid: app.processIdentifier) }
            flow.set(.baselinePath, .token(r.after.hasSuffix("(menu)") ? BaselinePath.menu : .popover))
            flow.step(nil)
            Diag.log(.baseline, .info, "baseline shift on the picture: \(r.before) -> \(r.after)")
            inherited = (BaselineShifter.parse(r.before) ?? 0) != 0
        } catch let e as PagesBridgeError where e == .equationNotFound || e == .otherTextPasted {
            throw e
        } catch let e as PagesBridgeError
            where e == .insertNotConfirmed || e == .pagesShowedDialogDuringInsert || e.stopsTheKeys {
            // No more keys: Pages is busy or shows a dialog, another app is in front, or the user used
            // the mouse. The next close looks for the picture.
            pasteNotConfirmed(pdf)
            guard pictureIn else { throw e }
            throw PagesBridgeError.insertedButNotFinished(stage: .baseline, cause: e)
        } catch {
            // The picture is in; do not leave it selected (the next key would replace it).
            for _ in 0..<rights { try? sendToPages(.right) }
            isIn(pdf)
            mustFindTheEquation = true // the user can click somewhere before the next close
            throw PagesBridgeError.insertedButNotFinished(stage: .baseline, cause: error as? PagesBridgeError)
        }
        // The picture is in, on the baseline. Another app in front now: stop (#191), but it is
        // in, and the next close replaces it (#218).
        isIn(pdf)
        do {
            try await finishAfterTheShift(inherited: inherited)
        } catch {
            mustFindTheEquation = true
            guard let e = error as? PagesBridgeError, e.stopsTheKeys || e == .insertNotConfirmed else { throw error }
            throw PagesBridgeError.insertedButNotFinished(stage: .lastStep, cause: e)
        }
        clipboard.keysHandled() // the commit saw each step; only the last Right is not seen
    }

    // MARK: With no selection

    /// The equation at a caret, and the user sees no selection and no jump (#673), hears no alert sound (#676), and the
    /// insertion point does not move (#677). False: the other way is for this one.
    ///
    /// A paste takes the Baseline Shift of the character before the caret (#149), and typed text takes that of the
    /// caret. So a typed character brings the shift to the picture. Z is a U+200B, | the caret:
    /// 1. `Z|`: plain text, as an empty paragraph keeps its style (#554). Not typed: directly after a misspelled word,
    ///    Pages took the next key for its suggestion (measured).
    ///    When the old equation is selected as text, it goes over that. A Backspace on the selection took the space
    ///    of the user before it too: Pages' smart delete (#109, measured).
    /// 2. `Zh|`: the shift at the caret, and a typed h, which has it: a U+200B, or a thin space, which an equation
    ///    needs after a Hebrew word (#630). To look at the word needs a selection.
    /// 3. `ZhPz|`: the picture and its own U+200B, with the shift.
    /// 4. `ZhPZ|`: that z goes, and one with no shift is typed. Exactly one after the picture: the next commit looks
    ///    for it there.
    ///
    /// Edit > Undo proves each step before the next. There is no move: Pages can lose one, and then a delete would go to
    /// the wrong character. So the one Backspace takes a character that the app has just put in.
    private func insertWithNoSelection(_ pdf: EquationPDF, overTheOldOne: Bool, flow: Span) async throws -> Bool {
        let pid = app.processIdentifier
        guard let actions = selection as? any LastActionReading, canInsertWithNoSelection(pdf),
              let before = actions.lastAction(pid: pid) else { return false }
        if let native = nativeCopy(pdf) {
            try await insertInOnePaste(pdf, as: native, before: before, overTheOldOne: overTheOldOne, actions, flow: flow)
            return true
        }
        guard before != pasteName.name else { return false }
        flow.step(.default)
        let zero = EquationClipboard.zeroWidthSpace
        try clipboard.keepNewCopy()
        let copies = clipboard.newCopies
        if overTheOldOne { deleteStarted = true }
        ClipboardMarks.write([(.string, Data(zero.utf8))], to: pasteboard, temporary: true)
        clipboard.wroteEquation()
        try sendToPages(.paste, isTheMark: true)
        try sendToPages(.forTheMenus)
        let named = try await lastAction(actions, isNot: before, within: min(keysTimeout, Self.firstPasteWait))
        try clipboard.keepNewCopy()
        guard clipboard.newCopies == copies else {
            Diag.log(.commit, .error, "another program wrote to the clipboard before the paste: stop")
            throw PagesBridgeError.otherTextPasted
        }
        guard let pasted = named else {
            // The user pasted something just before, so the name is the same; or Pages is slow. The name proves
            // nothing then.
            Diag.log(.commit, .notice, "Edit > Undo does not change: the way with a selection")
            return false
        }
        pasteName.name = pasted
        // After an edit, the space of the insert is still there.
        let bringer = !deleteStarted && KeyLayout.hasRightToLeftKeyboard ? EquationClipboard.thinSpace : zero
        do {
            // Also for 0: the text before can have a shift.
            _ = try shift { try shifter.apply(points: pdf.descent == 0 ? 0 : -pdf.descent, pid: pid) }
            try typeInPages(bringer)
            try sendToPages(.forTheMenus)
            guard try await lastAction(actions, isNot: pasted, within: keysTimeout) != nil else {
                throw PagesBridgeError.keysNotHandled
            }
            flow.step(.paste)
            try refuseIfPagesShowsADialog()
            try clipboard.keepNewCopy()
            EquationClipboard.write(pdf, to: pasteboard, temporary: true)
            clipboard.wroteEquation()
            pastedPDF = pdf.data
            copiesAtThePaste = clipboard.newCopies
            try sendToPages(.paste)
            try sendToPages(.forTheMenus)
        } catch {
            // The caret has the shift, and the text that the user types next would be too low.
            if !pasteSent, (error as? PagesBridgeError)?.stopsTheKeys != true { _ = try? shifter.reset(pid: pid) }
            throw error
        }
        do {
            guard try await lastAction(actions, is: pasted, within: keysTimeout) else {
                Diag.log(.commit, .error, "Edit > Undo does not name the paste: stop")
                if dialogs.showsDialog(pid: pid) == true {
                    noteTheDialog("Pages showed a dialog during the paste")
                    throw PagesBridgeError.pagesShowedDialogDuringInsert
                }
                throw PagesBridgeError.insertNotConfirmed
            }
            // What another program had put there may be in the text. No delete in it.
            try clipboard.keepNewCopy()
            guard clipboard.newCopies == copiesAtThePaste else { throw PagesBridgeError.otherTextPasted }
        } catch {
            pasteNotConfirmed(pdf)
            throw error
        }
        isIn(pdf)
        pastedOver = nil
        clipboard.keysHandled() // no paste waits in Pages any more
        flow.step(.baseline)
        flow.set(.baselinePath, .token(BaselinePath.menu))
        do {
            try sendToPages(.backspace, isTheMark: true)
            try sendToPages(.forTheMenus)
            guard try await lastAction(actions, isNot: pasted, within: keysTimeout) != nil else {
                throw PagesBridgeError.insertNotConfirmed
            }
            _ = try shift { try shifter.reset(pid: pid) }
            try typeInPages(zero)
        } catch {
            mustFindTheEquation = true
            let e = error as? PagesBridgeError
            guard e?.stopsTheKeys != true else { throw PagesBridgeError.insertedButNotFinished(stage: .lastStep, cause: e) }
            _ = try? shifter.reset(pid: pid) // else the text that the user types next is too low
            throw PagesBridgeError.insertedButNotFinished(stage: .zeroWidthSpaceShift, cause: e)
        }
        clipboard.keysHandled() // seen in Edit > Undo; else the next commit waits for them
        return true
    }

    /// The format of Pages has the Baseline Shift, so the equation goes in at its height (#682). All keys go out at once:
    /// 1. `h|`: a typed invisible character, as an empty paragraph keeps its style so (#554). In an edit it goes over the
    ///    old equation. A thin space for a Hebrew word before it (#630).
    /// 2. `hPz|`: the picture with its shift, and its U+200B with none.
    ///
    /// Edit > Undo then has the name of a paste, and that proves both: Pages handles the keys in order, and the character
    /// has another name. When it has that name already, as after another equation, the character needs a proof of its own.
    private func insertInOnePaste(_ pdf: EquationPDF, as native: [(type: NSPasteboard.PasteboardType, data: Data)], before: String,
                                  overTheOldOne: Bool, _ actions: any LastActionReading, flow: Span) async throws {
        flow.step(.paste)
        try clipboard.keepNewCopy()
        ClipboardMarks.write(native, to: pasteboard, temporary: true)
        clipboard.wroteEquation()
        let copies = clipboard.newCopies
        func refuseTheTextOfAnother() throws {
            try clipboard.keepNewCopy()
            guard clipboard.newCopies == copies else {
                Diag.log(.commit, .error, "another program wrote to the clipboard before the paste: stop")
                throw PagesBridgeError.otherTextPasted
            }
        }
        // After an edit, the space of the insert is still there.
        let first = !overTheOldOne && !deleteStarted && KeyLayout.hasRightToLeftKeyboard ? EquationClipboard.thinSpace : EquationClipboard.zeroWidthSpace
        try refuseIfPagesShowsADialog()
        if overTheOldOne { deleteStarted = true }
        try typeInPages(first)
        if before == Self.undoPaste {
            try sendToPages(.forTheMenus)
            guard try await lastAction(actions, isNot: before, within: keysTimeout) != nil else { throw PagesBridgeError.keysNotHandled }
            try refuseIfPagesShowsADialog()
            try refuseTheTextOfAnother()
        }
        pastedPDF = pdf.data
        copiesAtThePaste = copies
        do {
            try sendToPages(.paste)
            try sendToPages(.forTheMenus)
            guard try await lastAction(actions, is: Self.undoPaste, within: keysTimeout) else {
                Diag.log(.commit, .error, "Edit > Undo does not name the paste: stop, and the next one goes in the other way")
                pasteName.nativeFailed = true
                if dialogs.showsDialog(pid: app.processIdentifier) == true {
                    noteTheDialog("Pages showed a dialog during the paste")
                    throw PagesBridgeError.pagesShowedDialogDuringInsert
                }
                throw PagesBridgeError.insertNotConfirmed
            }
            try refuseTheTextOfAnother()
        } catch {
            if pasteSent { pasteNotConfirmed(pdf) }
            throw error
        }
        isIn(pdf)
        pastedOver = nil
        clipboard.keysHandled()
        needsAPause = false // the last key updated the menus, so Pages has handled it
        caretIsProven = true
        flow.set(.baselinePath, .token(BaselinePath.native))
    }

    /// Edit > Undo after a paste. The app finds that item in English menus only.
    private static let undoPaste = "Undo Paste"

    /// Pages takes its own format from us: only in a version that this was tested with.
    var takesNativeCopy: Bool?
    private func nativeCopy(_ pdf: EquationPDF) -> [(type: NSPasteboard.PasteboardType, data: Data)]? {
        guard !pasteName.nativeFailed, takesNativeCopy ?? PagesNativeCopy.isTested(Pages.version(at: app.bundleURL)) else { return nil }
        return PagesNativeCopy.content(for: pdf)
    }

    /// This commit can use `insertWithNoSelection`.
    private var goesInWithNoSelection = false

    /// Pages lets the app read Edit > Undo, and the menu can set the shift.
    private func canInsertWithNoSelection(_ pdf: EquationPDF) -> Bool {
        keys is any TextSending && pdf.descent >= 0 && pdf.descent == pdf.descent.rounded() && !markMayBeThere
            && (selection as? any LastActionReading)?.lastAction(pid: app.processIdentifier) != nil
    }

    /// How Pages names a paste in Edit > Undo, once a commit has seen it.
    @MainActor
    final class PasteName {
        static let shared = PasteName()
        var name: String?
        /// Pages did not take its own format from us (#682): not again until the app starts.
        var nativeFailed = false
    }
    var pasteName = PasteName.shared

    /// The name does not change after a paste of the user, so not for the time of a long stall.
    private static let firstPasteWait: TimeInterval = 1.5

    private func typeInPages(_ text: String) throws {
        try stopIfTheUserActed()
        if let k = keys as? KeySender { try k.posting(to: app.processIdentifier, gap: 0).type(text) } else { try (keys as? any TextSending)?.type(text) }
        needsAPause = true
    }

    /// The name in Edit > Undo once it is another one. nil: it stays.
    private func lastAction(_ actions: any LastActionReading, isNot old: String, within limit: TimeInterval) async throws -> String? {
        var time = FreeTime()
        let end = time.now + .seconds(limit)
        while true {
            try stopIfTheUserActed()
            if let now = actions.lastAction(pid: app.processIdentifier), now != old { return now }
            guard time.now < end else { return nil }
            try await time.pause(.milliseconds(5))
        }
    }

    private func lastAction(_ actions: any LastActionReading, is wanted: String, within limit: TimeInterval) async throws -> Bool {
        var time = FreeTime()
        let end = time.now + .seconds(limit)
        while true {
            try stopIfTheUserActed()
            if actions.lastAction(pid: app.processIdentifier) == wanted { return true }
            guard time.now < end else { return false }
            try await time.pause(.milliseconds(5))
        }
    }

    // MARK: The mark

    /// Pasted as plain text at the caret before the equation, which then goes over it. In a paragraph with no
    /// character, Pages takes the paragraph style from pasted rich text: "Default", Helvetica 12 (#554). It
    /// takes nothing from plain text, and nothing when the paragraph has a character. No menu item and no
    /// Accessibility value tells an empty paragraph, so each paste at a caret has the mark.
    ///
    /// Two U+200B, which are never visible: one alone can be that of an equation before the caret. Two can be there
    /// too, after an equation that was put in between another one and its U+200B, or after a stop. The equation
    /// can then go over those: no character of the user.
    ///
    /// Checked on screen: Pages throws U+2060 (word joiner), U+FEFF and U+200E away in a paste, and a soft hyphen
    /// shows at the end of a line. With a U+200C in the mark, Shift+Left goes over a whole word when the mark is
    /// next to a word of another direction, for example a Hebrew one in a left-to-right line (#625).
    static let mark: [Unicode.Scalar] = ["\u{200B}", "\u{200B}"]
    /// This commit deleted a clicked picture, and its U+200B may be after the caret (#141).
    private var oldZeroWidthSpaceMayFollow = false
    /// A stop left the mark in the text. It stays there when the next commit does not find it selected or
    /// directly before the caret: nobody sees it, and a search for it can put the equation at a wrong place.
    private var markMayBeThere = false
    /// What Cmd+C has shown of the mark that is selected now: it is not over it yet.
    private var selectedMark: Copied?
    /// The equation goes directly after a Hebrew or Arabic word in a left-to-right line (#630).
    private var needsThinSpace = false

    /// Pastes the mark at the caret and selects it, with the U+200B of the picture that the app deleted.
    /// Cmd+C shows that it is selected and nothing else: the equation goes over it. There is always
    /// something to copy, so Pages always answers (#555). It is the one that the app pasted now, also when
    /// a stop left another one: the caret is directly after it.
    private func pasteTheMark() async throws {
        let start = ContinuousClock.now
        let stopped = markMayBeThere
        try clipboard.keepNewCopy()
        let copies = clipboard.newCopies
        ClipboardMarks.write([(.string, Data(String(String.UnicodeScalarView(Self.mark)).utf8))], to: pasteboard, temporary: true)
        clipboard.wroteEquation()
        markMayBeThere = true
        try sendToPages(.paste, isTheMark: true)
        var copied: Copied?
        needsThinSpace = false
        if oldZeroWidthSpaceMayFollow {
            // The character after the mark too, or, at the end of the text, the one before it. One case is wrong and
            // does no harm to the text: the old equation had no U+200B, stood at the end of the text and directly
            // after another equation. Then the third U+200B is that of the other one, and it goes.
            copied = try await select((.right, 1), (.shiftLeft, 3))
            if let text = copied?.scalars, text != Self.mark, text != Self.markAndItsNext {
                // A character of the user is selected with it.
                if text.starts(with: Self.mark) { copied = try await select((.right, 1), (.left, 1), (.shiftLeft, 2)) }
                if text.suffix(2) == Self.mark[...] { copied = try await select((.right, 1), (.shiftLeft, 2)) }
            }
        } else if stopped {
            // The one of the stop goes too when it is directly before the new one.
            copied = try await select((.shiftLeft, 4))
            if copied?.scalars != Self.mark + Self.mark {
                copied = nil
                try sendToPages(.right)
            }
        }
        if copied == nil, KeyLayout.hasRightToLeftKeyboard {
            // The character before the mark too. At the start of the text it is the mark alone.
            let look = try await select((.shiftLeft, 3))
            if look.scalars == Self.mark {
                copied = look
            } else {
                needsThinSpace = look.scalars.suffix(2) == Self.mark[...] && look.isRightToLeftWordInALeftToRightLine
                try sendToPages(.right)
            }
        }
        if copied == nil { copied = try await select((.shiftLeft, 2)) }
        guard let copied, [Self.mark, Self.markAndItsNext, Self.mark + Self.mark].contains(copied.scalars) else {
            try sendToPages(.right)
            guard clipboard.newCopies == copies else {
                Diag.log(.commit, .error, "another program wrote to the clipboard before the paste: stop")
                throw PagesBridgeError.otherTextPasted
            }
            Diag.log(.commit, .error, "the mark is not selected: stop")
            throw PagesBridgeError.keysNotHandled
        }
        selectedMark = copied
        // The menus show the selection now, so a caret after the paste is a new one.
        _ = try await waitForSelection(true)
        Diag.log(.commit, .info, "mark: \(Self.ms(since: start)) ms")
    }

    /// The mark, and the U+200B of the picture that was there.
    private static let markAndItsNext = mark + ["\u{200B}"]

    /// Sends `keys`, that select a few characters, and looks at them with Cmd+C.
    private func select(_ keys: (KeySender.Key, Int)...) async throws -> Copied {
        for (key, times) in keys { for _ in 0..<times { try sendToPages(key) } }
        do {
            return try await copySelection(characters: keys.last?.1).value()
        } catch let error as PagesBridgeError where !error.stopsTheKeys {
            try refuseIfPagesShowsADialog() // it has the keys (#180)
            try sendToPages(.right)
            throw error
        }
    }

    /// The text before has a shift (#149): what goes over the mark gets the default one.
    private func resetTheShiftOfTheMark() throws {
        guard selectedMark?.isShifted == true else { return }
        let reset = try shift { try shifter.reset(pid: app.processIdentifier) }
        Diag.log(.baseline, .info, "baseline of the mark: \(reset)")
    }

    /// A commit failed with the mark selected. It goes out again, if keys may still go to Pages.
    private func takeTheMarkOut(after error: Error) async {
        guard let mark = selectedMark, (error as? PagesBridgeError)?.stopsTheKeys != true,
              dialogs.showsDialog(pid: app.processIdentifier) != true else { return }
        try? await delete(mark)
    }

    /// The mark, which is selected: Right, then Backspace for each character, as `deleteSelection`.
    /// The selection first: the menus can still show a caret of before, which does not say that Pages has
    /// handled the Right. Then a Backspace would delete a letter.
    private func delete(_ mark: Copied) async throws {
        guard try await waitForSelection(true) != false else { throw PagesBridgeError.keysNotHandled }
        try sendToPages(.right)
        guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
        for _ in 0..<mark.characters { try sendToPages(.backspace, isTheMark: true) }
        (selectedMark, markMayBeThere) = (nil, false)
    }

    /// The last commit stopped with the mark in. True: it is still selected, and nothing else is. So the equation is
    /// not in, and this one goes over the mark. Any other selection is the user's.
    private func lookForTheMarkOfAStop() async throws -> Bool {
        guard markMayBeThere, try look() == .selection else { return false }
        let copied = try await copySelection(clicked: onlyAnObjectIsSelected()).value()
        // Three U+200B after a paste can also be that of the equation and a mark: a double-click in a cell.
        guard copied.scalars == Self.mark || (copied.scalars == Self.markAndItsNext && !mustFindTheEquation) else {
            if target == .lastInsert, copied.scalars.starts(with: Self.mark), copied.text.count == 3, !copied.isInvisible {
                // The look after the delete of a clicked picture: the app's own Right went over that character.
                try sendToPages(.right)
                try sendToPages(.left)
                guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
            }
            return false
        }
        selectedMark = copied
        target = .caret
        (selectionUnknown, mustFindTheEquation) = (false, false)
        return true
    }

    /// With no paste after it: an empty close, or a Pages equation.
    func deleteTheMarkOfAStop() async throws -> Bool {
        guard try await lookForTheMarkOfAStop(), let mark = selectedMark else { return false }
        try await delete(mark)
        return true
    }

    /// `.selection`: the paste goes over the old picture and its U+200B, if that is in. The Cmd+C of
    /// `take` has shown that they are the selection; for a picture alone, look what follows it.
    private func selectTheOldPictureAlone() async throws {
        // A stop leaves the caret near the old picture: the next commit looks for it, as after an Update.
        target = .lastInsert
        guard selectedLength < 2 else { return }
        try await selectWithWhatFollows()
        guard selectedLength < 2 else { return }
        try sendToPages(.right)
        guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
        try sendToPages(.shiftLeft)
        let copied = try await copySelectionOrLeaveIt(characters: 1)
        guard copied.isEquation(selectedEquation), copied.characters == 1 else {
            Diag.log(.commit, .error, "the old picture is not selected alone: stop")
            try sendToPages(.right)
            throw PagesBridgeError.keysNotHandled
        }
    }

    /// One Baseline Shift step, on what the commit has seen selected.
    private func shift<T>(_ step: () throws -> T) throws -> T {
        try stopIfTheUserActed()
        return try step()
    }

    /// The picture is in: the next commit replaces it.
    private func isIn(_ pdf: EquationPDF) {
        target = .lastInsert
        lastInsertPDF = pdf.data
        mustFindTheEquation = false
    }

    /// The keys after the picture's shift: the caret after the picture and its U+200B.
    private func finishAfterTheShift(inherited: Bool) async throws {
        // Right: the caret after the picture; Right: after the U+200B (its shift is 0).
        try sendToPages(.right)
        try await waitForTheCaret()
        if inherited {
            // The paste took a shift from the text before (the picture's "before" was not 0): the
            // U+200B has it too, and the text typed after it would take it, then the next
            // equation (#149). Select the U+200B and set 0.
            try sendToPages(.shiftRight)
            do {
                guard try await waitForSelection(true) != false else {
                    throw PagesBridgeError.axTimeout(.zeroWidthSpaceSelect)
                }
                let r = try shift { try shifter.apply(points: 0, pid: app.processIdentifier) }
                Diag.log(.baseline, .info, "baseline shift on the U+200B: \(r.before) -> \(r.after)")
            } catch let e as PagesBridgeError where e.stopsTheKeys {
                throw e
            } catch {
                try? sendToPages(.right)
                throw PagesBridgeError.insertedButNotFinished(stage: .zeroWidthSpaceShift,
                                                              cause: error as? PagesBridgeError)
            }
        }
        try sendToPages(.right)
    }

    /// A Right after a selection: the caret shows that Pages handled it.
    private func waitForTheCaret() async throws {
        guard try await waitForSelection(false) != false else { throw PagesBridgeError.insertNotConfirmed }
    }

    /// Cmd+C must give the picture just pasted, and its U+200B, or the picture `alone`.
    /// The shift changes the format of what is selected. A Cmd+V that Pages threw away, or a caret that
    /// moved, left the user's text there.
    private func checkThatThePictureIsSelected(_ pdf: EquationPDF, alone: Bool = false) async throws {
        guard selection.canRead else { return }
        let answer: PagesCopy.Answer<Copied>
        do { answer = try await copySelection(characters: alone ? 1 : 2) } catch PagesBridgeError.noCopyAnswer { answer = .none }
        guard case .read(let copied) = answer else { throw PagesBridgeError.insertNotConfirmed }
        let equation = PDFReader.read(pdf.data)?.equation
        if alone ? copied.isEquation(equation) && copied.scalars == ["\u{FFFC}"] : copied.isOnly(equation) { return }
        Diag.log(.commit, .error, "the equation is not selected after the paste: stop")
        try sendToPages(.right) // no key of the user's goes over this selection
        if clipboard.newCopies != copiesAtThePaste {
            // The Cmd+V pasted what another program had put on the clipboard: the caret goes after that.
            if alone { try sendToPages(.right) }
            _ = equationNotFound(pdf.data)
            throw PagesBridgeError.otherTextPasted
        }
        // Some of our keys were thrown away, or it is really not here.
        guard !copied.hasOurCharacters else { throw PagesBridgeError.insertNotConfirmed }
        throw equationNotFound(pdf.data)
    }

    /// The shift must go on the selection, not on the caret before Shift+Left is handled.
    private func waitForTheSelectionAfterThePaste(_ pdf: EquationPDF) async throws {
        switch try await waitForSelection(true, stopsAtADialog: true) {
        case false:
            // Pages did not handle Shift+Left: maybe not the paste either. Not known (#191).
            throw PagesBridgeError.insertNotConfirmed
        case nil:
            try await FreeTime.sleep(for: .milliseconds(100)) // cannot tell: give it time
            clipboard.keysHandled()
        case true: break
        }
    }

    /// The paste was sent, its result is not known: the next commit looks with Cmd+C whether
    /// our picture is before the caret (`.lastInsert`) and replaces it only then, so it never
    /// goes in twice and never replaces anything else.
    func pasteNotConfirmed(_ pdf: EquationPDF) {
        target = .lastInsert
        lastInsertPDF = pdf.data
        mustFindTheEquation = true
    }

    /// A new commit, removal or native insert: nothing is known of Pages yet. After the first try the
    /// user can have changed the selection. Only the first paste may replace what is selected.
    func startOver() {
        if triedBefore {
            selectionUnchanged = false
            if target == .caret { selectionUnknown = true }
        }
        triedBefore = true
        caretIsProven = false
        pasteSent = false
        deleteStarted = false
        mouseAtStart = nil
        seenDialog = nil
        (selectedMark, oldZeroWidthSpaceMayFollow) = (nil, false)
    }

    /// The first step in Pages. A mouse button that is down: the caret still moves. Keys of the last
    /// commit that Pages has not handled: they come before ours, and change what ours find. A second
    /// Cmd+V over the selection of two late Shift+Left replaced the user's text (seen on screen).
    /// Nothing is sent before both are over.
    func waitUntilPagesIsReady() async throws {
        var time = FreeTime()
        let end = time.now + .seconds(keysTimeout)
        while true {
            while mouse().isDown {
                guard time.now < end else {
                    Diag.log(.commit, .error, "a mouse button is down: nothing sent")
                    throw clipboard.equationMayComeLate ? PagesBridgeError.insertNotConfirmed : .mouseUsed(pasted: false)
                }
                try await time.pause(.milliseconds(20))
            }
            guard try await clipboard.waitForTheKeys(keysTimeout) else {
                Diag.log(.commit, .error, "Pages has not handled the last keys: nothing sent")
                throw clipboard.equationMayComeLate ? PagesBridgeError.insertNotConfirmed : .keysNotHandled
            }
            // Only presses count from here on, so no button may be down now: its release would move the caret.
            let now = mouse()
            guard now.isDown else {
                mouseAtStart = now
                break
            }
        }
        unansweredCopy = nil
    }

    /// Sends `key` to Pages. The one place where the commit's keys go out: only while Pages is the
    /// front app and the user did nothing since the commit began to look. With another app in front
    /// the key would go there (the user switched apps right after Cmd+W, #191); after a click, what
    /// the commit has seen of the caret and the selection is not true any more.
    /// `isTheMark`: this Cmd+V has no equation, this Backspace deletes none.
    func sendToPages(_ key: KeySender.Key, isTheMark: Bool = false) throws {
        try stopIfTheUserActed()
        if key == .copy { try clipboard.keepNewCopy() }
        let posted = movesInTextOrder ? key.inTextOrder : key
        // To Pages' process only, never to the front app (#191). With no pause: Pages handles the keys in
        // order, and each step that needs one of them handled waits until Pages shows it.
        if let k = keys as? KeySender { try k.posting(to: app.processIdentifier, gap: 0).send(posted) } else { try keys.send(posted) }
        needsAPause = true
        if key == .paste, !isTheMark {
            pasteSent = true
            mustFindTheEquation = true
        }
        if key == .backspace, !isTheMark { deleteStarted = true }
        clipboard.sent(key, to: pagesToAsk)
    }

    private func stopIfTheUserActed() throws {
        try stopIfPagesLostTheFront()
        guard let mouseAtStart, mouse().presses != mouseAtStart.presses else { return }
        Diag.log(.commit, .error, "the mouse was used during the commit: stop")
        Flow.current?.set(.mouseSource, .token(mouseWatch == nil ? MouseSource.buttonState : .eventTap))
        Flow.current?.set(.mousePressAfterMs, .int(Int(mouseWatchedSince.duration(to: .now) / .milliseconds(1))))
        if pasteSent { target = .lastInsert; lastInsertPDF = pastedPDF } // looked for next time
        throw PagesBridgeError.mouseUsed(pasted: pasteSent)
    }

    private func stopIfPagesLostTheFront() throws {
        guard !pagesIsFront() else { return }
        Diag.log(.commit, .error, "Pages is no longer in front: stop")
        if pasteSent { target = .lastInsert; lastInsertPDF = pastedPDF } // checked next time
        throw PagesBridgeError.pagesLostFront(pasted: pasteSent)
    }

    private var pagesToAsk: ClipboardLoan.Pages {
        let app = app, isRunning = isRunning, answers = pagesAnswers, mouse = mouse
        return .init(isRunning: { isRunning(app) }, answers: { await answers(app.processIdentifier) }, mouse: mouse)
    }

    /// Pages quit since the editor opened: use the Pages that runs now, if any. Its document
    /// came back from a restore, so our old picture and selection are not known there: the
    /// equation goes in at its caret, after any selection (#182).
    func usePagesThatRuns() throws {
        guard !isRunning(app) else { return }
        guard let now = findPages(), isRunning(now) else { throw PagesBridgeError.pagesNotRunning }
        Diag.log(.commit, .notice, "Pages was relaunched (pid \(app.processIdentifier) -> \(now.processIdentifier)): insert at its caret")
        app = now
        insertAtTheCaret()
        lastInsertPDF = nil
        markMayBeThere = false
    }

    /// The equation goes in at the caret. What is selected there now is not the user's wish to
    /// replace it: it stays, and the equation goes in after it.
    /// `theOldOneStays`: nothing was deleted, so the user can still click the old one (`selectTheOldOneAgain`).
    private func insertAtTheCaret(theOldOneStays: Bool = false) {
        target = .caret
        self.theOldOneStays = theOldOneStays
        selectionUnknown = true
        unknownSelectionExit = .right
        mustFindTheEquation = false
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
        // Something is selected that is not text: the last equation, if the user clicked it. The
        // commit looks at it.
        if target != .caret || theOldOneStays, selection.hasSelection(pid: app.processIdentifier) == true { return }
        for _ in 1...3 {
            try await FreeTime.sleep(for: .milliseconds(50))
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
        noteTheDialog("Pages shows a dialog: nothing pasted")
        throw PagesBridgeError.pagesShowsDialog
    }

    private func noteTheDialog(_ message: String) {
        let dialog = dialogs.openDialog(pid: app.processIdentifier)
        seenDialog = dialog
        Diag.log(.commit, .error, message, fields: ["dialog": .token(dialog)])
    }

    /// The open could not read the selection (#178), or the commit before this one stopped: read it
    /// now. A selection stays: Right puts the caret after it and the equation goes in there. No
    /// answer at all: nothing is pasted (`noCopyAnswer`), the equation stays in the editor.
    /// True when it sent Right.
    @discardableResult
    func keepAnUnknownSelection() async throws -> Bool {
        guard selectionUnknown, target == .caret else { return false }
        let selected: Look
        do { selected = try await steadyLook(expecting: .caret, limit: lateCopyTimeout) } catch PagesBridgeError.keysNotHandled {
            Diag.log(.commit, .error, "Pages did not answer: nothing pasted")
            throw PagesBridgeError.noCopyAnswer
        }
        if selected == .selection {
            Diag.log(.commit, .info, "a selection not known: leave it, nothing replaced")
            try sendToPages(unknownSelectionExit)
            guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
        }
        selectionUnknown = false
        unknownSelectionExit = .right
        return selected == .selection
    }

    /// `.selection`: Right, then Backspace for each selected character, from the caret.
    /// Backspace on the selection made Pages' smart delete take the space before it too
    /// (#109), and a paste over it took the old picture's shift.
    func deleteSelection() async throws {
        guard target == .selection else { return }
        // From here on the caret is on its way to the end of the old picture. A stop leaves it there
        // or near it: the next commit looks for the picture again, as after an Update.
        try await selectTheOldPictureAlone()
        // The selection first, as in `deleteTheMark`.
        guard try await waitForSelection(true) != false else { throw PagesBridgeError.keysNotHandled }
        try sendToPages(.right)
        // Pages has handled the Right, and the Cmd+C before it: no Backspace while a key waits.
        guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
        mustFindTheEquation = true
        for _ in 0..<max(selectedLength, 1) { try sendToPages(.backspace) }
        insertAtTheCaret()
    }

    /// Only the picture was selected: its U+200B may follow. Right twice, Shift+Left twice, and
    /// Cmd+C: the picture and the character after it, or at the end of the text the character before
    /// it and the picture. Looked at before the Backspace: after it, at the end of the document, the
    /// caret went back before the letter in front of the picture (#179). It leaves a selection
    /// that ends with what is to be deleted, and sets `selectedLength`.
    private func selectWithWhatFollows() async throws {
        let start = ContinuousClock.now
        for key in [KeySender.Key.right, .right, .shiftLeft, .shiftLeft] {
            try sendToPages(key)
            guard key == .right else { continue }
            guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
        }
        guard try await selectionComes() else { throw PagesBridgeError.keysNotHandled }
        // The first Cmd+C after Pages comes to the front can take over a second (#132).
        let copied = try await copySelectionOrLeaveIt(characters: 2)
        let characters = Array(copied.text), picture = Character("\u{FFFC}")
        let follows = copied.scalars.suffix(2) == ["\u{FFFC}", "\u{200B}"]
        Diag.log(.commit, .info, "U+200B check: \(Self.ms(since: start)) ms, \(characters.count) characters, U+200B: \(follows ? "yes" : "no")")
        if characters == [picture, picture] {
            try await selectOursOfTwo()
            selectedLength = 1
        } else if copied.equation != selectedEquation {
            Diag.log(.commit, .error, "the selection in Pages is not what was expected: nothing deleted")
            try sendToPages(.right)
            insertAtTheCaret(theOldOneStays: true)
            throw PagesBridgeError.selectionChanged
        } else if follows {
            selectedLength = 2
        } else if characters.count == 2, characters[0] == picture, characters[1] != picture {
            // The user's character follows: the caret goes between the two with the Right of the caller.
            try sendToPages(.left)
            guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
            selectedLength = 1
        } else if characters.last == picture, characters.count == 1 || characters[0] != picture {
            selectedLength = 1 // the end of the text
        } else {
            Diag.log(.commit, .error, "the selection in Pages has more than was expected: nothing deleted")
            try sendToPages(.right)
            insertAtTheCaret(theOldOneStays: true)
            throw PagesBridgeError.selectionChanged
        }
    }

    /// Ours and the equation directly before or after it are selected (#603): look at each one alone. It leaves
    /// ours selected, or the caret directly before it. Two equal ones: nothing says which one the user selected.
    private func selectOursOfTwo() async throws {
        try sendToPages(.left)
        guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
        var isOurs: [Bool] = []
        for keys in [[KeySender.Key.right, .shiftLeft], [.right, .right, .shiftLeft]] {
            for key in keys { try sendToPages(key) }
            let copied = try await copySelectionOrLeaveIt(characters: 1)
            isOurs.append(copied.isEquation(selectedEquation) && copied.characters == 1)
        }
        guard isOurs[0] != isOurs[1] else {
            Diag.log(.commit, .error, "not clear which of the two equations is the old one: nothing deleted")
            try sendToPages(.right)
            insertAtTheCaret(theOldOneStays: true)
            throw PagesBridgeError.selectionChanged
        }
        if isOurs[0] {
            try sendToPages(.left)
            guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
            try sendToPages(.left)
        }
    }

    /// Backspace on the old picture, selected as an object, is sent, and the caret is where it was: if its
    /// U+200B follows, delete it too, so the new picture's U+200B is the only one (#141).
    /// Shift+Right, Cmd+C, with no wait before them: the menus can show the object for about a second
    /// after the Backspace (#475). The answer shows that Pages has handled the Backspace.
    /// - one U+200B: Right, Backspace.
    /// - one character + U+200B: at the end of the document, Shift+Right over a last U+200B
    ///   takes the character before it too (#187). It is still that U+200B: Right, Backspace,
    ///   and the caret is where it was.
    /// - other text: Left takes the caret back (the left edge of the selection).
    /// - the object: Pages did not take the Backspace. Stop.
    /// - no clear answer: the menus decide. Selected text: Left, at worst the old U+200B stays, which nobody
    ///   sees. A caret: the end of the text. If Pages handles the Shift+Right late all the same,
    ///   the Shift+Left and the Right after it leave a caret, so no paste goes over the user's text. No
    ///   caret at all: it was a floating picture. Stop.
    /// The log has counts only (#189).
    private func dropZeroWidthSpaceAhead() async throws {
        let start = ContinuousClock.now
        unknownSelectionExit = .left // the character after the caret may still be selected (#202)
        try sendToPages(.shiftRight)
        guard let text = try await textAhead() else {
            try sendToPages(.shiftLeft)
            _ = try await selectionComes() // the character before the caret, if there is one
            try sendToPages(.right)
            guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
            unknownSelectionExit = .right
            return
        }
        let isZW = text == ["\u{200B}"] || (text.count == 2 && text[1] == "\u{200B}" && text[0] != "\u{200B}")
        Diag.log(.commit, .info, "U+200B check: \(Self.ms(since: start)) ms, \(text.count) characters, U+200B: \(isZW ? "yes" : "no")")
        // The selection first: the menus can still show the caret of before the Shift+Right, and that one
        // does not say that Pages has handled the next key.
        guard try await waitForSelection(true) != false else { throw PagesBridgeError.keysNotHandled }
        try sendToPages(isZW ? .right : .left)
        guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
        if isZW {
            try sendToPages(.backspace)
            Diag.log(.commit, .info, "the old picture's U+200B removed")
        }
        unknownSelectionExit = .right
    }

    /// What the Shift+Right after the delete of the clicked picture selected. nil: nothing, the end of the
    /// text. Empty: text, not known which. Throws when the picture is still there, or no caret.
    private func textAhead() async throws -> [Unicode.Scalar]? {
        let quiet = Duration.seconds(min(Self.nothingToSelect, keysTimeout))
        var shown: (look: Look, since: ContinuousClock.Instant)?
        var lastLook: ContinuousClock.Instant?
        var nothing: Look?
        let answer: PagesCopy.Answer<Copied>
        do {
            // The first Cmd+C after Pages comes to the front can take over a second (#132).
            answer = try await copySelection(characters: 2) { now in
                // Not often: each look takes some of Pages' time, and the answer is what counts.
                guard let last = lastLook, now - last >= .milliseconds(50) else {
                    lastLook = lastLook ?? now
                    return false
                }
                lastLook = now
                let look = try self.look()
                if shown?.look != look { shown = (look, now) }
                guard look == .caret || look == .noText, let since = shown?.since, now - since >= quiet else { return false }
                nothing = look
                return true
            }
        } catch let e as PagesBridgeError where !e.stopsTheKeys {
            try sendToPages(.left)
            unknownSelectionExit = .right
            throw e
        }
        switch answer {
        case .read(let copied) where copied.isObject:
            Diag.log(.commit, .error, "the clicked picture is still selected after the Backspace: stop")
            throw PagesBridgeError.keysNotHandled
        case .read(let copied) where !copied.text.isEmpty:
            return copied.scalars
        case .none where nothing == .caret:
            return nil
        case .none where nothing == .noText:
            Diag.log(.commit, .error, "Pages has no caret after the delete: stop")
            throw PagesBridgeError.noTextCaret
        default:
            return try await selectionComes(ofText: true) ? [] : nil
        }
    }

    // MARK: Looks at Pages

    /// What Pages' menus say of the selection (all four checked on screen, with Pages in front).
    enum Look {
        /// Edit > Copy is off and Insert > Line Break is on: a caret in the text.
        case caret
        /// Copy is on. Line Break: on for text, off for a clicked picture.
        case selection
        /// Both are off: nothing is selected (after Esc), or Pages is not the active app yet, and all
        /// its menu items are off. No sign of a caret.
        case noText
        case noAnswer
    }

    /// One look, with Pages in front before and after it.
    func look() throws -> Look {
        try stopIfTheUserActed()
        let pid = app.processIdentifier
        let selected = selection.hasSelection(pid: pid)
        let inText = selected == false ? textCaret.hasTextFocus(pid: pid) : nil
        try stopIfTheUserActed()
        return switch selected {
        case true?: .selection
        case false?: inText == false ? .noText : .caret
        case nil: .noAnswer
        }
    }

    /// A caret or a selection. What the commit does not expect counts only when Pages repeats it.
    private func steadyLook(expecting: Look, limit: TimeInterval? = nil) async throws -> Look {
        guard selection.canRead else { return expecting }
        var time = FreeTime()
        let start = time.now
        let end = start + .seconds(limit ?? keysTimeout)
        var last: Look?
        var times = 0
        var answered = false
        while true {
            let now: Look
            do { now = try look() } catch PagesBridgeError.mouseUsed(pasted: false) where !answered && time.now > start + .seconds(1) {
                // The user waited and clicked: the click is not the reason (#665).
                Diag.log(.commit, .error, "Pages gave no answer before the click")
                throw PagesBridgeError.noCopyAnswer
            }
            answered = answered || now != .noAnswer
            times = now == last ? times + 1 : 1
            last = now
            if now == .selection || (now == .caret && (expecting == .caret || times > 3)) { return now }
            guard time.now < end else {
                if now == .caret { return now }
                Diag.log(.commit, .error, "Pages shows no caret and no selection in time")
                throw now == .noText ? PagesBridgeError.noTextCaret : .keysNotHandled
            }
            try await time.pause(.milliseconds(now == .noAnswer ? 20 : 50))
        }
    }

    /// Waits until Pages has a selection (`want` true) or a caret (false): the keys sent
    /// before are handled. nil when the state cannot be read (the step goes on as before),
    /// false on timeout.
    /// `stopsAtADialog`: the paste is out, and a dialog that comes now takes the keys (#180).
    func waitForSelection(_ want: Bool, stopsAtADialog: Bool = false) async throws -> Bool? {
        guard selection.canRead else { return nil }
        let wanted = want ? Look.selection : .caret
        var time = FreeTime()
        let end = time.now + .seconds(keysTimeout)
        var looks = 0
        while true {
            // No answer now (Pages busy, #188): keep asking; Pages has not handled the keys yet.
            let now = try look()
            if now == wanted { return true }
            looks += 1
            if stopsAtADialog, looks % 20 == 0, dialogs.showsDialog(pid: app.processIdentifier) == true {
                noteTheDialog("Pages showed a dialog during the paste")
                throw PagesBridgeError.pagesShowedDialogDuringInsert
            }
            guard time.now < end else {
                Diag.log(.commit, .error, "Pages did not handle the keys in time (\(now), expected \(wanted))")
                return false
            }
            try await time.pause(.milliseconds(10))
        }
    }

    /// After a Shift+arrow. False: Pages shows a caret all the time, so there is nothing to select
    /// (the start or the end of the text). Throws while Pages is busy: that says nothing.
    /// `ofText`: a selected object does not count.
    private func selectionComes(ofText: Bool = false) async throws -> Bool {
        guard selection.canRead else { return true }
        var time = FreeTime()
        let end = time.now + .seconds(keysTimeout)
        let quiet = Duration.seconds(min(Self.nothingToSelect, keysTimeout))
        var caretSince: ContinuousClock.Instant?
        while true {
            let now = try look()
            if now == .selection, !ofText || textCaret.hasTextFocus(pid: app.processIdentifier) != false { return true }
            if now == .caret {
                let since = caretSince ?? time.now
                caretSince = since
                if time.now - since >= quiet { return false }
            } else {
                caretSince = nil
                guard time.now < end else {
                    Diag.log(.commit, .error, "Pages did not handle the keys in time (\(now))")
                    throw now == .noText ? PagesBridgeError.noTextCaret : .keysNotHandled
                }
            }
            try await time.pause(.milliseconds(10))
        }
    }

    /// What Cmd+C copied.
    struct Copied {
        var equation: Equation?
        var isObject: Bool
        /// The rich text when there, else the plain one.
        var text: String
        /// The text has more than our one picture: other text or a second picture.
        var hasMore: Bool
        /// How many characters the copied text selection has (the picture, and its U+200B when
        /// selected too). 1 when the rich text is not there.
        var characters: Int
        /// A character of it has a Baseline Shift, or is raised or lowered; true also when it is not known.
        var isShifted: Bool
        private var lineIsRightToLeft = false
        /// The character before the invisible ones at the end is of a right-to-left script, and the line goes from left to right.
        var isRightToLeftWordInALeftToRightLine: Bool {
            guard !lineIsRightToLeft, let last = scalars.last(where: { $0 != "\u{200B}" }) else { return false }
            return switch last.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFE, 0x10800...0x10FFF, 0x1E800...0x1EFFF: true
            default: false
            }
        }
        /// The rich text and, for a picture in it, our equation: all that Pages says of selected text.
        private var isWholeText: Bool
        var scalars: [Unicode.Scalar] { Array(text.unicodeScalars) }

        @MainActor
        init(_ pb: NSPasteboard, characters most: Int? = nil) {
            let found = PagesSelection.equationPDF(on: pb)
            equation = found?.contents.equation
            isObject = found?.isObjectSelection ?? false
            // Read one time: it is most of the time of a look at the copy.
            let rich = [PagesHost.flatRTFD, .rtfd].lazy.compactMap { pb.data(forType: $0) }
                .compactMap { d in NSAttributedString(rtfd: d, documentAttributes: nil).map { Self.withoutLabel($0, of: d, characters: most) } }.first
            text = rich?.string ?? pb.string(forType: .string) ?? ""
            let rest = text.unicodeScalars.filter { $0 != "\u{200B}" } // the app itself puts it in
            // The rich text (flat RTFD) has U+FFFC for each picture; the plain text is not reliable
            // (Pages writes a picture as a space, and drops it at the ends of a selection).
            hasMore = !isObject && (rest.count > 1 || (rich != nil && rest.count == 1 && rest.first != "\u{FFFC}"))
            characters = max(rich?.length ?? 1, 1)
            var shifted = rich == nil
            rich?.enumerateAttributes(in: NSRange(location: 0, length: rich?.length ?? 0)) { attributes, _, _ in
                for key in [NSAttributedString.Key.baselineOffset, .superscript]
                where (attributes[key] as? NSNumber)?.doubleValue ?? 0 != 0 { shifted = true }
            }
            isShifted = shifted
            if let rich, rich.length > 0, let style = rich.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle {
                lineIsRightToLeft = style.baseWritingDirection == .rightToLeft
            }
            let types = pb.types ?? []
            isWholeText = !isObject && (types.contains(PagesHost.flatRTFD) || types.contains(.rtfd)) && !text.isEmpty
                && (equation != nil || !text.unicodeScalars.contains("\u{FFFC}"))
        }

        /// In a list item, macOS puts the label of the item before its text, also for a part of the item: a tab,
        /// the bullet or number, a tab. Pages has no such characters in the text. The user's text can look the
        /// same, so it must be sure: there is more than the app selected, or it is the marker of that list.
        /// Else it stays, and counts as text.
        static func withoutLabel(_ rich: NSAttributedString, of rtfd: Data, characters most: Int?) -> NSAttributedString {
            guard rich.length > 0, rtfd.range(of: Data("{\\listtext".utf8)) != nil,
                  let style = rich.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle,
                  let list = style.textLists.last,
                  let label = rich.string.range(of: "^\t[^\t\n]*\t", options: .regularExpression),
                  most.map({ rich.string.count > $0 }) == true || isMarker(rich.string[label].dropFirst().dropLast(), of: list)
            else { return rich }
            return rich.attributedSubstring(from: NSRange(label.upperBound..., in: rich.string))
        }

        private static func isMarker(_ text: Substring, of list: NSTextList) -> Bool {
            // The number in it, or for letters and Roman numerals one after the other.
            let number = Int(text.filter(\.isNumber))
            return (number.map { [$0] } ?? Array(1...500)).contains { list.marker(forItemNumber: $0) == text }
        }

        /// All there is to know, though Pages may still write. `clicked`: the menus show that an object is
        /// selected, not text. Then our equation is all. The copy alone does not say that: a type for the
        /// text around the equation can still be missing.
        func isWhole(clicked: Bool) -> Bool { isWholeText || (clicked && isObject && equation != nil) }

        /// `wanted` and nothing else, clicked or selected as text.
        func isEquation(_ wanted: Equation?) -> Bool {
            wanted != nil && equation == wanted && !hasMore && (isObject || scalars.contains("\u{FFFC}"))
        }
        /// The picture of `wanted` and its U+200B.
        func isOnly(_ wanted: Equation?) -> Bool {
            isEquation(wanted) && !isObject && scalars == ["\u{FFFC}", "\u{200B}"]
        }
        /// Characters that the app puts in, and nothing else.
        var isInvisible: Bool { !isObject && !hasMore && !text.isEmpty && !scalars.contains("\u{FFFC}") }
        /// A picture or a U+200B: maybe ours.
        var hasOurCharacters: Bool { scalars.contains("\u{FFFC}") || scalars.contains("\u{200B}") }
    }

    /// Cmd+C on what is selected. Pages can take over a second to answer right after it comes to the
    /// front (#132).
    /// `clicked`: the menus show that an object is selected, not text.
    /// `characters`: the app selected so many at most. nil: the user selected.
    private func copySelection(
        clicked: Bool = false, characters: Int? = nil,
        nothingToCopy: @escaping @MainActor (ContinuousClock.Instant) throws -> Bool = { _ in false }
    ) async throws -> PagesCopy.Answer<Copied> {
        try await copy(timeout: objectCopyTimeout, read: { Copied($0, characters: characters) }, isWhole: { $0.isWhole(clicked: clicked) },
                       nothingToCopy: nothingToCopy)
    }

    /// The same for a selection that our Shift+Left made: with no clear answer, Right leaves it.
    private func copySelectionOrLeaveIt(characters: Int? = nil) async throws -> Copied {
        do {
            return try await copySelection(characters: characters).value()
        } catch let error as PagesBridgeError where !error.stopsTheKeys {
            Diag.log(.commit, .error, "no clear answer to Cmd+C: nothing changed")
            try sendToPages(.right)
            throw error
        }
    }

    // MARK: The empty close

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

    public func editorAsksForKeyboard() { keyboardHold.arm(editorIsKey: false) }

    public func editorHasKeyboard(_ has: Bool) {
        if has { keyboardHold.arm() } else { keyboardHold.disarm() }
    }

    /// Holds started by `willCommit` that no commit or removal has taken yet. Each commit or
    /// removal takes one (or holds itself) and releases it, so the hold of a File > Update
    /// lasts through a close's commit queued behind it (#203).
    private var announcedHolds = 0

    /// Up to `releaseKeys`.
    func watchTheMouse() {
        mouseWatch?.stop()
        mouseWatch = LiveSystem.input.watchMouse()
        Diag.log(.commit, .info, "mouse presses: \(mouseWatch == nil ? "no event tap, only the button state" : "from an event tap")")
    }

    /// The hold for one commit or removal: `willCommit`'s, else a new one. Release it once.
    private func holdKeys() {
        watchTheMouse()
        if announcedHolds > 0 { announcedHolds -= 1 } else { keyboardHold.hold() }
    }

    public func removeEquation() async throws {
        holdKeys()
        startOver()
        do {
            try await removeWithKeysHeld()
        } catch {
            let error = stopped(by: error)
            releaseKeys(failed: true)
            throw error
        }
        releaseKeys(failed: false)
    }

    private func removeWithKeysHeld() async throws {
        Flow.current?.set(.commitTarget, .token(CommitTarget(target)))
        Flow.current?.set(.axGranted, .bool(isTrusted()))
        guard target != .caret || markMayBeThere else {
            Diag.log(.commit, .notice, "empty equation: nothing of ours to remove")
            return
        }
        // Only the mark of a stop can be there. Nobody sees it: no message when it stays.
        let onlyTheMark = target == .caret
        do { try await removeThePictureOrTheMark() } catch where onlyTheMark {
            Diag.log(.commit, .notice, "empty equation: the mark of the last commit stays")
        }
    }

    private func removeThePictureOrTheMark() async throws {
        try usePagesThatRuns()
        guard target != .caret || markMayBeThere else { return } // a new Pages: our picture is not known there
        guard isTrusted() else { throw PagesBridgeError.noAccessibilityPermission }
        try await clipboard.waitForTheOtherDevice()
        clipboard.borrow()
        defer { clipboard.giveBack() }
        try await bringPagesToFront()
        try refuseIfPagesShowsADialog()
        try await waitUntilPagesIsReady()
        if try await deleteTheMarkOfAStop() {
            clipboard.keysHandled()
            Diag.log(.commit, .notice, "empty equation: the mark of the last commit removed")
            return
        }
        let deleted: Bool // .object: deleted here
        do {
            deleted = try await selectTarget()
        } catch PagesBridgeError.noTextCaret where deleteStarted {
            deleted = true // a floating picture: gone, and there is no caret
        }
        if target == .selection {
            try await deleteSelection()
        } else if !deleted {
            clipboard.keysHandled()
            Diag.log(.commit, .notice, "empty equation: our picture is not at the caret, nothing removed")
            return
        }
        clipboard.keysHandled()
        lastInsertPDF = nil
        Diag.log(.commit, .notice, "empty equation: picture removed")
    }

    /// Finds the old picture and looks at it with Cmd+C. Then it is selected as text (`target` is
    /// `.selection`), or deleted (`.object`), or left as it is, with the caret for the new one
    /// (`.caret`). So a commit or a native insert that fails after this does not send the key again
    /// into the user's text (#76). When this throws, `target` makes the next commit look again.
    /// Uses `pasteboard`; the caller restores it.
    ///
    /// `.object`, `.selection` (edit again): Cmd+C must give the picture that was selected at the
    /// open (#97), clicked or selected as text. With no selection the commit goes in at the caret;
    /// with another selection nothing is sent and `selectionChanged` is thrown (the next commit goes
    /// in after that selection).
    /// Returns true when the old picture was deleted here (it was clicked).
    /// `forAPaste`: the equation is pasted next, and the U+200B of a clicked picture goes with the mark.
    @discardableResult
    func selectTarget(forAPaste: Bool = false) async throws -> Bool {
        switch target {
        case .caret: return try await selectTheOldOneAgain(forAPaste: forAPaste)
        case .lastInsert: return try await selectTheLastInsert(forAPaste: forAPaste)
        case .object, .selection:
            guard try await steadyLook(expecting: .selection) == .selection else {
                Diag.log(.commit, .info, "the picture is no longer selected (a caret): insert at the caret")
                insertAtTheCaret(theOldOneStays: true)
                return false
            }
            // Only now, with the selection seen: right after the editor gives the keyboard back, Pages'
            // menu items are all off for a moment. One look then said "no object", and the Cmd+C on the
            // picture took over a second more.
            if target == .object, selectionUnchanged, onlyAnObjectIsSelected() {
                Diag.log(.commit, .info, "the clicked picture is still selected, as the menus show: no Cmd+C")
                try await deleteTheClickedPicture(forAPaste: forAPaste)
                return true
            }
            // Cmd+C first: Backspace must only delete our picture (#97). Without an answer nothing
            // is pasted: a paste over the selected picture makes a floating copy.
            let start = ContinuousClock.now
            let copied = try await copySelection(clicked: onlyAnObjectIsSelected()).value()
            Diag.log(.commit, .info, "selected picture check: Cmd+C answered in \(Self.ms(since: start)) ms")
            guard copied.isEquation(original) else {
                Diag.log(.commit, .error, "the selection in Pages changed: nothing deleted")
                insertAtTheCaret(theOldOneStays: true) // the next commit must not paste over it
                throw PagesBridgeError.selectionChanged
            }
            return try await take(copied, forAPaste: forAPaste)
        }
    }

    /// Our equation is selected and nothing else.
    private func take(_ copied: Copied, forAPaste: Bool) async throws -> Bool {
        guard copied.isObject else {
            selectedLength = copied.characters
            selectedEquation = copied.equation
            target = .selection
            return false
        }
        try await deleteTheClickedPicture(forAPaste: forAPaste)
        return true
    }

    /// `.caret` in an edit: a close found something else selected and left the old picture in the document. The user
    /// can have clicked it, or selected it, since (#592).
    private func selectTheOldOneAgain(forAPaste: Bool) async throws -> Bool {
        guard theOldOneStays, let original, try await steadyLook(expecting: .caret) == .selection else { return false }
        let copied = try await copySelection(clicked: onlyAnObjectIsSelected()).value()
        if copied.isEquation(original) { return try await take(copied, forAPaste: forAPaste) }
        // Another object: no key leads from it into the text.
        if copied.isObject { throw PagesBridgeError.noTextCaret }
        return false
    }

    /// `.lastInsert`: our picture and its U+200B are before the caret, or a stop left them selected,
    /// or some keys of the last commit were late or thrown away and the caret is one place off. Or
    /// the old picture was deleted, and it is only there if the user brought it back. What Cmd+C
    /// copies tells. If it is not our picture (the user clicked elsewhere, #79), Right puts
    /// the caret back and the commit goes in at the caret.
    private func selectTheLastInsert(forAPaste: Bool) async throws -> Bool {
        let last = lastInsertPDF.flatMap(PDFReader.read)?.equation ?? original
        var selected = try await steadyLook(expecting: .caret) == .selection
        var exit = selected ? unknownSelectionExit : .right // a selection of our look-ahead (#202)
        var back = 2 // the picture and its U+200B
        for _ in 1...3 {
            if !selected {
                for _ in 0..<back { try sendToPages(.shiftLeft) }
                if try await !selectionComes() {
                    // The start of the text, or Pages threw the keys away: one time more.
                    for _ in 0..<back { try sendToPages(.shiftLeft) }
                    guard try await selectionComes() else { break } // not our picture
                }
            }
            let copied = try await copySelectionOrLeaveIt(characters: selected ? nil : back)
            if copied.isEquation(last) || copied.isEquation(pastedOver) { return try await take(copied, forAPaste: forAPaste) }
            try sendToPages(copied.scalars.last == "\u{200B}" ? .right : exit)
            exit = .right
            guard try await waitForSelection(false) != false else { throw PagesBridgeError.keysNotHandled }
            selected = false
            // Look again from the end of that selection when our picture can be there: it was too long,
            // or too short.
            let text = copied.scalars
            if text.count > 1, text.last == "\u{FFFC}" {
                back = 1
            } else if text == ["\u{200B}"] || (text.count > 2 && text.suffix(2) == ["\u{FFFC}", "\u{200B}"]) {
                back = 2
            } else {
                break
            }
        }
        if mustFindTheEquation {
            Diag.log(.commit, .error, "the last paste is not at the caret: stop")
            throw equationNotFound(lastInsertPDF)
        }
        Diag.log(.commit, .info, "the caret moved since the last commit: insert at the caret")
        insertAtTheCaret()
        return false
    }

    /// Thrown away by Pages, or in at a place that the caret has left: the app cannot tell, and says so
    /// once. After that the user has looked: the next close replaces the equation if they clicked it,
    /// else it puts it in at the caret.
    private func equationNotFound(_ pdf: Data?) -> PagesBridgeError {
        target = .lastInsert
        lastInsertPDF = pdf
        mustFindTheEquation = false
        return .equationNotFound
    }

    /// Something is selected and it is not text: Insert > Line Break is off.
    private func onlyAnObjectIsSelected() -> Bool {
        (try? look()) == .selection && textCaret.hasTextFocus(pid: app.processIdentifier) == false
    }

    /// Backspace on the clicked picture, then its U+200B. Pages lost the front: nothing was sent, the
    /// picture is still selected; `target` stays, and the retry deletes it (#202).
    private func deleteTheClickedPicture(forAPaste: Bool) async throws {
        try sendToPages(.backspace)
        insertAtTheCaret()
        guard forAPaste else { return try await dropZeroWidthSpaceAhead() }
        oldZeroWidthSpaceMayFollow = true
        // The menus show the object for about a second more, or for 0.3 s with this key.
        try sendToPages(.forTheMenus)
        try await waitForTheCaretAfterTheDelete()
        if goesInWithNoSelection, let actions = selection as? any LastActionReading, let name = pasteName.name {
            _ = try await lastAction(actions, isNot: name, within: min(keysTimeout, Self.firstPasteWait))
        }
    }

    /// The clicked picture is deleted: Pages showed an object and shows a caret now. No caret for a moment: it
    /// was a floating picture. Stop: a paste would make another one.
    private func waitForTheCaretAfterTheDelete() async throws {
        var time = FreeTime()
        let end = time.now + .seconds(keysTimeout)
        let quiet = Duration.seconds(min(Self.nothingToSelect, keysTimeout))
        var noTextSince: ContinuousClock.Instant?
        while true {
            let now = try look()
            if now == .caret { return }
            noTextSince = now == .noText ? noTextSince ?? time.now : nil
            if let since = noTextSince, time.now - since >= quiet {
                Diag.log(.commit, .error, "Pages has no caret after the delete: stop")
                throw PagesBridgeError.noTextCaret
            }
            guard time.now < end else {
                Diag.log(.commit, .error, "the clicked picture is still selected after the Backspace: stop")
                throw PagesBridgeError.keysNotHandled
            }
            try await time.pause(.milliseconds(10))
        }
    }

    static func ms(since t: ContinuousClock.Instant) -> Int { Int((ContinuousClock.now - t) / .milliseconds(1)) }

    /// Cmd+C on `pasteboard`; `read` gets Pages' answer from it. With no answer in `timeout` it
    /// waits for a late one, so that decides too and cannot land on our paste (#175).
    func copy<Value>(timeout: TimeInterval,
                     read: @MainActor (NSPasteboard) -> Value,
                     isWhole: @MainActor (Value) -> Bool = { _ in false },
                     nothingToCopy: @escaping @MainActor (ContinuousClock.Instant) throws -> Bool = { _ in false }
    ) async throws -> PagesCopy.Answer<Value> {
        // The late answer to a Cmd+C of the last commit is not the answer to this one.
        if try await settleCopies() { clipboard.copyIsRead() }
        return try await PagesCopy(keys: FrontGuardedKeys(host: self), pasteboard: pasteboard, timeout: timeout,
                                   settle: { [self] start in
                                       unansweredCopy = start
                                       try clipboard.keepNewCopy() // the user's, while Pages is busy
                                       return try await settleCopies()
                                   },
                                   answered: { [clipboard] in clipboard.pagesCopied() },
                                   isRead: { [clipboard] in clipboard.copyIsRead() },
                                   pauseForTheRest: pauseForTheRestOfACopy,
                                   nothingToCopy: nothingToCopy).ask(read, isWhole: isWhole)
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
        if let activator { try await activator() } else { try await activatePages() }
        // Fast insert: our panel may still have the keyboard for a moment, with Pages the active
        // app. A third app is not waited for: `sendToPages` stops.
        await waitForKeyboard(keyboardTimeout) { pagesIsFront() || !ourAppHasKeyboard() }
    }

    /// Activates Pages and waits until it is the front app.
    public func activatePages() async throws {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return }
        Activation.yieldAndActivate(app)
        var time = FreeTime()
        let end = time.now + .seconds(activationTimeout)
        while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
            guard time.now < end else { throw PagesBridgeError.pagesNotFrontmost }
            try await time.pause(.milliseconds(5))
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
    /// `selectionNotOnlyEquation`: the commit would paste over all of it and delete the text. Objects that
    /// are not one equation in the text throw `selectionNotInTheText`: the commit could not replace them.
    public static func editSelection(in app: NSRunningApplication, keys: any KeySending = KeySender(),
                                     pasteboard pb: NSPasteboard = UserClipboard.pasteboard,
                                     selection: any SelectionReading = MenuSelectionReader(),
                                     textCaret: any TextCaretReading = MenuTextCaretReader(),
                                     isTrusted: Bool = AccessibilityPermission.isGranted,
                                     copyTimeout: TimeInterval = 3.0,
                                     selectionTimeout: TimeInterval = 0.6,
                                     pauseForTheRest: (@MainActor () async throws -> Void)? = nil,
                                     pagesAnswers: (@Sendable (pid_t) async -> Bool)? = nil) async throws -> PagesHost? {
        // What the read found goes on its span, `mtr.edit_again.read` (#319): a token, never
        // the selection itself.
        let span = Flow.current
        do {
            let host = try await readSelection(in: app, keys: keys, pasteboard: pb, selection: selection,
                                               textCaret: textCaret,
                                               isTrusted: isTrusted, copyTimeout: copyTimeout,
                                               selectionTimeout: selectionTimeout,
                                               pauseForTheRest: pauseForTheRest ?? PagesCopy.pauseForTheRest,
                                               pagesAnswers: pagesAnswers ?? { await AXElement.appAnswers($0) })
            span?.set(.selectionState, .token(host.map { h in
                h.selectionUnknown ? SelectionState.unknownBusy : h.target == .object ? .object : .text
            } ?? SelectionState.none))
            return host
        } catch {
            let isMixed = (error as? PagesBridgeError)?.code == .selectionNotOnlyEquation
            span?.set(.selectionState, .token(isMixed ? SelectionState.mixed : .error))
            throw error
        }
    }

    private static func readSelection(in app: NSRunningApplication, keys: any KeySending, pasteboard pb: NSPasteboard,
                                      selection: any SelectionReading, textCaret: any TextCaretReading,
                                      isTrusted: Bool, copyTimeout: TimeInterval, selectionTimeout: TimeInterval,
                                      pauseForTheRest: @escaping @MainActor () async throws -> Void,
                                      pagesAnswers: @escaping @Sendable (pid_t) async -> Bool) async throws -> PagesHost? {
        guard isTrusted else { throw PagesBridgeError.noAccessibilityPermission }
        // Edit > Copy off: a plain caret, a new equation at once (no Cmd+C, no wait). With a
        // selection, Cmd+C may take a while if Pages is still busy with the keys that made it
        // (0.3 s missed a picture + U+200B selection, #143).
        // A read with no answer (Pages busy, each read gives up after 0.5 s) is read again
        // for a moment (#169).
        var time = FreeTime()
        let end = time.now + .seconds(selectionTimeout)
        var selected = selection.hasSelection(pid: app.processIdentifier)
        while selected == nil, selection.canRead, time.now < end {
            try await time.pause(.milliseconds(20))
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
        try await clipboard.waitForTheOtherDevice()
        clipboard.borrow()
        defer { clipboard.giveBack() }

        // Our Cmd+C goes to this Pages only (#191).
        let keys = OpenKeys(keys: (keys as? KeySender)?.posting(to: app.processIdentifier) ?? keys) {
            clipboard.sent($0, to: .init(isRunning: { !app.isTerminated }, answers: { await pagesAnswers(app.processIdentifier) }))
        }
        let copy = PagesCopy(keys: keys, pasteboard: pb, timeout: copyTimeout, settle: { start in
            // Nothing on the pasteboard: no answer. Another program's data: Pages may still answer.
            guard pb.changeCount != start else { return false }
            return try await PagesCopy.settle(on: pb, since: start, pid: app.processIdentifier, selection: selection,
                                              limit: copyTimeout)
        }, answered: { clipboard.pagesCopied() }, isRead: { clipboard.copyIsRead() }, pauseForTheRest: pauseForTheRest)
        let hasTextFocus = selected == true ? textCaret.hasTextFocus(pid: app.processIdentifier) : nil
        let clicked = hasTextFocus == false
        var answer: PagesCopy.Answer<Copied>
        do {
            answer = try await copy.ask({ Copied($0) }, isWhole: { $0.isWhole(clicked: clicked) })
        } catch PagesBridgeError.noCopyAnswer {
            answer = .unclear
        }
        switch answer {
        case .read(let copied):
            guard let equation = copied.equation else {
                guard hasTextFocus == true, copied.isInvisible else { return nil }
                do {
                    return try await equation(before: copied, keys: keys, copy: copy, clipboard: clipboard).map {
                        PagesHost(app: app, editing: $0.equation, target: .selection, selectedLength: $0.characters)
                    } ?? unknownSelection() // keys went out, and no Cmd+C has shown what they left selected
                } catch {
                    try? keys.send(KeySender.Key.right.inTextOrder)
                    return unknownSelection()
                }
            }
            if copied.hasMore { throw PagesBridgeError.selectionNotOnlyEquation }
            // As the close asks before it deletes: else it could never replace this one (#476).
            guard copied.isEquation(equation) else { throw PagesBridgeError.selectionNotInTheText }
            return PagesHost(app: app, editing: equation, target: copied.isObject ? .object : .selection,
                             selectedLength: copied.isObject ? 1 : copied.characters)
        case .none where selected == true:
            // Something is selected, and Pages is late with its answer: not "only a caret".
            return unknownSelection()
        case .none:
            // No selection, only a caret: a new equation at the caret, even right after one of
            // ours. Like MathType, only a selected picture is edited again (#123).
            return nil
        case .unclear:
            // Something is selected, not known what: the commit must not replace it (#178).
            return unknownSelection()
        }
    }

    /// Only invisible characters of ours are selected. In a table cell a double-click on an equation selects its
    /// U+200B, and Pages draws the highlight over the picture too (#610). When our equation is directly before
    /// them, it is selected with them now. Else the selection is as it was, and nil. nil is no proof of that: Pages
    /// can lose a key, and the user can click.
    /// Keys go out only for such a selection, so any other Cmd+E takes no longer.
    private static func equation(before selected: Copied, keys: any KeySending, copy: PagesCopy,
                                 clipboard: ClipboardLoan) async throws -> Copied? {
        func send(_ key: KeySender.Key) throws { try keys.send(key.inTextOrder) }
        func selectAgain() throws {
            try send(.right)
            for _ in selected.scalars { try send(.shiftLeft) }
        }
        try selectAgain() // from its end, so that the next Shift+Left goes over what is before it
        var last = selected
        // The mark of a stop can be between the equation and what is selected.
        for _ in 0...mark.count {
            try send(.shiftLeft)
            try clipboard.keepNewCopy()
            let most = last.characters + 1
            let copied = try await copy.ask({ Copied($0, characters: most) }, isWhole: { $0.isWhole(clicked: false) }).value()
            guard copied.scalars.count == most, copied.scalars.suffix(last.scalars.count) == last.scalars[...] else {
                // The start of the text, or the user clicked and it is not known what is selected.
                if copied.scalars == last.scalars { try selectAgain() } else { try send(.right) }
                return nil
            }
            if copied.isEquation(copied.equation) {
                Diag.log(.open, .info, "invisible characters selected: the equation before them is selected too")
                return copied
            }
            last = copied
            guard copied.isInvisible else { break }
        }
        try selectAgain()
        return nil
    }

    static let flatRTFD = NSPasteboard.PasteboardType("com.apple.flat-rtfd")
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

/// The keys of the open, with a word for each one sent.
@MainActor
private struct OpenKeys: KeySending {
    let keys: any KeySending
    let sent: @MainActor (KeySender.Key) -> Void
    func send(_ key: KeySender.Key) throws {
        try keys.send(key)
        sent(key)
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
