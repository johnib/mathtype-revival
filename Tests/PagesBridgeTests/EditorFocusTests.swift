// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import EditorUI
import MathCore
import Testing
@testable import PagesBridge

/// The user switches to another app near the end of a File > Update: that app keeps the front and
/// the keyboard, whatever the order of the two.
@Suite(.noVisibleWindows) struct EditorFocusTests {}

/// The window server, Pages and a third app, faked, with the real editor, host and `EditorFocus`.
///
/// As on the real system:
/// - The Fast Insert panel takes the keyboard from the front app and keeps it, also when that is
///   not Pages, until another app comes to the front or the panel gives it away.
/// - The app hears of an app switch later, on its main run loop (`deliverSwitches`).
@MainActor
private final class FakeScreen {
    static let pages = NSRunningApplication.current.processIdentifier
    static let ourApp: pid_t = 90_001
    static let thirdApp: pid_t = 90_002

    let host = PagesHost(app: .current)
    let editor: EditorWindowController
    let keys = FakeKeys()
    let selection = FakeSelection()
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    var errors: [Error] = []
    /// Where the user was at each error: the app shows its alert at once only if true.
    var userWasHere: [Bool] = []
    private var system: EditorFocus.System!

    /// The window server's front app.
    private(set) var front = FakeScreen.pages
    /// The front app of the last switch that the app heard of.
    private var knownFront = FakeScreen.pages
    private var switches: [pid_t] = []
    private var onSwitch: (@MainActor (pid_t) -> Void)?
    /// The panel's changes of the keyboard from before the last switch: over.
    private var overChanges = 0
    /// Runs one time, in the moment between the last live check and the take.
    var betweenTheCheckAndTheTake: (() -> Void)?
    /// The app's own request for the front is on its way.
    var takesFrontLate = false
    private var frontOnItsWay = false

