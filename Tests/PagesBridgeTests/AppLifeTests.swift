// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import MathCore
import MathExport
import Testing
@testable import EditorUI
@testable import MathTypeRevival
@testable import PagesBridge

/// The app around the editor: the real `AppDelegate`, with no screen, no other app and no alert that waits.
@Suite(.serialized, .noWindowOrdering, .noVisibleWindows, .ownDefaults, .noRealTime) struct AppLifeTests {}

/// Pages, as the front app. It does not run: nothing is sent to it.
final class FakePagesApp: NSRunningApplication, @unchecked Sendable {
    override var bundleIdentifier: String? { Pages.bundleID }
    override var processIdentifier: pid_t { 99_999_999 }
    override var bundleURL: URL? { nil }
    override var isTerminated: Bool { false }
}

private final class NoLoginItem: LoginItemService {
    var isEnabled: Bool { false }
    func setEnabled(_ on: Bool) throws { Issue.record("a test changes no login item") }
}

/// The app delegate of one test, and what it asked macOS for.
@MainActor
final class AppForTest {
    let pages = FakePagesApp()
    let pasteboard = UserClipboard.pasteboard
    var front: NSRunningApplication? = .current
    var hasAccessibility: Bool {
        get { access == .granted }
        set { access = newValue ? .granted : .off }
    }
    var access = PagesAccess.granted
    /// The steps were opened; calling it is the user who allowed Pages.
    private(set) var askedForPages: [() -> Void] = []
    /// The title of the button that the user clicks in each alert.
    var click = "Cancel"
    private(set) var alerts: [NSAlert] = []
    /// "front: Pages", "front: app", in order.
    private(set) var fronts: [String] = []
    private(set) var quitAnswers: [Bool] = []
    /// The answer to a quit was "later".
    private(set) var isAskedToWait = false
    /// An alert or form of the app that is open.
    var otherModal: NSWindow?
    /// Nobody clicks in the alerts.
    var alertsStayOpen = false
    /// The user's clipboard is only in the app.
    var hasTheClipboard = false
    /// What a Cmd+E finds in Pages.
    var selection: PagesHost?
    private(set) var selectionReads = 0
    /// The reads of the document name that Pages has not answered yet.
    private var nameReads: [@MainActor @Sendable (String?) -> Void] = []
    func pagesSaysTheDocumentName() {
        nameReads.forEach { $0("Thesis") }
        nameReads = []
    }
    private(set) var delegate: AppDelegate!
    /// For the first run, and Fast Insert.
    private(set) var defaults: UserDefaults!

    init() {
        var system = AppSystem()
        system.front = { [weak self] in self?.front }
        system.pagesAccess = { [weak self] in self?.access ?? .off }
        system.askForPages = { [weak self] done in
            self?.askedForPages.append(done)
            return nil
        }
        system.setPolicy = { _ in }
        system.activate = { [weak self] in self?.comesToFront(.current) }
        system.takeFront = { [weak self] _ in self?.comesToFront(.current) }
        system.giveFront = { [weak self] app, _ in self?.comesToFront(app) }
        system.modalWindow = { [weak self] in self?.otherModal }
        system.endModal = { [weak self] in self?.otherModal = nil }
        let defaults = testDefaults("first run")
        FirstRun.suppressPagesMissing(defaults: defaults) // a Mac with no Pages
        system.defaults = defaults
        self.defaults = defaults
        system.loginItem = NoLoginItem()
        system.userIsHere = { _ in true }
        system.runModal = { [weak self] in self?.answer($0) ?? .cancel }
        system.showSheet = { [weak self] alert, _, done in done(self?.answer(alert) ?? .cancel) }
        system.readSelection = { [weak self] _ in
            self?.selectionReads += 1
            return self?.selection
        }
        system.noteTheLostHotKey = {}
        system.readDocumentName = { [weak self] _, done in self?.nameReads.append(done) }
        // Not the real ones: they are for all the tests that run now.
        system.hasTheClipboard = { [weak self] in self?.hasTheClipboard == true }
        system.giveClipboardBack = { [weak self] in
            try? await FreeTime.sleep(for: .milliseconds(20))
            self?.hasTheClipboard = false
        }
        system.answerQuit = { [weak self] in self?.quitAnswers.append($0) }
        delegate = AppDelegate(system: system, settings: EditorSettings(defaults: testDefaults("app")))
        pasteboard.clearContents()
        pasteboard.setString("OLD", forType: .string)
    }

