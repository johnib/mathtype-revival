// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import EditorUI
import MathCore
import MathExport
import Diagnostics
import Testing
@testable import PagesBridge

/// File > Update with Fast Insert. The editor panel keeps the keyboard while Pages is the
/// active app, and the commit sends keys only while Pages has the keyboard: with the panel
/// still key, every Update stopped before its first key (MTR-305).
@Suite(.noVisibleWindows) struct FastInsertUpdateTests {}

/// A Fast Insert editor over a fake Pages. Who has the keyboard follows the panel, as on
/// screen: an open panel that can be key has it (a click also gives it back), else the app in
/// front has it. With Fast Insert off, an open editor has it while our app is the active one.
@MainActor
private final class FastInsertFake {
    let host = PagesHost(app: .current)
    let editor: EditorWindowController
    let keys = FakeKeys()
    let selection = FakeSelection()
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    /// The user switched to a third app.
    var thirdAppInFront = false
    var errors: [Error] = []
    var updated = 0
    private var picture: Data?
    /// Fast Insert off: the commit makes Pages the active app.
    private var ourAppIsActive = true
    /// Text the user typed went into Pages, after the picture.
    var typedIntoPages = ""

    var panelHasKeyboard: Bool {
        editor.isOpen && editor.window?.canBecomeKey == true && !thirdAppInFront && ourAppIsActive
    }
    var pastes: Int { keys.sent.filter { $0 == .paste }.count }
    var backspaces: Int { keys.sent.filter { $0 == .backspace }.count }

    init(fastInsert: Bool = true) {
        host.keys = keys
        ClipboardLoan.on(pasteboard).quiet = .zero
        host.shifter = RecordingShifter(selection)
        host.selection = selection
        host.keyboardHold = FakeHold()
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesAnswers = { _ in true }
        host.activator = {}
        host.keysTimeout = 0.2
        host.copyTimeout = 0.2
        host.objectCopyTimeout = 0.3
        editor = EditorWindowController(host: host, keepsHostInFront: fastInsert)
        if !fastInsert { host.activator = { [unowned self] in ourAppIsActive = false } }
        editor.willTakeKeyboardBack = { [unowned self] in ourAppIsActive = true }
        editor.mayTakeKeyboard = { [unowned self] in !thirdAppInFront }
        editor.onUpdated = { [unowned self] _ in updated += 1 }
        editor.onCommitError = { [unowned self] _, e in errors.append(e) }
        host.pagesIsFront = { [unowned self] in !panelHasKeyboard && !thirdAppInFront }
        host.ourAppHasKeyboard = { [unowned self] in panelHasKeyboard }
        keys.observer = { [selection] in selection.keySent($0) }
        keys.onSend = { [unowned self] key in
            if key == .paste { picture = pasteboard.data(forType: .pdf) }
            if key == .copy {
                // Shift+Left selects what is before the caret: the typed text, if any.
                guard typedIntoPages.isEmpty else {
                    return pagesCopy(rich: typedIntoPages, plain: typedIntoPages, pdf: nil, to: pasteboard)
                }
                pagesCopy(rich: "\u{FFFC}\u{200B}", plain: "", pdf: picture, to: pasteboard)
            }
        }
        editor.showWindow(nil)
    }