    init(fastInsert: Bool) {
        editor = EditorWindowController(host: host, keepsHostInFront: fastInsert)
        var pasted: Data?
        ClipboardLoan.on(pasteboard).quiet = .zero
        host.keys = keys
        host.shifter = RecordingShifter(selection)
        host.selection = selection
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesAnswers = { _ in true }
        host.activator = { [unowned self] in if front == Self.ourApp { bringToFront(Self.pages); deliverSwitches() } }
        host.keysTimeout = 0.2
        host.activationTimeout = 0.2
        host.pagesIsFront = { [unowned self] in keyboard == Self.pages }
        host.ourAppHasKeyboard = { [unowned self] in keyboard == Self.ourApp }
        keys.observer = { [selection] in selection.keySent($0) }
        keys.onSend = { [pasteboard] key in
            if key == .paste { pasted = pasteboard.data(forType: .pdf) }
            if key == .copy { pagesCopy(rich: "\u{FFFC}\u{200B}", plain: "", pdf: pasted, to: pasteboard) }
        }
        editor.onCommitError = { [unowned self] _, e in
            errors.append(e)
            userWasHere.append(EditorFocus.userIsHere(pages: Self.pages, system: system))
        }
        system = .init(
            front: { [unowned self] in knownFront },
            keyboard: { [unowned self] in keyboard },
            takeFront: { [unowned self] in
                runTheMomentBeforeTheTake()
                if takesFrontLate { frontOnItsWay = true } else { bringToFront(Self.ourApp) }
            },
            giveFront: { [unowned self] in bringToFront($0) },
            watchSwitches: { [unowned self] in onSwitch = $0; return {} },
            me: Self.ourApp)
        EditorFocus.connect(editor, pages: { Self.pages }, system: system)
        // The host's check is the last one before the take.
        let take = host.editorTakesKeyboardBack
        host.editorTakesKeyboardBack = { [unowned self] check in
            take?({
                let answer = check()
                if answer, editor.keepsHostInFront { runTheMomentBeforeTheTake() }
                return answer
            }) ?? false
        }
        if !fastInsert { bringToFront(Self.ourApp); deliverSwitches() }
        editor.showWindow(nil)
        editor.equationView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func runTheMomentBeforeTheTake() {
        let f = betweenTheCheckAndTheTake
        betweenTheCheckAndTheTake = nil
        f?()
    }

    /// Where the user's keys go now.
    var keyboard: pid_t {
        let changes = NoVisibleWindows.presenter.keyChanges
        let last = changes.indices.last { changes[$0].window === editor.window }
        let stolen = editor.keepsHostInFront && last.map { $0 >= overChanges && changes[$0].takesKeyboard } == true
        return stolen ? Self.ourApp : front
    }

    func bringToFront(_ pid: pid_t) {
        front = pid
        switches.append(pid)
        overChanges = NoVisibleWindows.presenter.keyChanges.count
    }

    /// The app's request comes through.
    func frontArrives() {
        if frontOnItsWay { bringToFront(Self.ourApp) }
        frontOnItsWay = false
    }

    /// The main run loop gets the switches, in order.
    func deliverSwitches() {
        while !switches.isEmpty {
            knownFront = switches.removeFirst()
            onSwitch?(knownFront)
        }
    }

    func update(switchAfter key: Int? = nil) async {
        if let key {
            let count = keys.sent.count + key
            let pages = keys.onSend
            keys.onSend = { [unowned self] in pages?($0); if keys.sent.count == count { bringToFront(Self.thirdApp) } }
        }
        editor.updateHost(nil)
        await editor.commitTask?.value
    }

    func end() {
        if editor.isOpen { editor.closeWithoutCommit() }
        pasteboard.releaseGlobally()
    }
}

/// Pages' Insert > Line Break with a caret in the text: off while Pages is not the active app.
/// `onRead` runs before each read.
@MainActor
private final class MenuOfPages: TextCaretReading {
    let screen: FakeScreen
    /// Pages has the front, and has not turned its menu on again yet: this many reads.
    var readsBehind = 0
    var onRead: ((Int) -> Void)?
    private var reads = 0
    init(_ screen: FakeScreen) { self.screen = screen }
    func hasTextFocus(pid: pid_t) -> Bool? {
        reads += 1
        onRead?(reads)
        guard screen.front == FakeScreen.pages else { return false }
        readsBehind -= 1
        return readsBehind < 0
    }
}

/// The keys of an Update that puts the first equation in.
private let updateKeys = 9

extension EditorFocusTests {

@MainActor
@Test(arguments: [true, false])
func theEditorHasTheKeyboardAgainAfterAnUpdate(fastInsert: Bool) async {
    let s = FakeScreen(fastInsert: fastInsert)
    defer { s.end() }
    await s.update()
    s.deliverSwitches()
    #expect(s.errors.isEmpty, "\(s.errors)")
    #expect(s.keys.sent.count == updateKeys)
    #expect(s.keyboard == FakeScreen.ourApp)
    #expect(s.front == (fastInsert ? FakeScreen.pages : FakeScreen.ourApp))
}

/// The switch comes after the Update's last key, before the editor asks for the keyboard. The app
/// has not heard of it: only a live check sees it.
@MainActor
@Test(arguments: [true, false])
func anAppThatCameToTheFrontAtTheEndOfAnUpdateKeepsTheKeyboard(fastInsert: Bool) async {
    let s = FakeScreen(fastInsert: fastInsert)
    defer { s.end() }
    await s.update(switchAfter: updateKeys)
    #expect(s.errors.isEmpty, "\(s.errors)") // the equation is in: no key was left to send
    #expect(s.keyboard == FakeScreen.thirdApp)
    s.deliverSwitches()
    #expect(s.keyboard == FakeScreen.thirdApp)
    #expect(s.front == FakeScreen.thirdApp)
    // The user comes back: the panel can be key.
    #expect(s.editor.window?.canBecomeKey == true)
}

/// The switch comes after the last live check, before the take. No check can see it: the app
/// hears of it later and gives the keyboard to that app.
@MainActor
@Test(arguments: [true, false])
func anAppThatCameToTheFrontAsTheEditorTookTheKeyboardGetsIt(fastInsert: Bool) async {
    let s = FakeScreen(fastInsert: fastInsert)
    defer { s.end() }
    s.betweenTheCheckAndTheTake = { [unowned s] in s.bringToFront(FakeScreen.thirdApp) }
    await s.update()
    #expect(s.keyboard == FakeScreen.ourApp) // the fault that macOS leaves to us
    s.deliverSwitches()
    #expect(s.keyboard == FakeScreen.thirdApp)
    #expect(s.front == FakeScreen.thirdApp)
    #expect(s.editor.window?.canBecomeKey == true)
}

/// Fast Insert off: the app hears of the switch while its own request for the front is on its way.
@MainActor
@Test func anAppThatCameToTheFrontBeforeOurRequestCameThroughGetsItBack() async {
    let s = FakeScreen(fastInsert: false)
    defer { s.end() }
    s.takesFrontLate = true
    s.betweenTheCheckAndTheTake = { [unowned s] in s.bringToFront(FakeScreen.thirdApp) }
    await s.update()
    s.deliverSwitches()
    s.frontArrives()
    s.deliverSwitches()
    #expect(s.front == FakeScreen.thirdApp)
}

/// The same on a busy Mac. The commit waits for our app to come to the front, and gives up late. The time
/// of the watch for the app that the user chose begins only after that.
@MainActor
@Test func theAppGetsItBackAlsoOnABusyMac() async {
    await FreeTime.$clock.withValue(LateClock()) {
        let s = FakeScreen(fastInsert: false)
        defer { s.end() }
        s.takesFrontLate = true
        s.betweenTheCheckAndTheTake = { [unowned s] in s.bringToFront(FakeScreen.thirdApp) }
        await s.update()
        s.deliverSwitches()
        s.frontArrives()
        s.deliverSwitches()
        #expect(s.front == FakeScreen.thirdApp)
    }
}

/// The usual switch, after the take: the editor does nothing. A later click in the editor gives it
/// the keyboard, and it keeps it.
@MainActor
@Test(arguments: [true, false])
func aLaterSwitchAndAClickInTheEditorAreLeftAlone(fastInsert: Bool) async {
    let s = FakeScreen(fastInsert: fastInsert)
    defer { s.end() }
    await s.update()
    s.bringToFront(FakeScreen.thirdApp)
    s.deliverSwitches()
    #expect(s.keyboard == FakeScreen.thirdApp)
    if fastInsert {
        NoVisibleWindows.presenter.show(s.editor.window!)
    } else {
        s.bringToFront(FakeScreen.ourApp)
    }
    s.deliverSwitches()
    #expect(s.keyboard == FakeScreen.ourApp)
}

/// Keys typed during the Update are for the editor. With another app in front by then they go to
/// no app: that app gets only what the user types there.
@MainActor
@Test(arguments: [true, false])
func keysHeldInAnUpdateNeverGoToTheAppThatCameToTheFront(fastInsert: Bool) async throws {
    let s = FakeScreen(fastInsert: fastInsert)
    defer { s.end() }
    let hold = KeyboardHold()
    var typed = 0
    var beeps = 0
    hold.beep = { beeps += 1 }
    // As the app knows it: it has not heard of the switch.
    hold.frontmost = { FakeScreen.pages }
    hold.allowedFront = { $0 == FakeScreen.pages }
    hold.editorHasKeyboard = { [unowned s] in s.keyboard == FakeScreen.ourApp }
    hold.replay = { typed += $0.count }
    s.host.keyboardHold = hold
    let pages = s.keys.onSend
    s.keys.onSend = { [unowned s] in
        pages?($0)
        if s.keys.sent.count == updateKeys { s.bringToFront(FakeScreen.thirdApp) }
    }
    s.editor.updateHost(nil)
    let a = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                 virtualKey: CGKeyCode(kVK_ANSI_A), keyDown: true))
    hold.take(a)
    await s.editor.commitTask?.value
    #expect(typed == 0)
    #expect(beeps == 1)
}

