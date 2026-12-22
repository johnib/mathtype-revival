import AppKit
import Carbon.HIToolbox
import EditorUI
import MathCore
import MathExport
import Testing
@testable import PagesBridge

/// Letters typed directly after Cmd+S or Cmd+W, with no gap. macOS sends a key to an app some
/// time before the app's main thread handles it, so the letters are under way when the commit
/// starts. Each letter must come out once, in the typed order.
@Suite(.noVisibleWindows) struct KeyOrderTests {}

/// A keyboard with the two stages of macOS: a pressed key goes through the event taps at once, and
/// what they let through waits in our app's queue until the main thread handles it.
@MainActor
private final class FakeKeyboard {
    let input: FakeInput
    let host = PagesHost(app: .current)
    var hold: KeyboardHold { host.keyboardHold as! KeyboardHold } // swiftlint:disable:this force_cast
    let pages = FakeKeys()
    let selection = FakeSelection()
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    private(set) var editor: EditorWindowController!
    private var queue: [CGEvent] = []
    var queued: Int { queue.count }
    /// The key is down already: also the first press of `press` is a repeat.
    var isRepeating = false
    private var picture: Data?
    /// The text typed into Pages, after the equation.
    var typedIntoPages = ""
    var errors: [Error] = []
    /// Letters on their way to our app when a commit started. The keyboard goes from the editor to
    /// Pages then, and on screen some of these letters were lost.
    var underWay: [String] = []

    var beeps = 0
    /// How many equations went into Pages.
    var pastes: Int { pages.sent.filter { $0 == .paste }.count }

    /// `becomesKey` false: the editor is shown, but another app keeps the keyboard.
    init(_ input: FakeInput, fastInsert: Bool, becomesKey: Bool = true) {
        self.input = input
        hold.frontmost = { getpid() }
        hold.keyboardApp = { getpid() }
        hold.allowedFront = nil // any: a real app switch on this Mac must not change the test
        hold.beep = { [weak self] in self?.beeps += 1 }
        host.keys = pages
        ClipboardLoan.on(pasteboard).quiet = .zero
        host.shifter = RecordingShifter(selection)
        host.selection = selection
        host.dialogs = FakeDialogs()
        host.textCaret = FakeCaret()
        host.pasteboard = pasteboard
        host.isTrusted = { true }
        host.isRunning = { _ in true }
        host.pagesAnswers = { _ in true }
        host.activator = {}
        host.pagesIsFront = { true }
        host.ourAppHasKeyboard = { true }
        editor = EditorWindowController(host: host, keepsHostInFront: fastInsert)
        editor.mayTakeKeyboard = { true }
        editor.onCommitError = { [unowned self] _, e in errors.append(e) }
        hold.editorHasKeyboard = { [unowned self] in editor.isOpen }
        pages.observer = { [selection] in selection.keySent($0) }
        pages.onSend = { [unowned self] key in
            if key == .paste { picture = pasteboard.data(forType: .pdf) }
            if key == .copy {
                pagesCopy(rich: "\u{FFFC}\u{200B}", plain: "", pdf: picture, to: pasteboard)
            }
        }
        input.onPost = { [unowned self] in press($0) } // the held keys, typed again
        editor.showWindow(nil)
        if becomesKey { editor.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification)) }
    }

    var equation: Equation { editor.equationView.state.equation }

    func press(_ event: CGEvent) {
        for tap in input.taps.reversed() where tap.isUp {
            if !tap.passes(event.type, event) { return }
        }
        if event.type == .keyDown { queue.append(event) }
    }

    /// `repeats`: the key stays down, and macOS repeats the press so many times. `target`: the app that
    /// macOS sends the key to (0: not set). `letsGo` false: the key stays down.
    func press(_ code: Int, _ text: String, _ flags: CGEventFlags = [], repeats: Int = 0, target: pid_t = 0,
               letsGo: Bool = true) throws {
        for n in 0...(letsGo ? repeats + 1 : repeats) {
            let down = n <= repeats
            let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                         virtualKey: CGKeyCode(code), keyDown: down))
            e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
            e.flags = flags
            e.setIntegerValueField(.keyboardEventAutorepeat, value: down && (n > 0 || isRepeating) ? 1 : 0)
            e.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(target))
            press(e)
        }
    }

    /// The main thread handles the keys our app got, and the commits they start.
    func handleKeys() async {
        while !queue.isEmpty || editor.commitTask != nil {
            while !queue.isEmpty {
                let e = queue.removeFirst()
                let shortcut = e.flags.contains(.maskCommand)
                if shortcut { underWay += queue.compactMap { HeldKey($0).text } }
                switch Int(e.getIntegerValueField(.keyboardEventKeycode)) {
                case kVK_ANSI_S where shortcut: editor.updateHost(nil)
                case kVK_ANSI_W where shortcut: editor.window?.performClose(nil)
                default: type(HeldKey(e).text ?? "")
                }
                if shortcut { hold.startKeyWasHandled() }
            }
            await editor.commitTask?.value
        }
    }

    /// What was put on the main queue up to now has run.
    func mainQueue() async { await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } } }

    func forgetQueue() { queue = [] }

    private func type(_ s: String) {
        if editor.isOpen {
            editor.equationView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
        } else {
            typedIntoPages += s
        }
    }

    func end() {
        if hold.isHolding { hold.releaseWithoutTyping() } // no late timer for a keyboard that is gone
        if editor.isOpen { editor.closeWithoutCommit() }
        pasteboard.releaseGlobally()
    }
}