    /// As `NSAlert.runModal`: runs the run loop in the mode of a modal panel until the app ends it.
    private func modalLoop(_ alert: NSAlert) -> NSApplication.ModalResponse {
        otherModal = alert.window
        runModally(within: 5) { otherModal == nil }
        otherModal = nil
        return .cancel
    }

    /// Runs the run loop in the mode of a modal panel until `done`, or for `limit` seconds. Another test can hold the
    /// main thread in a turn, so each turn counts as 10 ms at the most.
    private func runModally(within limit: TimeInterval, until done: () -> Bool) {
        var left = limit
        while left > 0, !done() {
            let start = ContinuousClock.now
            RunLoop.main.run(mode: .modalPanel, before: Date(timeIntervalSinceNow: 0.01))
            left -= min((ContinuousClock.now - start) / .seconds(1), 0.01)
        }
    }

    private func comesToFront(_ app: NSRunningApplication) {
        front = app
        fronts.append(app === pages ? "Pages" : "app")
    }

    private func answer(_ alert: NSAlert) -> NSApplication.ModalResponse {
        alerts.append(alert)
        if alertsStayOpen { return modalLoop(alert) }
        let i = alert.buttons.firstIndex { $0.title == click } ?? 0
        return NSApplication.ModalResponse(NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + i)
    }

    var editor: EditorWindowController? { delegate.editor }
    var clipboard: String? { pasteboard.string(forType: .string) }

    /// New Equation in the menu of the menu bar icon, and some typing.
    func newEquation(_ text: String) throws -> EditorWindowController {
        delegate.openNew(source: .statusMenu)
        let editor = try #require(editor)
        editor.type(text)
        return editor
    }

    /// An editor whose host is a test's own.
    func open(_ host: any EquationHost, _ text: String = "") throws -> EditorWindowController {
        delegate.openEditor(returnTo: nil, host: host)
        let editor = try #require(editor)
        editor.type(text)
        return editor
    }

    /// As `NSApplication.terminate`: asks the delegate, and with "later" it runs the run loop in the mode of a modal
    /// panel until the answer comes. nil: no answer, the app hangs.
    func terminate(within limit: TimeInterval = 5) -> Bool? {
        switch delegate.applicationShouldTerminate(NSApp) {
        case .terminateNow: return true
        case .terminateCancel: return false
        case .terminateLater: isAskedToWait = true
        @unknown default: return nil
        }
        runModally(within: limit) { !quitAnswers.isEmpty }
        return quitAnswers.first
    }

