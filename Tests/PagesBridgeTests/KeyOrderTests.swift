// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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
        hold.gap = 0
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

    func takeQueue() -> [CGEvent] {
        defer { queue = [] }
        return queue
    }

    /// The hold of the open (`withRefill`).
    var open: KeyboardHold!

    /// What the user does while the held keys are typed again: after so many events of ours (0: before the
    /// first one). It is at the taps before our next event.
    func user(typesAt positions: [Int: @MainActor () throws -> Void]) throws {
        var posts = 0
        input.onPost = { [unowned self] in
            if posts == 0 { #expect(throws: Never.self) { try positions[0]?() } }
            press($0)
            posts += 1
            #expect(throws: Never.self) { try positions[posts]?() }
        }
    }

    /// The text that `refill` has typed.
    func output(_ refill: Refill) -> String {
        if [.close, .closeFastInsert].contains(refill) { return typedIntoPages }
        let text = String(String.UnicodeScalarView(equation.root.items.compactMap(\.char?.scalar)))
        return refill == .open ? text : String(text.dropFirst())
    }

    func event(_ code: Int, _ text: String, _ flags: CGEventFlags = []) throws -> CGEvent {
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                     virtualKey: CGKeyCode(code), keyDown: true))
        e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        e.flags = flags
        return e
    }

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

// MARK: Keys typed while the held keys are typed again

/// Seen on screen: Cmd+E, then `abcdxyzw` with 20 ms between the keys, gave "adbxcyzw". A key that the
/// user typed between two of the held keys went past the rest of them. The held keys are 3, so 6 events:
/// here the user types after each of them, before the first one (0), and after the last one.
@MainActor
@Test(arguments: [true, false])
func aKeyTypedDuringTheRefillWaitsForTheHeldKeys(toEditor: Bool) throws {
    for position in 0...6 {
        let input = FakeInput()
        try LiveSystem.$testInput.withValue(input) {
            let hold = KeyboardHold()
            hold.gap = 0
            hold.keyboardApp = { getpid() }
            hold.editorHasKeyboard = { true }
            hold.hold()
            let tap = try #require(input.taps.first)
            var got: [String?] = []
            func press(_ e: CGEvent) { if !tap.isUp || tap.passes(e.type, e), e.type == .keyDown { got.append(HeldKey(e).text) } }
            func user(_ text: String) throws {
                for down in [true, false] {
                    let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 0, keyDown: down))
                    e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
                    press(e)
                }
            }
            for text in ["a", "b", "c"] { try user(text) }
            #expect(got.isEmpty)
            var posts = 0
            input.onPost = { e in
                if position == 0, posts == 0 { #expect(throws: Never.self) { try user("d") } }
                press(e)
                posts += 1
                if posts == position { #expect(throws: Never.self) { try user("d") } }
            }
            hold.release(toEditor: toEditor)
            #expect(got == ["a", "b", "c", "d"], "typed after \(position) events")
            #expect(!hold.isHolding)
            #expect(!tap.isUp)
        }
    }
}

/// The user goes on during the refill, one key for each event of it. Then a long word.
@MainActor
@Test(arguments: [Refill.open, .update, .closeFastInsert])
func aUserWhoGoesOnDuringTheRefillKeepsTheOrder(_ refill: Refill) async throws {
    try await withRefill(refill) { k, afterTheRefill in
        let word = "defghijklmnopqrstuvwyz".map(String.init)
        var user: [Int: @MainActor () throws -> Void] = [:]
        for (i, c) in word.enumerated() { user[i] = { try k.press(kVK_ANSI_A, c) } }
        try k.user(typesAt: user)
        try await afterTheRefill()
        #expect(k.output(refill) == "abc" + word.joined())
    }
}

/// Cmd+W is still down while the held keys go into Pages: its repeats stay out (they closed the window).
@MainActor
@Test func theRepeatsOfAHeldCmdWStayOutDuringTheRefill() async throws {
    try await withKeyboard(fastInsert: true) { k in
        try k.press(kVK_ANSI_W, "w", .maskCommand, letsGo: false)
        for text in ["a", "b", "c"] { k.hold.take(try k.event(0, text)) }
        var user: [Int: @MainActor () throws -> Void] = [:]
        for position in 0...6 {
            user[position] = {
                k.isRepeating = true
                try k.press(kVK_ANSI_W, "w", .maskCommand, letsGo: false)
                k.isRepeating = false
            }
        }
        try k.user(typesAt: user)
        await k.handleKeys()
        #expect(k.typedIntoPages == "abc")
        #expect(k.pastes == 1)
        #expect(k.beeps == 0)
        #expect(k.queued == 0)
    }
}

