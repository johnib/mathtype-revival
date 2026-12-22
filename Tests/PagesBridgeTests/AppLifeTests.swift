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
@Suite(.serialized, .noWindowOrdering, .noVisibleWindows, .ownDefaults) struct AppLifeTests {}

/// Pages, as the front app. It does not run: nothing is sent to it.
final class FakePagesApp: NSRunningApplication, @unchecked Sendable {
    override var bundleIdentifier: String? { Pages.bundleID }
    override var processIdentifier: pid_t { 99_999_999 }
    override var bundleURL: URL? { nil }
    override var isTerminated: Bool { false }
}

/// The app delegate of one test, and what it asked macOS for.
@MainActor
final class AppForTest {
    let pages = FakePagesApp()
    let pasteboard = UserClipboard.pasteboard
    var front: NSRunningApplication? = .current
    var hasAccessibility = true
    /// The title of the button that the user clicks in each alert.
    var click = "Cancel"
    private(set) var alerts: [NSAlert] = []
    /// "front: Pages", "front: app", in order.
    private(set) var fronts: [String] = []
    private(set) var quitAnswers: [Bool] = []
    /// The user's clipboard is only in the app.
    var hasTheClipboard = false
    /// What a Cmd+E finds in Pages.
    var selection: PagesHost?
    private(set) var selectionReads = 0
    private(set) var delegate: AppDelegate!

    init() {
        var system = AppSystem()
        system.front = { [weak self] in self?.front }
        system.hasAccessibility = { [weak self] in self?.hasAccessibility == true }
        system.isShown = { $0.isOpen && !$0.isParked }
        system.setPolicy = { _ in }
        system.activate = { [weak self] in self?.comesToFront(.current) }
        system.takeFront = { [weak self] _ in self?.comesToFront(.current) }
        system.giveFront = { [weak self] app, _ in self?.comesToFront(app) }
        system.runModal = { [weak self] in self?.answer($0) ?? .cancel }
        system.showSheet = { [weak self] alert, _, done in done(self?.answer(alert) ?? .cancel) }
        system.readSelection = { [weak self] _ in
            self?.selectionReads += 1
            return self?.selection
        }
        // Not the real ones: they are for all the tests that run now.
        system.hasTheClipboard = { [weak self] in self?.hasTheClipboard == true }
        system.giveClipboardBack = { [weak self] in
            try? await Task.sleep(for: .milliseconds(20))
            self?.hasTheClipboard = false
        }
        system.answerQuit = { [weak self] in self?.quitAnswers.append($0) }
        delegate = AppDelegate(system: system, settings: EditorSettings(defaults: testDefaults("app")))
        pasteboard.clearContents()
        pasteboard.setString("OLD", forType: .string)
    }

    private func comesToFront(_ app: NSRunningApplication) {
        front = app
        fronts.append(app === pages ? "Pages" : "app")
    }

    private func answer(_ alert: NSAlert) -> NSApplication.ModalResponse {
        alerts.append(alert)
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
        case .terminateLater: break
        @unknown default: return nil
        }
        let end = Date(timeIntervalSinceNow: limit)
        while quitAnswers.isEmpty, Date() < end { RunLoop.main.run(mode: .modalPanel, before: Date(timeIntervalSinceNow: 0.01)) }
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
    init(_ equation: Equation? = nil) { self.equation = equation }
    func load() -> Equation? { equation }
    func commit(_ pdf: EquationPDF) async throws {
        try await Task.sleep(for: .milliseconds(100))
        isOver = true
        if fails { throw PagesBridgeError.noTextCaret }
        equation = PDFReader.read(pdf.data)?.equation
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
    let editor = try app.open(document, "x")
    editor.window?.performClose(nil)
    let answer = await withCheckedContinuation { done in
        DispatchQueue.main.async { MainActor.assumeIsolated { done.resume(returning: app.terminate(within: 0.1)) } }
    }
    #expect(answer == nil)
    await editor.commitTask?.value
    for _ in 0..<500 where app.quitAnswers.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(app.quitAnswers == [true])
}

}