    func type(_ s: String) {
        editor.equationView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func update() async {
        editor.updateHost(nil)
        await editor.commitTask?.value
    }

    func end() {
        if editor.isOpen { editor.closeWithoutCommit() }
        pasteboard.releaseGlobally()
    }
}

extension FastInsertUpdateTests {

@MainActor
@Test func updateWithFastInsertPutsTheEquationIn() async {
    let f = FastInsertFake()
    defer { f.end() }
    f.type("x")
    await f.update()
    #expect(f.errors.isEmpty, "\(f.errors)")
    #expect(f.pastes == 1)
    #expect(f.updated == 1)
    // Open, and it can be typed in again.
    #expect(f.editor.isOpen)
    #expect(f.panelHasKeyboard)
}

@MainActor
@Test func aSecondFastInsertUpdateReplacesTheFirst() async {
    let f = FastInsertFake()
    defer { f.end() }
    f.type("x")
    await f.update()
    #expect(f.backspaces == 0)
    f.type("y")
    await f.update()
    #expect(f.errors.isEmpty, "\(f.errors)")
    #expect(f.pastes == 2)
    #expect(f.backspaces == 2) // the first picture and its U+200B
    #expect(f.panelHasKeyboard)
}

@MainActor
@Test func closeAfterAFastInsertUpdateReplacesItOnce() async {
    let f = FastInsertFake()
    defer { f.end() }
    f.type("x")
    await f.update()
    f.type("y")
    f.editor.window?.performClose(nil)
    await f.editor.commitTask?.value
    #expect(f.errors.isEmpty, "\(f.errors)")
    #expect(f.pastes == 2)
    #expect(f.backspaces == 2)
    #expect(!f.editor.isOpen)
}

/// #191 stays: a third app in front stops the Update; its keyboard is not taken.
@MainActor
@Test func aThirdAppInFrontStopsAFastInsertUpdate() async {
    let f = FastInsertFake()
    defer { f.end() }
    f.type("x")
    f.thirdAppInFront = true
    await f.update()
    #expect(f.keys.sent.isEmpty)
    #expect(f.errors.map { $0 as? PagesBridgeError } == [.pagesLostFront(pasted: false)])
    // The next Update, back in Pages, works.
    f.thirdAppInFront = false
    f.errors = []
    await f.update()
    #expect(f.errors.isEmpty, "\(f.errors)")
    #expect(f.pastes == 1)
}

/// The window server moves the keyboard a moment after the panel gives it away: the commit
/// waits for Pages to have it, and does not stop.
@MainActor
@Test func theUpdateWaitsUntilPagesHasTheKeyboard() async {
    let f = FastInsertFake()
    defer { f.end() }
    var reads = 0
    f.host.pagesIsFront = { [unowned f] in
        if !f.panelHasKeyboard { reads += 1 }
        return !f.panelHasKeyboard && reads > 3
    }
    f.host.ourAppHasKeyboard = { [unowned f] in f.panelHasKeyboard || reads <= 3 }
    f.type("x")
    await f.update()
    #expect(f.errors.isEmpty, "\(f.errors)")
    #expect(f.pastes == 1)
}

/// The same on a busy Mac: each look comes 0.9 s late. Two looks took the second of this wait, and the
/// Update stopped with "another app came to the front".
@MainActor
@Test func theUpdateWaitsForTheKeyboardOnABusyMac() async {
    await FreeTime.$clock.withValue(LateClock()) {
        let f = FastInsertFake()
        defer { f.end() }
        var looks = 0
        f.host.pagesIsFront = { [unowned f] in
            if !f.panelHasKeyboard { looks += 1 }
            return !f.panelHasKeyboard && looks > 9
        }
        f.host.ourAppHasKeyboard = { [unowned f] in f.panelHasKeyboard || looks <= 9 }
        f.type("x")
        await f.update()
        #expect(f.errors.isEmpty, "\(f.errors)")
        #expect(f.pastes == 1)
    }
}

/// Keys typed during the Update are for the editor, which stays open: they go out once, after
/// the commit, when the panel has the keyboard again, and shortcuts are not dropped.
@MainActor
@Test func keysTypedDuringAFastInsertUpdateGoToTheEditor() async throws {
    let f = FastInsertFake()
    defer { f.end() }
    let hold = holdForThisProcess()
    var typed: [(key: HeldKey, toPanel: Bool, sent: Int)] = []
    var beeps = 0
    hold.beep = { beeps += 1 }
    hold.editorHasKeyboard = { [unowned f] in f.panelHasKeyboard }
    hold.replay = { [unowned f] in typed += $0.map { ($0, f.panelHasKeyboard, f.keys.sent.count) } }
    f.host.keyboardHold = hold
    f.type("x")
    f.editor.updateHost(nil)
    hold.take(try keyPress(kVK_ANSI_A, "a"))
    hold.take(try keyPress(kVK_ANSI_F, "f", .maskCommand))
    hold.take(try keyPress(kVK_ANSI_B, "b"))
    await f.editor.commitTask?.value
    #expect(f.pastes == 1)
    #expect(typed.map(\.key.text) == ["a", nil, "b"])
    #expect(typed.allSatisfy { $0.toPanel && $0.sent == f.keys.sent.count })
    #expect(beeps == 0)
}

/// Fast Insert off: Pages is the active app during the Update, and the keys typed then went into
/// Pages after it. The editor stays open, so they are for it. In Pages they also moved the caret
/// away from the picture, and the close added a second equation.
@MainActor
@Test(arguments: [true, false])
func keysTypedDuringAnUpdateDoNotMakeASecondEquation(fastInsert: Bool) async throws {
    let f = FastInsertFake(fastInsert: fastInsert)
    defer { f.end() }
    let hold = holdForThisProcess()
    hold.editorHasKeyboard = { [unowned f] in f.panelHasKeyboard }
    hold.replay = { [unowned f] in
        let text = $0.compactMap(\.text).joined()
        if f.panelHasKeyboard { f.type(text) } else { f.typedIntoPages += text }
    }
    f.host.keyboardHold = hold
    f.type("x")
    f.editor.updateHost(nil)
    hold.take(try keyPress(kVK_ANSI_A, "a"))
    hold.take(try keyPress(kVK_ANSI_B, "b"))
    await f.editor.commitTask?.value
    #expect(f.typedIntoPages == "")
    #expect(f.editor.equationView.state.equation == Equation(root: Slot(text: "xab")))
    #expect(f.panelHasKeyboard)
    f.editor.window?.performClose(nil)
    await f.editor.commitTask?.value
    #expect(f.errors.isEmpty, "\(f.errors)")
    #expect(f.pastes == 2)
    #expect(f.backspaces == 2) // the close replaces the Update's picture and its U+200B
}

/// Fast Insert off: Cmd+W during the Update. The keys typed after it are for Pages, and our app
/// does not come back to the front.
@MainActor
@Test func keysTypedAfterACloseDuringAnUpdateGoIntoPages() async throws {
    let f = FastInsertFake(fastInsert: false)
    defer { f.end() }
    let hold = holdForThisProcess()
    var typed: [(text: String?, sent: Int)] = []
    hold.editorHasKeyboard = { [unowned f] in f.panelHasKeyboard }
    hold.replay = { [unowned f] in typed += $0.map { ($0.text, f.keys.sent.count) } }
    f.host.keyboardHold = hold
    var activated = 0
    f.editor.willTakeKeyboardBack = { activated += 1 }
    f.type("x")
    f.editor.updateHost(nil)
    await Task.yield()
    f.editor.window?.performClose(nil)
    hold.take(try keyPress(kVK_ANSI_A, "a"))
    await f.editor.commitTask?.value
    #expect(f.pastes == 2)
    #expect(typed.map(\.text) == ["a"])
    #expect(typed.first?.sent == f.keys.sent.count)
    #expect(activated == 0)
}

/// The user switched to a third app during the Update: the panel does not take the keyboard
/// from it, and the held keys go nowhere (a beep).
@MainActor
@Test func aSwitchDuringAFastInsertUpdateKeepsTheThirdAppsKeyboard() async throws {
    let f = FastInsertFake()
    defer { f.end() }
    let hold = KeyboardHold()
    var typed = 0
    var beeps = 0
    hold.beep = { beeps += 1 }
    hold.keyboardApp = { 999 }
    hold.allowedFront = { $0 != 999 }
    hold.editorHasKeyboard = { [unowned f] in f.panelHasKeyboard }
    hold.replay = { typed += $0.count }
    f.host.keyboardHold = hold
    f.type("x")
    let shown = NoVisibleWindows.presenter.shown.filter { $0 === f.editor.window }.count
    let selection = f.selection
    f.keys.observer = { [unowned f] key in
        selection.keySent(key)
        if key == .paste { f.thirdAppInFront = true }
    }
    f.editor.updateHost(nil)
    hold.take(try keyPress(kVK_ANSI_A, "a"))
    await f.editor.commitTask?.value
    #expect(f.errors.map { $0 as? PagesBridgeError } == [.pagesLostFront(pasted: true)])
    #expect(NoVisibleWindows.presenter.shown.filter { $0 === f.editor.window }.count == shown)
    #expect(typed == 0)
    #expect(beeps == 1)
    // The user comes back with a click: the panel can be key.
    f.thirdAppInFront = false
    #expect(f.panelHasKeyboard)
}

/// Keys for the editor go only to it: when the panel does not get the keyboard back, they do
/// not go into Pages.
@MainActor
@Test func heldKeysForTheEditorNeverGoIntoPages() throws {
    let hold = KeyboardHold()
    var typed = 0
    var beeps = 0
    hold.beep = { beeps += 1 }
    hold.replay = { typed += $0.count }
    hold.editorHasKeyboard = { false }
    hold.take(try keyPress(kVK_ANSI_A, "a"))
    hold.release(toEditor: true)
    #expect(typed == 0)
    #expect(beeps == 1)
}

/// A hold for the keys of this process, whatever app is in front on the test machine.
@MainActor
private func holdForThisProcess() -> KeyboardHold {
    let hold = KeyboardHold()
    hold.frontmost = { getpid() }
    hold.keyboardApp = { getpid() }
    hold.allowedFront = { $0 == getpid() }
    return hold
}

@MainActor
private func keyPress(_ code: Int, _ text: String, _ flags: CGEventFlags = []) throws -> CGEvent {
    let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                 virtualKey: CGKeyCode(code), keyDown: true))
    e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
    e.flags = flags
    return e
}
}