    /// Quit from an event, as each Quit of the user, of a log out and of another program comes.
    func quit(within limit: TimeInterval = 5) async -> Bool? {
        await withCheckedContinuation { done in
            CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) {
                MainActor.assumeIsolated { done.resume(returning: self.terminate(within: limit)) }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }
}

extension EditorWindowController {
    func type(_ text: String) {
        guard !text.isEmpty else { return }
        equationView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    var text: String { equationView.state.equation.linearText }
}

/// A document that takes some time for an insert, and can refuse it.
@MainActor
private final class SlowDocument: EquationHost {
    var returnTitle: String { "" }
    var equation: Equation?
    var fails = false
    private(set) var isOver = false
    /// The insert goes on until then.
    var mayEnd: () -> Bool = { true }
    init(_ equation: Equation? = nil) { self.equation = equation }
    func load() -> Equation? { equation }
    func commit(_ pdf: EquationPDF) async throws {
        repeat { try await FreeTime.sleep(for: .milliseconds(100)) } while !mayEnd()
        isOver = true
        if fails { throw PagesBridgeError.noTextCaret }
        equation = PDFReader.read(pdf.data)?.equation
    }
}

/// Waits until `done`, for at most `most` turns. Each has 10 ms of the clock of the test, for a timer of the app, and
/// 10 ms for what macOS does. A count, not a time: when others hold the main thread, a turn is long.
@MainActor
private func turns(_ most: Int = 500, until done: () -> Bool) async throws {
    for _ in 0..<most where !done() {
        try await FreeTime.sleep(for: .milliseconds(10))
        try await Task.sleep(for: .milliseconds(10))
    }
}

// MARK: Quit (#612)

extension AppLifeTests {

@MainActor
@Test(arguments: ["Cancel", "Quit Anyway"])
func quitAsksForAnEquationThatIsNotInADocument(_ button: String) async throws {
    let app = AppForTest()
    app.click = button
    let editor = try app.newEquation("x+1")
    #expect(await app.quit() == (button == "Quit Anyway"))
    #expect(app.alerts.map(\.messageText) == ["The equation is not in a document."])
    #expect(editor.isOpen)
    #expect(editor.text == "x+1")
    // Esc is Cancel, and Return does not throw the equation away.
    #expect(app.alerts.first?.buttons.map(\.title) == ["Quit Anyway", "Cancel"])
    #expect(app.alerts.first?.buttons.map(\.keyEquivalent) == ["", "\u{1b}"])
}

/// An editor that is away, so that the user can see a dialog of Pages, has its equation too. Cancel shows it.
@MainActor
@Test func quitAsksForAParkedEditor() async throws {
    let app = AppForTest()
    let editor = try app.newEquation("x")
    editor.park()
    #expect(await app.quit() == false)
    #expect(app.alerts.count == 1)
    #expect(editor.isOpen && !editor.isParked)
}

@MainActor
@Test func quitAsksForATeXEntryThatIsNotComplete() async throws {
    let app = AppForTest()
    let editor = try app.newEquation("")
    editor.equationView.texEntry = "\\frac{a}"
    #expect(await app.quit() == false)
}

@MainActor
@Test(arguments: ["no editor", "empty", "opened, not changed", "changed and changed back", "after an Update", "closed"])
func quitAsksNothingWhenNothingIsLost(_ what: String) async throws {
    let app = AppForTest()
    let old = Equation(root: Slot(text: "ab"))
    switch what {
    case "empty": _ = try app.newEquation("")
    case "opened, not changed": _ = try app.open(SlowDocument(old))
    case "changed and changed back":
        let editor = try app.open(SlowDocument(old), "c")
        #expect(editor.hasUnsavedEquation)
        editor.equationView.undo(nil)
        #expect(editor.text == "ab")
    case "after an Update":
        let editor = try app.open(SlowDocument(), "c")
        editor.updateHost(nil)
        await editor.commitTask?.value
    case "closed":
        let editor = try app.open(SlowDocument(), "c")
        editor.window?.performClose(nil)
        await editor.commitTask?.value
    default: break
    }
    #expect(await app.quit() == true)
    #expect(app.alerts.isEmpty)
}

@MainActor
@Test func quitAsksForAChangeAfterAnUpdate() async throws {
    let app = AppForTest()
    let editor = try app.open(SlowDocument(), "a")
    editor.updateHost(nil)
    await editor.commitTask?.value
    editor.type("b")
    #expect(await app.quit() == false)
}

/// As before: the user's clipboard goes back before the app ends, and the question comes before that.
@MainActor
@Test(arguments: [false, true])
func quitGivesTheClipboardBackFirst(unsaved: Bool) async throws {
    let app = AppForTest()
    app.hasTheClipboard = true
    _ = try app.newEquation(unsaved ? "x" : "")
    #expect(await app.quit() == !unsaved)
    #expect(app.hasTheClipboard == unsaved)
}

/// The insert comes to its end first. When it fails, its editor is open again, and the app asks.
@MainActor
@Test(arguments: [false, true])
func quitWaitsForTheCommitThatRuns(fails: Bool) async throws {
    let app = AppForTest(), document = SlowDocument()
    document.fails = fails
    document.mayEnd = { app.isAskedToWait }
    let editor = try app.open(document, "x")
    editor.window?.performClose(nil)
    #expect(editor.commitTask != nil)
    let answer = await app.quit()
    #expect(answer == !fails)
    #expect(document.isOver)
    #expect(editor.isOpen == fails)
    #expect(app.alerts.last?.messageText == (fails ? "The equation is not in a document." : nil))
}

/// New Equation while the insert of the editor before runs: that one counts too.
@MainActor
@Test func quitWaitsForTheCommitOfTheEditorBefore() async throws {
    let app = AppForTest(), document = SlowDocument()
    document.fails = true
    document.mayEnd = { app.isAskedToWait }
    try app.open(document, "x").window?.performClose(nil)
    _ = try app.newEquation("")
    #expect(await app.quit() == false)
    #expect(document.isOver)
}

/// A quit inside a job of the main queue: the question needs no later answer, so nothing hangs.
@MainActor
@Test func quitFromTheMainQueueAsksToo() async throws {
    let app = AppForTest()
    _ = try app.newEquation("x")
    let answer = await withCheckedContinuation { done in
        DispatchQueue.main.async { MainActor.assumeIsolated { done.resume(returning: app.terminate(within: 0.1)) } }
    }
    #expect(answer == false)
    #expect(app.alerts.count == 1)
}

/// Why the app must not quit itself from there while a commit runs: the answer cannot come. This is the hang that the
/// comment at `applicationShouldTerminate` is about. When this test fails, the rule there is not needed any more.
@MainActor
@Test func aLaterAnswerDoesNotComeInsideTheMainQueue() async throws {
    let app = AppForTest(), document = SlowDocument()
    document.mayEnd = { app.isAskedToWait }
    let editor = try app.open(document, "x")
    editor.window?.performClose(nil)
    let answer = await withCheckedContinuation { done in
        DispatchQueue.main.async { MainActor.assumeIsolated { done.resume(returning: app.terminate(within: 0.1)) } }
    }
    #expect(answer == nil)
    await editor.commitTask?.value
    try await turns { !app.quitAnswers.isEmpty }
    #expect(app.quitAnswers == [true])
}

}

// MARK: Cmd+E in Pages with an editor of New Equation open (#613)

extension AppForTest {
    /// Cmd+E with Pages in front, until the editor is there.
    func commandE() async {
        front = pages
        delegate.hotKeyPressed()
        await delegate.openTask?.value
    }