/// Runs `body` with a new `FakeKeyboard`.
@MainActor
private func withKeyboard(fastInsert: Bool, becomesKey: Bool = true,
                          _ body: @MainActor (FakeKeyboard) async throws -> Void) async throws {
    let input = FakeInput()
    try await LiveSystem.$testInput.withValue(input) {
        let k = FakeKeyboard(input, fastInsert: fastInsert, becomesKey: becomesKey)
        defer { k.end() }
        try k.press(kVK_ANSI_X, "x")
        await k.handleKeys()
        try await body(k)
    }
}

private let cmdS = (kVK_ANSI_S, "s", CGEventFlags.maskCommand)
private let cmdW = (kVK_ANSI_W, "w", CGEventFlags.maskCommand)
private let abc = [(kVK_ANSI_A, "a", CGEventFlags()), (kVK_ANSI_B, "b", CGEventFlags()), (kVK_ANSI_C, "c", CGEventFlags())]

extension KeyOrderTests {

/// Seen on screen: `x`, Cmd+S, `abc` gave "xcab", "xab" or "xac". The hold started when the main
/// thread handled the Cmd+S; the letters typed before that were on their way to our app.
@MainActor
@Test(arguments: [true, false])
func lettersRightAfterCmdSGoIntoTheEditorInOrder(fastInsert: Bool) async throws {
    try await withKeyboard(fastInsert: fastInsert) { k in
        for (code, text, flags) in [cmdS] + abc { try k.press(code, text, flags) }
        await k.handleKeys()
        #expect(k.underWay == [])
        #expect(k.equation == Equation(root: Slot(text: "xabc")))
        #expect(k.typedIntoPages == "")
        #expect(k.errors.isEmpty, "\(k.errors)")
        // Again: the hold is ready for the next Cmd+S.
        for (code, text, flags) in [cmdS] + abc { try k.press(code, text, flags) }
        await k.handleKeys()
        #expect(k.underWay == [])
        #expect(k.equation == Equation(root: Slot(text: "xabcabc")))
    }
}

/// The letters after Cmd+W are for Pages; also with a Cmd+S directly before it ("bca" on screen).
@MainActor
@Test(arguments: [true, false], [true, false])
func lettersRightAfterCmdWGoIntoPagesInOrder(fastInsert: Bool, afterCmdS: Bool) async throws {
    try await withKeyboard(fastInsert: fastInsert) { k in
        for (code, text, flags) in (afterCmdS ? [cmdS] : []) + [cmdW] + abc { try k.press(code, text, flags) }
        await k.handleKeys()
        #expect(k.underWay == [])
        #expect(k.typedIntoPages == "abc")
        #expect(k.equation == Equation(root: Slot(text: "x")))
        #expect(!k.editor.isOpen)
        #expect(k.errors.isEmpty, "\(k.errors)")
        #expect(k.input.taps.allSatisfy { !$0.isUp }) // no tap stays after the editor
    }
}

/// A Cmd+S that starts no commit (an empty equation: a beep): the letters go on to the editor.
@MainActor
@Test func aCmdSThatStartsNoCommitLetsTheLettersGo() async throws {
    try await withKeyboard(fastInsert: true) { k in
        k.editor.equationView.load(Equation())
        for (code, text, flags) in [cmdS] + abc { try k.press(code, text, flags) }
        await k.handleKeys()
        #expect(k.pages.sent.isEmpty)
        #expect(k.equation == Equation(root: Slot(text: "abc")))
    }
}

/// Cmd+S held a little too long: macOS repeats the press. Each repeat started one more Update, also
/// after the first one was over.
@MainActor
@Test(arguments: [true, false])
func aHeldCmdSIsOneUpdate(fastInsert: Bool) async throws {
    try await withKeyboard(fastInsert: fastInsert) { k in
        try k.press(kVK_ANSI_S, "s", .maskCommand, repeats: 7)
        try k.press(kVK_ANSI_A, "a")
        await k.handleKeys()
        #expect(k.pastes == 1)
        #expect(k.equation == Equation(root: Slot(text: "xa")))
        // The repeats that come when the Update is over.
        k.isRepeating = true
        try k.press(kVK_ANSI_S, "s", .maskCommand, repeats: 7)
        k.isRepeating = false
        await k.handleKeys()
        #expect(k.pastes == 1)
        #expect(k.beeps == 0)
        // The next real press works.
        try k.press(kVK_ANSI_S, "s", .maskCommand)
        await k.handleKeys()
        #expect(k.pastes == 2)
    }
}

/// Cmd+S pressed again and again during an Update: one more Update after it, not one for each.
@MainActor
@Test(arguments: [true, false])
func manyCmdSDuringAnUpdateAreOneMore(fastInsert: Bool) async throws {
    try await withKeyboard(fastInsert: fastInsert) { k in
        for _ in 0..<8 { try k.press(kVK_ANSI_S, "s", .maskCommand) }
        await k.handleKeys()
        #expect(k.pastes == 2)
        // With a letter before it.
        for (code, text, flags) in [cmdS, abc[0], cmdS, cmdS] { try k.press(code, text, flags) }
        await k.handleKeys()
        #expect(k.pastes == 4)
        #expect(k.equation == Equation(root: Slot(text: "xa")))
    }
}

/// Cmd+W held too long: one close, and no beep for the repeats.
@MainActor
@Test(arguments: [true, false])
func aHeldCmdWIsOneClose(fastInsert: Bool) async throws {
    try await withKeyboard(fastInsert: fastInsert) { k in
        try k.press(kVK_ANSI_W, "w", .maskCommand, repeats: 7)
        for (code, text, flags) in abc { try k.press(code, text, flags) }
        await k.handleKeys()
        #expect(k.pastes == 1)
        #expect(k.typedIntoPages == "abc")
        #expect(k.beeps == 0)
    }
}

/// Cmd+W held longer than the whole close: the editor is gone, and the repeats went on to Pages and
/// closed the document window. The tap stays until the key is up.
@MainActor
@Test(arguments: [true, false], [CGEventFlags.maskCommand, []])
func aHeldCmdWNeverReachesPages(fastInsert: Bool, flagsAtTheEnd: CGEventFlags) async throws {
    try await withKeyboard(fastInsert: fastInsert) { k in
        try k.press(kVK_ANSI_W, "w", .maskCommand, letsGo: false)
        await k.handleKeys()
        #expect(!k.editor.isOpen)
        #expect(k.pastes == 1)
        k.isRepeating = true
        try k.press(kVK_ANSI_W, "w", .maskCommand, repeats: 3, letsGo: false)
        #expect(k.queued == 0)
        try k.press(kVK_ANSI_W, "w", flagsAtTheEnd, repeats: 3) // Cmd can be up first
        k.isRepeating = false
        #expect(k.queued == 0)
        await k.mainQueue()
        #expect(k.input.taps.allSatisfy { !$0.isUp })
        // The next Cmd+W is for Pages.
        try k.press(kVK_ANSI_W, "w", .maskCommand)
        #expect(k.queued == 1)
        k.forgetQueue()
    }
}

/// macOS repeats only the last key that went down. So the next key also ends it, if the end of the
/// Cmd+W was not seen.
@MainActor
@Test func theNextKeyEndsTheWaitForTheCmdW() async throws {
    try await withKeyboard(fastInsert: true) { k in
        try k.press(kVK_ANSI_W, "w", .maskCommand, letsGo: false)
        await k.handleKeys()
        #expect(k.input.taps.contains { $0.isUp })
        try k.press(kVK_ANSI_A, "a")
        #expect(k.queued == 1) // it goes to Pages
        await k.mainQueue()
        #expect(k.input.taps.allSatisfy { !$0.isUp })
        await k.handleKeys()
        #expect(k.typedIntoPages == "a")
    }
}

/// A shortcut of macOS during an Update, typed again a second later: the user is somewhere else by
/// then. It is dropped with a beep. The editor's own shortcuts come back.
@MainActor
@Test(arguments: [true, false])
func aSystemShortcutDuringAnUpdateDoesNotComeBack(fastInsert: Bool) async throws {
    try await withKeyboard(fastInsert: fastInsert) { k in
        k.hold.systemShortcuts = { [[kVK_Tab, cmdKey], [kVK_Tab, cmdKey | shiftKey], [kVK_Space, cmdKey],
                                    [kVK_LeftArrow, controlKey | 0x20000]] }
        try k.press(kVK_ANSI_S, "s", .maskCommand)
        try k.press(kVK_ANSI_A, "a")
        let shortcuts: [(Int, CGEventFlags)] = [
            (kVK_Tab, .maskCommand), (kVK_Tab, [.maskCommand, .maskShift]), (kVK_Space, .maskCommand),
            (kVK_LeftArrow, [.maskControl, .maskSecondaryFn]), (kVK_ANSI_Q, .maskCommand),
            (kVK_ANSI_Q, [.maskCommand, .maskControl]), (kVK_ANSI_H, .maskCommand), (kVK_Space, .maskControl),
        ]
        for (code, flags) in shortcuts { try k.press(code, "", flags) }
        try k.press(kVK_ANSI_B, "b")
        var typed: [HeldKey] = []
        k.hold.replay = { typed += $0 }
        await k.handleKeys()
        #expect(typed.map(\.keyCode) == [kVK_ANSI_A, kVK_ANSI_H, kVK_Space, kVK_ANSI_B].map { CGKeyCode($0) })
        #expect(k.beeps == 1)
    }
}

/// Without a replacement the list is that of this Mac.
@MainActor
@Test func theListOfTheSystemShortcutsHasCmdTab() {
    #expect(KeyboardHold().systemShortcuts().contains([kVK_Tab, cmdKey]))
}

/// The editor is shown and does not get the keyboard: Pages keeps it. Cmd+S there is for Pages, and
/// so are the letters after it.
@MainActor
@Test(arguments: [true, false])
func aCmdSInPagesNextToAnEditorThatIsNotKeyHoldsNothing(fastInsert: Bool) async throws {
    try await withKeyboard(fastInsert: fastInsert, becomesKey: false) { k in
        let pages: pid_t = 42
        for (code, text, flags) in [cmdS] + abc { try k.press(code, text, flags, target: pages) }
        #expect(k.hold.kept.isEmpty)
        // It gets the keyboard, and the app has not heard of it yet: the letters keep their order.
        for (code, text, flags) in [cmdS] + abc { try k.press(code, text, flags, target: getpid()) }
        #expect(k.hold.kept.map(\.text) == ["a", "b", "c"])
    }
}

/// Our app hangs after a Cmd+S. The user clicks in Pages and types there: these keys go to Pages at
/// once. The keys for the editor wait for it.
@MainActor
@Test func keysForPagesPassWhileOurAppHasNotTakenTheCmdS() async throws {
    try await withKeyboard(fastInsert: true) { k in
        for (code, text, flags) in [cmdS] + abc { try k.press(code, text, flags, target: getpid()) }
        let queued = k.queued
        for (code, text, flags) in abc { try k.press(code, text, flags, target: 42) }
        #expect(k.queued == queued + 3)
        #expect(k.hold.kept.map(\.text) == ["a", "b", "c"])
    }
}

/// Cmd+S in another app while the editor is open: nothing is held there.
@MainActor
@Test func aStartKeyInAnotherAppStartsNoHold() throws {
    let hold = KeyboardHold()
    hold.isStartKey = KeyboardHold.isCommitKey
    hold.allowedFront = { $0 == 42 }
    hold.frontmost = { 7 } // TextEdit
    hold.arm()
    defer { hold.disarm() }
    func event(_ code: Int, _ flags: CGEventFlags = []) throws -> CGEvent {
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                     virtualKey: CGKeyCode(code), keyDown: true))
        e.flags = flags
        return e
    }
    #expect(hold.handle(.keyDown, try event(kVK_ANSI_S, .maskCommand)) != nil)
    #expect(!hold.isHolding)
    hold.noteFront(42)
    #expect(hold.handle(.keyDown, try event(kVK_ANSI_S, .maskCommand)) != nil)
    #expect(hold.isHolding)
}

