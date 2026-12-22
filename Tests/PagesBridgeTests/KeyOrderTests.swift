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
    private var picture: Data?
    /// The text typed into Pages, after the equation.
    var typedIntoPages = ""
    var errors: [Error] = []
    /// Letters on their way to our app when a commit started. The keyboard goes from the editor to
    /// Pages then, and on screen some of these letters were lost.
    var underWay: [String] = []

    init(_ input: FakeInput, fastInsert: Bool) {
        self.input = input
        hold.frontmost = { getpid() }
        hold.keyboardApp = { getpid() }
        hold.allowedFront = nil // any: a real app switch on this Mac must not change the test
        hold.beep = {}
        host.keys = pages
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
                pasteboard.clearContents()
                pasteboard.setData(Data(), forType: pagesType)
                pasteboard.setData(picture ?? Data(), forType: NSPasteboard.PasteboardType("com.apple.iWork.TSPData.12"))
            }
        }
        input.onPost = { [unowned self] in press($0) } // the held keys, typed again
        editor.showWindow(nil)
    }

    var equation: Equation { editor.equationView.state.equation }

    func press(_ event: CGEvent) {
        for tap in input.taps.reversed() where tap.isUp {
            if !tap.passes(event.type, event) { return }
        }
        if event.type == .keyDown { queue.append(event) }
    }

    func press(_ code: Int, _ text: String, _ flags: CGEventFlags = []) throws {
        for down in [true, false] {
            let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState),
                                         virtualKey: CGKeyCode(code), keyDown: down))
            e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
            e.flags = flags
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

    private func type(_ s: String) {
        if editor.isOpen {
            editor.equationView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
        } else {
            typedIntoPages += s
        }
    }

    func end() {
        if editor.isOpen { editor.closeWithoutCommit() }
        pasteboard.releaseGlobally()
    }
}

/// Runs `body` with a new `FakeKeyboard`.
@MainActor
private func withKeyboard(fastInsert: Bool, _ body: @MainActor (FakeKeyboard) async throws -> Void) async throws {
    let input = FakeInput()
    try await LiveSystem.$testInput.withValue(input) {
        let k = FakeKeyboard(input, fastInsert: fastInsert)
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