/// A held Cmd+S goes to the editor again and starts an Update. What comes after it waits for that one,
/// also the keys that the user types now.
@MainActor
@Test(arguments: zip([true, false], [0, 3]))
func theKeysAfterAHeldCmdSWaitForItsUpdate(fastInsert: Bool, after position: Int) async throws {
    try await withKeyboard(fastInsert: fastInsert) { k in
        for (code, text, flags) in [cmdS, abc[0], cmdS, abc[1]] { try k.press(code, text, flags) }
        try k.user(typesAt: [position: { try k.press(kVK_ANSI_C, "c") }])
        await k.handleKeys()
        #expect(k.underWay == [])
        #expect(k.equation == Equation(root: Slot(text: "xabc")))
        #expect(k.pastes == 2)
        #expect(!k.hold.isHolding)
    }
}

/// The editor has just opened, and the held keys go into it. A Cmd+W now is for the editor, after them,
/// and the letters after it are for Pages.
@MainActor
@Test(arguments: [0, 5])
func aCmdWDuringTheRefillOfTheOpen(after position: Int) async throws {
    try await withRefill(.open) { k, afterTheRefill in
        try k.user(typesAt: [position: {
            for (code, text, flags) in [cmdW, (kVK_ANSI_Y, "y", []), (kVK_ANSI_Z, "z", [])] { try k.press(code, text, flags) }
        }])
        try await afterTheRefill()
        #expect(k.output(.open) == "abc")
        #expect(k.typedIntoPages == "yz")
        #expect(k.pastes == 1)
    }
}

/// The tap has its own thread. It gets a key while the hold still is on, and the hold ends before the key is
/// kept: the key goes on to the app. Kept, it was lost.
@MainActor
@Test func aKeyAtTheEndOfTheHoldIsNotLost() throws {
    let hold = KeyboardHold()
    hold.keyboardApp = { getpid() }
    hold.beginHolding()
    nonisolated(unsafe) var looks = 0
    hold.isStartKey = { [unowned hold] _ in
        looks += 1
        if looks == 2 { MainActor.assumeIsolated { hold.release() } } // the last look before the key is kept
        return false
    }
    let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 0, keyDown: true))
    #expect(hold.handle(.keyDown, e) != nil)
    #expect(looks == 3) // and one more, now with no hold
    #expect(!hold.isHolding)
    #expect(hold.kept.isEmpty)
}

/// Our last key is posted and not at the tap yet. A key of the user that is there first waits: else it was
/// before our last key.
@MainActor
@Test func theHoldWaitsUntilItsLastKeyHasPassed() throws {
    let input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        let hold = KeyboardHold()
        hold.keyboardApp = { getpid() }
        hold.lastKeyWait = 60
        hold.gap = 0
        hold.hold()
        let tap = try #require(input.taps.first)
        hold.take(try event("a"))
        hold.take(try event("b"))
        nonisolated(unsafe) let users = try event("c")
        nonisolated(unsafe) var passed: [String?] = [] // by one queue at a time
        let events = DispatchQueue(label: "events of macOS")
        let released = DispatchSemaphore(value: 0)
        var posts = 0
        input.onPost = { e in
            nonisolated(unsafe) let e = e
            posts += 1
            let isLast = posts == 4
            events.async {
                if isLast {
                    // Time for a release that does not wait to end. The right one ends only after our last event.
                    _ = released.wait(timeout: .now() + 0.02)
                    if tap.passes(.keyDown, users) { passed.append("c") }
                    passed.append("last event")
                }
                if tap.passes(e.type, e), e.type == .keyDown { passed.append(HeldKey(e).text) }
            }
        }
        hold.release()
        released.signal()
        events.sync {}
        #expect(passed == ["a", "b", "last event", "c"])
        #expect(!tap.isUp)
    }
    func event(_ text: String) throws -> CGEvent {
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 0, keyDown: true))
        e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        return e
    }
}

/// Our keys do not come back to the tap (a password field somewhere: macOS hides the keys from taps). The
/// hold ends all the same.
@MainActor
@Test func theHoldEndsWhenItsKeysDoNotComeBack() async throws {
    try await withRefill(.open) { k, _ in
        k.open.lastKeyWait = 0
        k.input.onPost = { _ in }
        k.open.release()
        #expect(!k.open.isHolding)
        #expect(k.input.posted.count == 6)
    }
}