/// With another window as the key window, Cmd+S is not for the editor: nothing is held.
@MainActor
@Test func aCmdSOutsideTheEditorHoldsNothing() async throws {
    try await withKeyboard(fastInsert: true) { k in
        k.editor.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        #expect(k.input.taps.allSatisfy { !$0.isUp })
        for (code, text, flags) in [cmdS] + abc { try k.press(code, text, flags) }
        #expect(k.hold.kept.isEmpty)
        k.editor.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        #expect(k.input.taps.last?.isUp == true)
    }
}

/// A commit that no Cmd+S or Cmd+W started (a click on the close button or in the menu): the tap
/// starts with it. What our app still gets then was typed before what the tap keeps.
@MainActor
@Test func keysThatOurAppStillGetsComeBeforeTheKeysOfTheTap() throws {
    let hold = KeyboardHold()
    var typed: [HeldKey] = []
    hold.replay = { typed += $0 }
    hold.keyboardApp = { getpid() }
    hold.beginHolding(keepAppKeys: true) // as hold() does, without the tap
    func event(_ code: Int, _ text: String) throws -> CGEvent {
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                     virtualKey: CGKeyCode(code), keyDown: true))
        e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        return e
    }
    hold.take(try event(kVK_ANSI_C, "c"))
    for (code, text) in [(kVK_ANSI_A, "a"), (kVK_ANSI_B, "b")] {
        #expect(hold.keepLocal(try #require(NSEvent(cgEvent: event(code, text))), ourWindowIsKey: true) == nil)
    }
    hold.release()
    #expect(typed.map(\.text) == ["a", "b", "c"])
}