/// An alert or a window of ours comes to the front only when both answers agree: the live one, and
/// the last switch the app heard of.
@MainActor
@Test func ourAppStaysBehindWhenTheUserIsInAnotherApp() {
    func here(front: pid_t, keyboard: pid_t) -> Bool {
        EditorFocus.userIsHere(pages: 1, system: .init(front: { front }, keyboard: { keyboard }, takeFront: {},
                                                       giveFront: { _ in }, watchSwitches: { _ in {} }, me: 2))
    }
    #expect(here(front: 1, keyboard: 1))
    #expect(here(front: 1, keyboard: 2)) // Fast Insert
    #expect(here(front: 2, keyboard: 2))
    #expect(!here(front: 1, keyboard: 3)) // the app has not heard of the switch
    #expect(!here(front: 3, keyboard: 2))
}

/// The user leaves Pages as the commit reads its menu. The item is off then, although Pages has a
/// caret in the text: not "no insertion point" (MTR-206), and the alert waits for the user.
@MainActor
@Test(arguments: [true, false], [1, 2, 3])
func aSwitchAsTheCommitLooksForTheCaretIsALostFront(fastInsert: Bool, atRead: Int) async {
    let s = FakeScreen(fastInsert: fastInsert)
    defer { s.end() }
    let menu = MenuOfPages(s)
    menu.readsBehind = atRead - 1
    menu.onRead = { [unowned s] in if $0 == atRead { s.bringToFront(FakeScreen.thirdApp) } }
    s.host.textCaret = menu
    await s.update()
    #expect(s.errors.map { $0 as? PagesBridgeError } == [.pagesLostFront(pasted: false)])
    #expect(s.userWasHere == [false])
    #expect(s.keys.sent.isEmpty)
    #expect(s.front == FakeScreen.thirdApp)
}

/// Pages came to the front again a moment ago, and its menu does not say it yet.
@MainActor
@Test(arguments: [1, 2, 3])
func aMenuThatIsBehindIsReadAgain(readsBehind: Int) async {
    let s = FakeScreen(fastInsert: true)
    defer { s.end() }
    let menu = MenuOfPages(s)
    menu.readsBehind = readsBehind
    s.host.textCaret = menu
    await s.update()
    #expect(s.errors.isEmpty, "\(s.errors)")
    #expect(s.keys.sent.count == updateKeys)
}

/// Pages in front with nothing selected: still MTR-206, and the alert comes at once.
@MainActor
@Test func pagesInFrontWithNoCaretIsStillRefused() async {
    let s = FakeScreen(fastInsert: true)
    defer { s.end() }
    s.host.textCaret = FakeCaret(false)
    await s.update()
    #expect(s.errors.map { $0 as? PagesBridgeError } == [.noTextCaret])
    #expect(s.userWasHere == [true])
    #expect(s.keys.sent.isEmpty)
}
}