    /// The host of the open editor works with `document`, not with a real Pages.
    func connect(_ document: SlowPages) throws {
        let host = try #require(editor?.host as? PagesHost), menus = Menus(document)
        host.keys = document
        host.selection = menus
        host.textCaret = menus
        host.shifter = RecordingShifter(FakeSelection())
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.pauseForTheRestOfACopy = { [pasteboard] in SteppedPasteboard.finish(pasteboard) }
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesAnswers = { _ in await document.answers() }
        host.mouse = { document.mouse }
        host.pagesIsFront = { true }
        host.activator = {}
        ClipboardLoan.on(pasteboard).quiet = .zero
    }

    func close(_ editor: EditorWindowController) async {
        editor.window?.performClose(nil)
        // AppKit closes a window one time, when nothing has ordered it in again.
        if editor.isOpen, editor.windowShouldClose(editor.window!) { editor.windowWillClose(Notification(name: NSWindow.willCloseNotification)) }
        await editor.commitTask?.value
        await ClipboardLoan.on(pasteboard).waiting?.value
    }
}

private func equation(_ text: String) throws -> EquationPDF { try PDFWriter.make(Equation(root: Slot(text: text))) }

extension AppLifeTests {

@MainActor
@Test func commandEGivesAnEditorOfNewEquationItsPlaceInPages() async throws {
    let app = AppForTest(), document = SlowPages("ab", pasteboard: app.pasteboard)
    let editor = try app.newEquation("x")
    await app.commandE()
    #expect(app.editor === editor)
    #expect(editor.text == "x")
    #expect(editor.hasUnsavedEquation)
    try app.connect(document)
    document.click(1)
    await app.close(editor)
    #expect(document.itemsWithoutTheMark == [.text("a"), .picture("x"), .zeroWidthSpace, .text("b")])
    #expect(app.clipboard == "OLD")
    #expect(app.fronts.last == "Pages")
    #expect(app.alerts.isEmpty)
}

/// An equation of ours that is selected in Pages stays: selected as text, the new one goes in after it.
@MainActor
@Test func theSelectedEquationInPagesIsNotReplaced() async throws {
    let app = AppForTest(), document = SlowPages("ab", pasteboard: app.pasteboard)
    document.put("y", try equation("y"), at: 1, zeroWidthSpace: true)
    let editor = try app.newEquation("x")
    document.drag(1..<3)
    await app.commandE()
    #expect(app.selectionReads == 0)
    try app.connect(document)
    await app.close(editor)
    #expect(document.pictures == ["y", "x"])
    #expect(document.text == "ab")
    #expect(app.clipboard == "OLD")
}

/// Clicked, there is no insertion point in the text: nothing goes in, the message says so, and the editor is back with
/// the equation. A click in the text and a close put it in.
@MainActor
@Test func aClickedEquationInPagesIsNotReplaced() async throws {
    let app = AppForTest(), document = SlowPages("ab", pasteboard: app.pasteboard)
    document.put("y", try equation("y"), at: 1, zeroWidthSpace: true)
    let editor = try app.newEquation("x")
    document.clickPicture(1)
    await app.commandE()
    try app.connect(document)
    await app.close(editor)
    #expect(document.pictures == ["y"])
    #expect(document.sent.isEmpty)
    #expect(editor.isOpen && editor.text == "x")
    #expect(app.alerts.count == 1)
    let message = app.alerts.first?.informativeText ?? ""
    #expect(message.contains("MTR-206") && message.contains("The equation is still in the editor."))
    document.click(4)
    await app.close(editor)
    #expect(document.pictures == ["y", "x"])
    #expect(app.clipboard == "OLD")
}

/// With nothing in the editor the Cmd+E is like each other one: it opens the selected equation, or a new one.
@MainActor
@Test(arguments: [false, true])
func commandEReplacesAnEmptyEditorOfNewEquation(selected: Bool) async throws {
    let app = AppForTest()
    let empty = try app.newEquation("")
    let found = PagesHost(app: app.pages, editing: Equation(root: Slot(text: "y")))
    if selected { app.selection = found }
    await app.commandE()
    let editor = try #require(app.editor)
    #expect(editor !== empty)
    #expect(!empty.isOpen)
    #expect(editor.isOpen)
    #expect(app.selectionReads == 1)
    #expect(editor.text == (selected ? "y" : ""))
    #expect(selected ? editor.host === found : (editor.host as? PagesHost)?.target == .caret)
    #expect(app.clipboard == "OLD")
    #expect(!app.fronts.contains("Pages"), "Pages has the front all the time")
}

/// With no permission the app cannot put it into Pages: it says so, and the editor stays as it was.
@MainActor
@Test func commandEWithNoPermissionLeavesTheEditorAsItIs() async throws {
    let app = AppForTest()
    app.hasAccessibility = false
    let editor = try app.newEquation("x")
    await app.commandE()
    #expect(app.alerts.map(\.messageText) == [PagesPermission.title(appName: AppInfo.name)])
    #expect(editor.isOpen && editor.host is StandaloneHost && editor.text == "x")
}

/// In another app the editor of New Equation stays what it is: its close puts the equation on the clipboard.
@MainActor
@Test func theCloseOfNewEquationPutsTheEquationOnTheClipboard() async throws {
    let app = AppForTest()
    let editor = try app.newEquation("x")
    await app.close(editor)
    #expect(app.pasteboard.data(forType: .pdf).flatMap { PDFReader.read($0)?.equation.linearText } == "x")
    #expect(await app.quit() == true)
}

}

// MARK: Another app has Cmd+E (#614)

extension AppForTest {
    /// Cmd+E in Pages: the event tap sees it. `comes`: the hot key comes too.
    func pressCommandE(comes: Bool) async throws {
        front = pages
        let hold = delegate.openHold
        hold.unclaimedAfter = 0.05
        hold.frontmost = { getpid() } // the real front app is not asked
        hold.keyboardApp = { getpid() }
        hold.arm()
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 14, keyDown: true))
        e.flags = .maskCommand
        #expect(hold.handle(.keyDown, e) != nil, "it goes on to its hot key")
        #expect(hold.isHolding)
        if comes { delegate.hotKeyPressed() }
        try await turns { !hold.isHolding }
        #expect(!hold.isHolding)
        await delegate.openTask?.value
    }
}