/// A program that types faster than the held keys go out, without an end: the hold ends all the same.
@MainActor
@Test func theHoldEndsAlsoWhenTheKeysNeverStop() async throws {
    try await withRefill(.open) { k, _ in
        var time = ContinuousClock.now
        k.open.now = { time }
        var posts = 0
        k.input.onPost = { e in
            time += .milliseconds(100)
            posts += 1
            if posts < 2000 { try? k.press(kVK_ANSI_D, "d") }
            k.press(e)
        }
        k.open.release()
        #expect(!k.open.isHolding)
        #expect(posts < 2000)
        #expect(k.open.kept.isEmpty)
        // The next hold keeps keys as before.
        k.open.hold()
        try k.press(kVK_ANSI_D, "d")
        #expect(k.open.kept.count == 1)
        k.open.releaseWithoutTyping()
    }
}

/// Pages answers the question which app has the keyboard only when it has handled the key before: 70 ms.
/// The user types a key each 40 ms and does not stop. The order is right, and the hold ends while he types.
@MainActor
@Test func aRefillSlowerThanTheUserKeepsTheOrderAndEnds() async throws {
    try await withRefill(.open) { k, _ in
        var time = ContinuousClock.now
        var nextKey = time + .milliseconds(40)
        var typed = 3 // abc
        k.open.now = { time }
        k.open.keyboardApp = {
            time += .milliseconds(70)
            while nextKey <= time, typed < 500 {
                try? k.press(kVK_ANSI_A, "\(typed),")
                typed += 1
                nextKey += .milliseconds(40)
            }
            return getpid()
        }
        k.open.release()
        #expect(!k.open.isHolding)
        #expect(typed < 100) // seconds of typing, not all of it
        #expect(k.takeQueue().map { HeldKey($0).text } == ["a", "b", "c"] + (3..<typed).map { "\($0)," })
    }
}

/// macOS tells the tap which app a key goes to. Then nobody has to ask Pages for each key.
@MainActor
@Test(arguments: [Refill.open, .close])
func theRefillAsksOnceWhichAppHasTheKeyboard(_ refill: Refill) async throws {
    try await withRefill(refill) { k, afterTheRefill in
        var asked = 0
        for hold in [k.hold, k.open!] {
            hold.allowedFront = { $0 == getpid() }
            hold.keyboardApp = { asked += 1; return getpid() }
            hold.editorHasKeyboard = { asked += 1; return true }
        }
        k.input.onPost = { e in
            e.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(getpid()))
            k.press(e)
        }
        try await afterTheRefill()
        #expect(k.output(refill) == "abc")
        // One more: `startKeyWasHandled` can ask too.
        #expect((1...2).contains(asked))
    }
}

/// Keys for the editor, and macOS says that they go to Pages: that is no answer that the editor has the
/// keyboard. The question is asked for each key, and with a no the rest stays out of Pages.
@MainActor
@Test func keysForTheEditorAreNotSentOnAnAnswerForPages() throws {
    let input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        let hold = KeyboardHold()
        var beeps = 0, asked = 0
        hold.gap = 0
        hold.beep = { beeps += 1 }
        hold.editorHasKeyboard = { asked += 1; return asked < 3 }
        hold.hold()
        hold.setAllowedTargets([42, getpid()])
        let tap = try #require(input.taps.first)
        for code in [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D] {
            hold.take(try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)))
        }
        input.onPost = { e in
            e.setIntegerValueField(.eventTargetUnixProcessID, value: 42)
            _ = tap.passes(e.type, e)
        }
        hold.release(toEditor: true)
        #expect(asked == 3)
        #expect(input.posted.count == 4)
        #expect(beeps == 1)
        #expect(!hold.isHolding)
    }
}

/// The keyboard goes to another app between the question and the key: macOS says so at the tap. The key does
/// not go there, nor does the rest, also not when the user is back at once.
@MainActor
@Test(arguments: [0, 3])
func aKeyOnItsWayToAnotherAppIsStoppedAtTheTap(after position: Int) async throws {
    try await withRefill(.open) { k, _ in
        k.open.setAllowedTargets([getpid()])
        k.open.allowedFront = { $0 == getpid() }
        var posts = 0
        k.input.onPost = { e in
            e.setIntegerValueField(.eventTargetUnixProcessID, value: posts == position ? 999 : Int64(getpid()))
            posts += 1
            k.press(e)
        }
        k.open.release()
        #expect(k.takeQueue().map { HeldKey($0).text } == Array(["a", "b"].prefix((position + 1) / 2)))
        #expect(k.beeps == 1)
        #expect(!k.open.isHolding)
        #expect(k.open.kept.isEmpty)
    }
}