/// A text expander types each letter with the same key code and gives the event its text, as we
/// do for the keys typed again: "abc" came back as "aaa".
@MainActor
@Test func aHeldKeyKeepsTheTextThatAProgramGaveIt() throws {
    let hold = KeyboardHold()
    var typed: [HeldKey] = []
    hold.replay = { typed += $0 }
    hold.keyboardApp = { getpid() }
    hold.beginHolding()
    hold.use(layout: HeldKey.currentLayout())
    for text in ["b", "\u{5D0}", "A long text, more than 16"] {
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 0, keyDown: true))
        e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        e.flags = []
        hold.take(e)
    }
    hold.release()
    #expect(typed.map(\.text) == ["b", "\u{5D0}", "A long text, more than 16"])
}

@MainActor
@Test func onlyCmdSAndCmdWStartACommitsHold() throws {
    func starts(_ code: Int, _ text: String, _ flags: CGEventFlags) throws -> Bool {
        let e = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true))
        e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        e.flags = flags
        return KeyboardHold.isCommitKey(e)
    }
    #expect(try starts(kVK_ANSI_S, "s", .maskCommand))
    #expect(try starts(kVK_ANSI_W, "w", .maskCommand))
    #expect(try starts(kVK_ANSI_Semicolon, "s", .maskCommand)) // Dvorak
    #expect(try starts(kVK_ANSI_S, "\u{5D3}", .maskCommand)) // Hebrew
    #expect(try !starts(kVK_ANSI_S, "s", []))
    #expect(try !starts(kVK_ANSI_S, "s", [.maskCommand, .maskShift]))
    #expect(try !starts(kVK_ANSI_E, "e", .maskCommand))
}
}