extension AppLifeTests {

@MainActor
@Test func aCommandEThatAnotherAppHasGivesAMessage() async throws {
    let app = AppForTest()
    try await app.pressCommandE(comes: false)
    #expect(app.alerts.isEmpty)
    for _ in 0..<3 { try await app.pressCommandE(comes: false) }
    try await turns { !app.alerts.isEmpty }
    #expect(app.alerts.map(\.messageText) == ["Cmd+E is not available"])
    #expect(app.alerts.first?.informativeText.contains("MTR-102") == true)
    #expect(app.fronts == ["app", "Pages"])
    app.delegate.openHold.disarm()
}

/// The hot key comes: no message, also when one press got lost before and one after it.
@MainActor
@Test func aCommandEThatComesGivesNoMessage() async throws {
    let app = AppForTest()
    app.hasAccessibility = false // the press opens no editor
    try await app.pressCommandE(comes: false)
    try await app.pressCommandE(comes: true)
    try await app.pressCommandE(comes: false)
    try await turns(10) { false }
    #expect(!app.alerts.map(\.messageText).contains("Cmd+E is not available"))
    app.delegate.openHold.disarm()
}

}

// MARK: Alerts, and what comes after them (#619, #620)

extension AppLifeTests {

/// The permission is there, but for another app: Cmd+E says so before the user types an equation (#665).
@MainActor
@Test func thePermissionForAnotherAppOpensTheStepsAndNoEditor() async throws {
    let app = AppForTest()
    app.access = .notForPages
    app.click = PagesPermission.continueTitle
    await app.commandE()
    try await turns { !app.alerts.isEmpty }
    #expect(app.alerts.map(\.messageText) == [PagesPermission.title(appName: AppInfo.name)])
    #expect(app.alerts.first?.informativeText.contains("not with Pages yet") == true)
    #expect(app.askedForPages.count == 1)
    #expect(app.editor == nil)
}

@MainActor
@Test func cancelInTheAccessibilityAlertGoesBackToPages() async throws {
    let app = AppForTest()
    app.hasAccessibility = false
    app.click = PagesPermission.laterTitle
    await app.commandE()
    try await turns { !app.alerts.isEmpty }
    #expect(app.askedForPages.isEmpty)
    #expect(app.alerts.map(\.messageText) == [PagesPermission.title(appName: AppInfo.name)])
    #expect(app.fronts.last == "Pages")
    #expect(app.editor == nil)
}

/// The welcome says "press Cmd+E", and nobody has closed it.
@MainActor
@Test(arguments: ["Cmd+E", "New Equation"])
func theWelcomeClosesForTheEditor(_ way: String) async throws {
    let app = AppForTest()
    app.alertsStayOpen = true
    app.delegate.showFirstRunMessages()
    try await turns { app.otherModal != nil }
    #expect(app.alerts.map(\.messageText) == ["Welcome to \(AppInfo.name)"])
    app.front = app.pages
    if way == "Cmd+E" { app.delegate.hotKeyPressed() } else { app.delegate.openNew(source: .statusMenu) }
    #expect(app.editor == nil, "not before the welcome is closed")
    try await turns { app.editor != nil }
    #expect(app.otherModal == nil, "it takes the keys of the editor")
    #expect(app.editor?.isOpen == true)
    #expect(way == "New Equation" ? app.editor?.host is StandaloneHost : app.editor?.host is PagesHost)
    #expect(app.alerts.count == 1)
    app.otherModal = nil
}

/// Another alert or form can have text of the user, such as a bug report: it stays, and comes to the front.
@MainActor
@Test func anotherFormStaysAndNoEditorOpensBehindIt() async throws {
    let app = AppForTest()
    let form = NSPanel()
    form.isReleasedWhenClosed = false
    app.otherModal = form
    await app.commandE()
    #expect(app.editor == nil && app.selectionReads == 0)
    #expect(app.fronts == ["app"])
    #expect(NoVisibleWindows.presenter.shown.last === form)
    app.otherModal = nil
    await app.commandE()
    #expect(app.editor?.isOpen == true)
}

/// A close that failed for the same reason: its editor is open again, and keeps the front.
@MainActor
@Test func cancelAfterAFailedCloseStaysInTheEditor() async throws {
    let app = AppForTest(), document = SlowPages("ab", pasteboard: app.pasteboard)
    let editor = try app.newEquation("x")
    await app.commandE()
    try app.connect(document)
    (editor.host as? PagesHost)?.isTrusted = { false }
    await app.close(editor)
    #expect(app.alerts.map(\.messageText) == [PagesPermission.title(appName: AppInfo.name)])
    #expect(editor.isOpen)
    #expect(app.fronts.last == "app")
}

}