/// The user goes to another app during the refill: the rest is dropped with one beep, and the hold is over.
/// The keys for that app go to it.
@MainActor
@Test(arguments: [1, 3])
func aSwitchDuringTheRefillDropsTheRest(after position: Int) async throws {
    try await withRefill(.open) { k, _ in
        var keyboard = getpid()
        k.open.keyboardApp = { keyboard }
        k.open.allowedFront = { $0 == getpid() }
        k.open.setAllowedTargets([getpid()])
        try k.user(typesAt: [position: {
            try k.press(kVK_ANSI_D, "d") // before the switch
            keyboard = 999
            try k.press(kVK_ANSI_X, "x", target: 999)
        }])
        let typed = (position + 1) / 2
        k.open.release()
        #expect(k.input.posted.count == typed * 2)
        #expect(k.queued == typed + 1)
        #expect(!k.open.isHolding)
        #expect(k.open.kept.isEmpty)
        #expect(k.beeps == 1)
        k.forgetQueue()
    }
}

/// A dead key (Option+E) as the last held key: it is typed again as the key itself, so the app makes the
/// letter with the next key, which can come now or while the dead key is on its way.
@MainActor
@Test(arguments: [2, 3])
func aDeadKeyDuringTheRefillWorksWithTheNextKey(nextAfter position: Int) async throws {
    var dead: UInt32 = 0
    guard let layout = HeldKey.currentLayout(), // none in CI
          HeldKey.translate(CGKeyCode(kVK_ANSI_E), flags: .maskAlternate, layout: layout, deadKeys: true, state: &dead) == "",
          HeldKey.translate(CGKeyCode(kVK_ANSI_E), flags: [], layout: layout) == "e" else { return } // not US
    try await withKeyboard(fastInsert: true) { k in
        let hold = k.hold
        hold.hold(keepAppKeys: false)
        hold.use(layout: layout)
        hold.take(try k.event(kVK_ANSI_A, "a"))
        try k.user(typesAt: [1: { try k.press(kVK_ANSI_E, "", .maskAlternate) },
                             position: { try k.press(kVK_ANSI_E, "e") }])
        hold.release()
        let got = k.takeQueue()
        if position == 2 { // before the dead key went out: one letter, made here
            #expect(got.map { HeldKey($0).text } == ["a", "\u{E9}"])
        } else {
            #expect(got.map { $0.getIntegerValueField(.keyboardEventKeycode) }.suffix(2) == [Int64(kVK_ANSI_E), Int64(kVK_ANSI_E)])
            #expect(got.map { $0.flags.contains(.maskAlternate) } == [false, true, false])
        }
    }
}
}

// MARK: A dead key at the end of the open

/// The keys that come out of a hold of the open.
@MainActor
private final class OpenKeys {
    let hold = KeyboardHold.forOpen(isPages: { _ in true })
    let open: OpenKeyHold
    var got: [CGEvent] = []
    var beeps = 0
    let pages: pid_t = 42
    private let input: FakeInput

    init(_ input: FakeInput, layout: Data) {
        self.input = input
        open = OpenKeyHold(hold)
        hold.frontmost = { getpid() }
        hold.keyboardApp = { getpid() }
        hold.beep = { [unowned self] in beeps += 1 }
        hold.gap = 0
        open.editorHasKeyboard = { true }
        input.onPost = { [unowned self] in send($0) }
        open.begin()
        hold.setAllowedTargets([getpid(), pages])
        hold.use(layout: layout)
    }

    private func send(_ e: CGEvent) {
        if let tap = input.taps.last, tap.isUp, !tap.passes(e.type, e) { return }
        if e.type == .keyDown { got.append(e) }
    }

    func press(_ code: Int, _ text: String, _ flags: CGEventFlags = [], to target: pid_t = getpid()) {
        guard let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(code), keyDown: true)
        else {
            Issue.record("no event")
            return
        }
        e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        e.flags = flags
        e.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(target))
        send(e)
    }
    func pressDeadKey() { press(kVK_ANSI_E, "", .maskAlternate) }

    /// Each key: its text, or "dead" for a dead key that the app gets as the key itself.
    var texts: [String] {
        got.map {
            if $0.flags.contains(.maskAlternate) { return "dead" }
            return HeldKey.name(of: $0)
        }
    }
}

/// `body` runs with a hold of the open that has the `keys`; then the editor is there and the hold ends.
/// `pauses`: what the user does in the pause number n of the wait after it.
@MainActor
private func withTheEndOfTheOpen(_ keys: (OpenKeys) -> Void, waits: Bool = true, pauses: [Int: (OpenKeys) -> Void] = [:],
                                 _ body: (OpenKeys, LateClock) async throws -> Void) async throws {
    var dead: UInt32 = 0
    guard let layout = HeldKey.currentLayout(), // none in CI
          HeldKey.translate(CGKeyCode(kVK_ANSI_E), flags: .maskAlternate, layout: layout, deadKeys: true, state: &dead) == "",
          HeldKey.translate(CGKeyCode(kVK_ANSI_E), flags: [], layout: layout) == "e" else { return } // not US
    let input = FakeInput()
    try await LiveSystem.$testInput.withValue(input) {
        let k = OpenKeys(input, layout: layout)
        defer { k.open.end(typing: false) }
        keys(k)
        #expect(k.got.isEmpty)
        let clock = LateClock(late: .zero) { pauses[$0]?(k) }
        try await FreeTime.$clock.withValue(clock) {
            k.open.end(waitsAfterADeadKey: waits)
            await k.open.waiting?.value
            try await body(k, clock)
        }
        #expect(!k.open.isHolding)
        #expect(!k.hold.isHolding)
        #expect(input.taps.allSatisfy { !$0.isUp })
    }
}

/// #477: Cmd+E, Option+E, and E 100 to 160 ms later gave "e" with Fast Insert off (seen on screen). The hold ended
/// between the two while our app was still on its way to the front, and the editor did not put them together.
/// Now the hold makes the letter itself. Space gives the accent alone, a letter with no accent both.
@MainActor
@Test(arguments: [(kVK_ANSI_E, "e", "\u{E9}"), (kVK_Space, " ", "\u{B4}"), (kVK_ANSI_X, "x", "\u{B4}x")])
func theLetterAfterADeadKeyAtTheEndOfTheOpen(_ next: (code: Int, text: String, result: String)) async throws {
    for before in ["", "a"] {
        try await withTheEndOfTheOpen({ k in
            if before != "" { k.press(kVK_ANSI_A, "a") }
            k.pressDeadKey()
        }, pauses: [3: { $0.press(next.code, next.text) }]) { k, clock in
            #expect(k.texts.joined() == before + next.result)
            #expect(clock.pauses == 3) // it goes on at once
        }
    }
}

/// No key comes: the dead key goes to the editor after the limit, and the hold ends.
@MainActor
@Test func aDeadKeyAloneGoesOnAfterTheLimit() async throws {
    try await withTheEndOfTheOpen({ $0.press(kVK_ANSI_A, "a"); $0.pressDeadKey() }) { k, clock in
        #expect(k.texts == ["a", "dead"])
        #expect(clock.passed >= .milliseconds(500) && clock.passed < .milliseconds(600))
        k.press(kVK_ANSI_E, "e")
        #expect(k.texts == ["a", "dead", "e"])
        #expect(k.beeps == 0)
    }
}

/// With Fast Insert our app does not come to the front, and the editor puts the two keys together: no wait. None
/// too when the dead key has its letter.
@MainActor
@Test func thereIsNoWaitWithoutNeed() async throws {
    try await withTheEndOfTheOpen({ $0.pressDeadKey() }, waits: false) { k, clock in
        #expect(k.texts == ["dead"])
        #expect(clock.pauses == 0)
    }
    try await withTheEndOfTheOpen({ k in
        k.press(kVK_ANSI_A, "a")
        k.pressDeadKey()
        k.press(kVK_ANSI_E, "e")
        k.press(kVK_ANSI_B, "b")
    }) { k, clock in
        #expect(k.texts == ["a", "\u{E9}", "b"])
        #expect(clock.pauses == 0)
    }
}

/// The user clicks in Pages and types there. That letter goes to Pages at once and with no accent, and the dead key
/// goes to no app.
@MainActor
@Test func aClickInPagesAfterADeadKey() async throws {
    try await withTheEndOfTheOpen({ $0.pressDeadKey() }, pauses: [2: { k in
        k.open.editorHasKeyboard = { false }
        k.hold.keyboardApp = { k.pages }
        k.press(kVK_ANSI_E, "e", to: k.pages)
        #expect(k.texts == ["e"])
    }]) { k, _ in
        #expect(k.texts == ["e"])
        #expect(k.beeps == 1)
    }
}