// MARK: A minimized editor, or a hidden app (#628)

extension EditorWindowController {
    /// As Cmd+M: the window goes into the Dock.
    func minimize() {
        window?.delegate?.windowWillMiniaturize?(Notification(name: NSWindow.willMiniaturizeNotification))
        NoVisibleWindows.presenter.putAway = window
    }
}

extension AppLifeTests {

@MainActor
@Test(arguments: ["Cmd+E", "New Equation"])
func aMinimizedEditorComesBack(_ way: String) async throws {
    let app = AppForTest()
    await app.commandE()
    let editor = try #require(app.editor), host = editor.host
    editor.type("x")
    editor.minimize()
    #expect(!editor.isShown)
    if way == "Cmd+E" { await app.commandE() } else { app.delegate.openNew(source: .statusMenu) }
    #expect(app.editor === editor && editor.host === host)
    #expect(editor.isShown && editor.text == "x")
    #expect(app.selectionReads == 1, "the second one reads nothing in Pages")
}

/// The rules of #613: with an equation it gets its place in Pages, with nothing in it the Cmd+E is like each other one.
@MainActor
@Test(arguments: ["x", ""])
func aMinimizedEditorOfNewEquationGetsItsPlaceInPages(_ text: String) async throws {
    let app = AppForTest(), editor = try app.newEquation(text)
    editor.minimize()
    await app.commandE()
    #expect(app.editor?.host is PagesHost)
    #expect(app.editor?.isShown == true && app.editor?.text == text)
    #expect((app.editor === editor) == !text.isEmpty)
    #expect(editor.isOpen == !text.isEmpty)
}

@MainActor
@Test func quitAsksForAMinimizedEditor() async throws {
    let app = AppForTest(), editor = try app.newEquation("x")
    editor.minimize()
    #expect(await app.quit() == false)
    #expect(app.alerts.count == 1)
    #expect(editor.isShown)
}

/// As for a parked editor (#579): a Define dialog would stay over Pages.
@MainActor
@Test func aDialogClosesWithAMinimizedEditor() throws {
    let app = AppForTest(), editor = try app.newEquation("x")
    editor.defineSizes(nil)
    #expect(editor.openDialog != nil)
    editor.minimize()
    #expect(editor.openDialog == nil)
}

/// The user minimizes the editor while File > Update works. It stays away, also when the host gives the keyboard back.
/// When the Update fails, it comes back with the message.
@MainActor
@Test(arguments: [false, true])
func anUpdateOfAMinimizedEditor(fails: Bool) async throws {
    let app = AppForTest(), document = SlowPages("ab", pasteboard: app.pasteboard)
    await app.commandE()
    let editor = try #require(app.editor)
    try app.connect(document)
    if fails { (editor.host as? PagesHost)?.isTrusted = { false } }
    editor.mayTakeKeyboard = { true }
    editor.type("x")
    editor.updateHost(nil)
    editor.minimize()
    await editor.commitTask?.value
    #expect(document.pictures == (fails ? [] : ["x"]))
    #expect(editor.isOpen && editor.isShown == fails)
    #expect(app.alerts.count == (fails ? 1 : 0))
    NoVisibleWindows.presenter.putAway = nil
}

/// Fast Insert: Cmd+H hides the editor, and the user can click another equation in Pages. The close must look at it
/// before it deletes anything.
@MainActor
@Test(arguments: [false, true])
func aHiddenFastInsertEditorDoesNotTrustTheSelection(hidden: Bool) async throws {
    let app = AppForTest(), document = SlowPages("ab", pasteboard: app.pasteboard)
    app.defaults.set(true, forKey: AppDelegate.fastInsertKey)
    app.selection = PagesHost(app: app.pages, editing: Equation(root: Slot(text: "y")), target: .object)
    await app.commandE()
    let editor = try #require(app.editor), host = try #require(editor.host as? PagesHost)
    #expect(editor.keepsHostInFront)
    try app.connect(document)
    if hidden {
        editor.minimize()
        app.delegate.windowDidResignKey(editor.window)
        await app.commandE()
    }
    #expect(app.editor === editor && editor.isShown)
    app.front = app.pages
    var trusted: Bool?
    let onClose = editor.onClose
    editor.onClose = { onClose?($0); trusted = host.selectionUnchanged }
    await app.close(editor)
    #expect(trusted == !hidden)
}

}

// MARK: The title (#631)

extension AppLifeTests {

/// The title names a document only when the close puts the equation there, also when Pages gives the name late.
@MainActor
@Test func theTitleNamesTheDocumentOnlyWhenTheEquationGoesThere() async throws {
    let app = AppForTest()
    app.front = app.pages
    let editor = try app.newEquation("x")
    app.pagesSaysTheDocumentName()
    #expect(editor.window?.title == "Equation")
    // With no permission the Cmd+E gives it no place in Pages.
    app.hasAccessibility = false
    await app.commandE()
    app.pagesSaysTheDocumentName()
    #expect(editor.window?.title == "Equation")
    app.hasAccessibility = true
    await app.commandE()
    app.pagesSaysTheDocumentName()
    #expect(editor.window?.title == "Equation in Thesis")
}

}