/// Cmd+W or another shortcut for the editor, or an arrow, does not wait for the limit, and comes after the dead key.
@MainActor
@Test func aShortcutAfterADeadKeyGoesOnAtOnce() async throws {
    try await withTheEndOfTheOpen({ $0.pressDeadKey() }, pauses: [2: { $0.press(kVK_ANSI_W, "w", .maskCommand) }]) { k, clock in
        #expect(k.texts == ["dead", "Cmd+w"])
        #expect(clock.pauses == 2)
    }
    try await withTheEndOfTheOpen({ $0.pressDeadKey() }, pauses: [2: { $0.press(kVK_LeftArrow, "\u{F702}") }]) { k, clock in
        #expect(k.got.map { $0.getIntegerValueField(.keyboardEventKeycode) } == [Int64(kVK_ANSI_E), Int64(kVK_LeftArrow)])
        #expect(clock.pauses == 2)
    }
}

/// During the wait the editor gets the keyboard one more time, or a new open begins and fails: the hold ends.
@MainActor
@Test func aSecondEndDuringTheWait() async throws {
    try await withTheEndOfTheOpen({ $0.pressDeadKey() }, pauses: [2: { $0.open.end(waitsAfterADeadKey: true) }]) { k, clock in
        #expect(k.texts == ["dead"])
        #expect(clock.passed < .milliseconds(600)) // not from the start again
    }
    try await withTheEndOfTheOpen({ $0.pressDeadKey() }, pauses: [2: { $0.open.begin(); $0.open.end(typing: false) }]) { k, clock in
        #expect(k.texts == [])
        #expect(clock.pauses <= 3)
    }
}

/// Where the held keys `abc` go.
enum Refill {
    /// After Cmd+E: into the new editor.
    case open
    /// After Cmd+S: into the editor.
    case update, updateFastInsert
    /// After Cmd+W: into Pages.
    case close, closeFastInsert
}

/// `body` runs with `abc` held. Its second argument lets them go, and handles all keys.
@MainActor
private func withRefill(_ refill: Refill, _ body: @MainActor (FakeKeyboard, _ afterTheRefill: @MainActor () async throws -> Void) async throws -> Void) async throws {
    let input = FakeInput()
    try await LiveSystem.$testInput.withValue(input) {
        // As in the app: the tap of the open is up before the one of the commit.
        let open = KeyboardHold.forOpen(isPages: { _ in true })
        open.frontmost = { getpid() }
        open.keyboardApp = { getpid() }
        open.gap = 0
        if refill == .open { open.arm() }
        let k = FakeKeyboard(input, fastInsert: [.open, .updateFastInsert, .closeFastInsert].contains(refill))
        k.open = open
        open.beep = { k.beeps += 1 }
        defer {
            open.disarm()
            k.end()
        }
        switch refill {
        case .open:
            try k.press(kVK_ANSI_E, "e", .maskCommand)
            k.forgetQueue()
            for (code, text, flags) in abc { try k.press(code, text, flags) }
            open.hold()
            open.disarm() // the editor is key
            #expect(k.queued == 0)
            try await body(k) {
                open.release()
                await k.handleKeys()
                #expect(!open.isHolding)
                #expect(k.input.taps[0].isUp == false)
            }
        case .update, .updateFastInsert, .close, .closeFastInsert:
            try k.press(kVK_ANSI_X, "x")
            await k.handleKeys()
            let isUpdate = [.update, .updateFastInsert].contains(refill)
            for (code, text, flags) in [isUpdate ? cmdS : cmdW] + abc { try k.press(code, text, flags) }
            try await body(k) { await k.handleKeys() }
        }
    }
}

// MARK: A key at any moment of a change of the hold

/// The tap has its own thread, so a key can come between any two steps of `hold`, `release` and `arm`. This
/// lock runs `atGap` each time the hold lets go of it, on the thread that did.
private final class GapLock: NSLock, @unchecked Sendable {
    var atGap: (() -> Void)?
    override func unlock() {
        super.unlock()
        guard let run = atGap else { return }
        atGap = nil // not for the locks of the key itself
        run()
        if atGap == nil { atGap = run }
    }
}

/// A hold with a commit's start keys, its tap, and what the tap lets through.
@MainActor
private final class GapKeyboard {
    let gaps = GapLock()
    let hold: KeyboardHold
    let input: FakeInput
    var got: [String] = []
    var tap: FakeInput.Tap? { input.taps.last }
    let pages: pid_t = 42

    init(_ input: FakeInput) {
        self.input = input
        hold = KeyboardHold(lock: gaps)
        hold.isStartKey = KeyboardHold.isCommitKey
        hold.gap = 0
        hold.systemShortcuts = { [] }
        hold.frontmost = { getpid() }
        hold.editorHasKeyboard = { true }
        input.onPost = { [unowned self] e in
            // The tap works on one event at a time: no key of the user in the middle of ours.
            let atGap = gaps.atGap
            gaps.atGap = nil
            send(e)
            gaps.atGap = atGap
        }
    }

    private func send(_ e: CGEvent) {
        if let tap, tap.isUp, !tap.passes(e.type, e) { return }
        if e.type == .keyDown { got.append(HeldKey.name(of: e)) }
    }

    func press(_ code: Int, _ text: String, _ flags: CGEventFlags = [], to target: pid_t, letsGo: Bool = true) {
        for down in letsGo ? [true, false] : [true] {
            guard let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(code), keyDown: down)
            else {
                Issue.record("no event")
                return
            }
            e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
            e.flags = flags
            e.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(target))
            send(e)
        }
    }

    /// Runs `change` with `keys` at its gap number `n` (1: the first). False: it has not so many.
    func run(_ change: () -> Void, gap n: Int, _ keys: @escaping () -> Void) -> Bool {
        var gap = 0
        gaps.atGap = {
            gap += 1
            if gap == n { keys() }
        }
        change()
        gaps.atGap = nil
        return gap >= n
    }
}

private extension HeldKey {
    /// The text of the event; for a shortcut "Cmd+" and the key. A held shortcut is typed again as the key, and
    /// its text is then that of the keyboard layout of this Mac.
    static func name(of e: CGEvent) -> String {
        guard e.flags.contains(.maskCommand) else { return HeldKey(text: e).text ?? "" }
        let code = Int(e.getIntegerValueField(.keyboardEventKeycode))
        return "Cmd+" + ([kVK_ANSI_S: "s", kVK_ANSI_W: "w"][code] ?? "\(code)")
    }

    /// The string of the event, with a shortcut's too.
    init(text e: CGEvent) {
        var n = 0
        var chars = [UniChar](repeating: 0, count: 8)
        e.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &n, unicodeString: &chars)
        self.init(text: String(utf16CodeUnits: chars, count: n), keyCode: 0, flags: 0)
    }
}

/// `body` runs for the gap 1, 2, ... with a new keyboard, until it returns false: the change has no such gap.
@MainActor
private func atEachGap(atLeast: Int, _ body: @MainActor (GapKeyboard, _ gap: Int) -> Bool) {
    var gap = 1
    while true {
        let input = FakeInput()
        let isGap = LiveSystem.$testInput.withValue(input) { () -> Bool in
            let k = GapKeyboard(input)
            defer {
                if k.hold.isHolding { k.hold.releaseWithoutTyping() }
                k.hold.disarm()
            }
            k.hold.beep = {}
            return body(k, gap)
        }
        if !isGap { break }
        gap += 1
    }
    #expect(gap > atLeast, "the keys came at \(gap - 1) gaps")
}

extension KeyOrderTests {

/// Seen on screen: one letter jumped to the front ("kabcdijlmno"). Cmd+W was for the editor, this letter is for
/// Pages, and it came when `release` had begun and still knew the app of the Cmd+W. `taken`: by a commit; else
/// nobody took the hold of the Cmd+W.
@MainActor
@Test(arguments: [true, false])
func aKeyAtAnyMomentOfTheReleaseWaitsForTheHeldKeys(taken: Bool) {
    atEachGap(atLeast: 5) { k, gap in
        k.hold.arm()
        k.press(kVK_ANSI_W, "w", .maskCommand, to: getpid())
        for text in ["a", "b"] { k.press(kVK_ANSI_A, text, to: getpid()) }
        if taken { k.hold.hold(keepAppKeys: true) }
        k.hold.disarm() // the editor is closed
        k.got = []
        let isGap = k.run({ k.hold.release() }, gap: gap) { k.press(kVK_ANSI_D, "d", to: k.pages) }
        if isGap { #expect(k.got == ["a", "b", "d"], "gap \(gap)") }
        #expect(!k.hold.isHolding)
        return isGap
    }
}

/// Cmd+W on an empty equation: the editor closes, and no commit takes the hold. Pages has the keyboard before the
/// hold ends.
@MainActor
@Test func aKeyForPagesAfterACloseWithNoCommitWaitsForTheHeldKeys() {
    atEachGap(atLeast: 5) { k, gap in
        k.hold.arm()
        k.press(kVK_ANSI_W, "w", .maskCommand, to: getpid())
        k.press(kVK_ANSI_A, "a", to: getpid())
        k.got = []
        k.hold.startKeyArrived()
        k.hold.disarm()
        k.hold.editorHasKeyboard = { false }
        let isGap = k.run({ k.hold.startKeyWasHandled() }, gap: gap) { k.press(kVK_ANSI_D, "d", to: k.pages) }
        if isGap { #expect(k.got == ["a", "d"], "gap \(gap)") }
        return isGap
    }
}

/// Cmd+S and a letter while the held keys go to the editor again: the letter waits for that commit, also when
/// the Cmd+S comes just as the hold ends.
@MainActor
@Test func aCmdSAtAnyMomentOfTheReleaseHoldsWhatFollows() {
    atEachGap(atLeast: 5) { k, gap in
        k.hold.arm()
        k.hold.hold()
        for text in ["a", "b"] { k.press(kVK_ANSI_A, text, to: getpid()) }
        let isGap = k.run({ k.hold.release(toEditor: true) }, gap: gap) {
            k.press(kVK_ANSI_S, "s", .maskCommand, to: getpid())
            k.press(kVK_ANSI_Y, "y", to: getpid())
        }
        if isGap {
            #expect(k.got == ["a", "b", "Cmd+s"], "gap \(gap)")
            #expect(k.hold.kept.map(\.text) == ["y"], "gap \(gap)")
            #expect(k.hold.isHolding)
        }
        return isGap
    }
}

/// The other way round: the hold ends while the tap works on the Cmd+S.
@MainActor
@Test func aReleaseAtAnyMomentOfACmdSHoldsWhatFollows() {
    atEachGap(atLeast: 5) { k, gap in
        k.hold.arm()
        k.hold.hold()
        let isGap = k.run({ k.press(kVK_ANSI_S, "s", .maskCommand, to: getpid()) }, gap: gap) { k.hold.release(toEditor: true) }
        if !isGap { k.hold.release(toEditor: true) }
        k.press(kVK_ANSI_Y, "y", to: getpid())
        #expect(k.got == ["Cmd+s"], "gap \(gap)")
        #expect(k.hold.kept.map(\.text) == ["y"], "gap \(gap)")
        return isGap
    }
}

/// A commit from the menu, with the tap up: a letter goes to the editor before the hold, or is kept.
@MainActor
@Test func aKeyAtAnyMomentOfTheHoldIsNotLost() {
    atEachGap(atLeast: 3) { k, gap in
        k.hold.arm()
        let isGap = k.run({ k.hold.hold() }, gap: gap) { k.press(kVK_ANSI_D, "d", to: getpid()) }
        k.press(kVK_ANSI_E, "e", to: getpid())
        k.hold.release()
        #expect(k.got == (isGap ? ["d", "e"] : ["e"]), "gap \(gap)")
        return isGap
    }
}

/// The same with a Cmd+S: the commit has the hold, and it is not one that nobody took.
@MainActor
@Test func aCmdSAtAnyMomentOfTheHoldDoesNotEndIt() {
    atEachGap(atLeast: 3) { k, gap in
        k.hold.arm()
        let isGap = k.run({ k.hold.hold() }, gap: gap) { k.press(kVK_ANSI_S, "s", .maskCommand, to: getpid()) }
        k.hold.startKeyWasHandled()
        #expect(k.hold.isHolding, "gap \(gap)")
        k.hold.release(toEditor: false)
        #expect(!k.hold.isHolding, "gap \(gap)")
        return isGap
    }
}

/// The tap is still up from a Cmd+W that is down, and a new editor asks for the keyboard: a Cmd+S in Pages is
/// not for it.
@MainActor
@Test func aCmdSInPagesAtAnyMomentOfTheArmHoldsNothing() {
    atEachGap(atLeast: 3) { k, gap in
        k.hold.arm()
        k.press(kVK_ANSI_W, "w", .maskCommand, to: getpid(), letsGo: false)
        k.hold.hold(keepAppKeys: true)
        k.hold.disarm()
        k.hold.release()
        #expect(k.tap?.isUp == true)
        let isGap = k.run({ k.hold.arm(editorIsKey: false) }, gap: gap) { k.press(kVK_ANSI_S, "s", .maskCommand, to: k.pages) }
        #expect(!k.hold.isHolding, "gap \(gap)")
        return isGap
    }
}
}
