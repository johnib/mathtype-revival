// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import MathCore
import Testing
@testable import EditorUI
@testable import PagesBridge

// #537: Cmd+E and at once Cmd+T, N: the editor got Cmd+T, A. The hold typed the N again as text with the key code 0,
// and the editor finds the second key of a shortcut by its key.

/// Where the held keys go.
enum HeldFor: CaseIterable, Sendable {
    /// The hold of the open: to the app with the keyboard, which is our editor.
    case editorAfterTheOpen
    /// The same, but Pages has the keyboard (Cmd+E with no new editor).
    case pages
    /// The hold of an Update.
    case editorAfterAnUpdate
}

@MainActor
private func press(_ code: Int, _ text: String, _ flags: CGEventFlags = []) throws -> CGEvent {
    let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(code), keyDown: true))
    e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
    e.flags = flags
    return e
}

/// The key downs that come out of a hold that got `keys`.
@MainActor
private func held(_ keys: [CGEvent], for target: HeldFor, on layout: KeyLayout, tapKnowsTheTarget: Bool = true) throws -> [CGEvent] {
    let input = FakeInput(), pages: pid_t = 42
    return try LiveSystem.$testInput.withValue(input) {
        try KeyLayout.$testLayout.withValue(layout) {
            let hold = target == .editorAfterAnUpdate ? KeyboardHold() : KeyboardHold.forOpen(isPages: { $0 == pages })
            hold.gap = 0
            hold.beep = {}
            hold.systemShortcuts = { [] }
            hold.frontmost = { getpid() }
            let app = target == .pages ? pages : getpid()
            hold.keyboardApp = { app }
            hold.editorHasKeyboard = { target != .pages }
            input.onPost = { e in
                if tapKnowsTheTarget { e.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(app)) }
                _ = input.taps.last.map { $0.passes(e.type, e) }
            }
            hold.hold()
            hold.setAllowedTargets([getpid(), pages])
            let tap = try #require(input.taps.first)
            for e in keys { #expect(!tap.passes(.keyDown, e)) }
            hold.release(toEditor: target == .editorAfterAnUpdate)
            return input.posted.map(\.event).filter { $0.type == .keyDown }
        }
    }
}

/// What the editor does with the keys.
@MainActor
private func results(_ events: [CGEvent], on layout: KeyLayout) throws -> [KeySequenceMatcher.Result] {
    var matcher = KeySequenceMatcher()
    return try KeyLayout.$testLayout.withValue(layout) {
        try events.map { matcher.feed(KeyInput(try #require(NSEvent(cgEvent: $0)))) }
    }
}

@MainActor
@Suite(.noVisibleWindows, .noRealTime) struct HeldShortcutTests {

@Test(arguments: ["US", "Hebrew-PC", "Russian", "Dvorak", "French"], [HeldFor.editorAfterTheOpen, .editorAfterAnUpdate])
func theSecondKeyOfAShortcutIsStillThatKey(_ name: String, _ target: HeldFor) throws {
    let layout = try #require(MacLayouts.all[name])
    func key(_ us: Int, _ flags: CGEventFlags = []) throws -> CGEvent {
        let code = layout.commandKey(UInt16(us)), k = try #require(layout.keys[code])
        return try press(Int(code), flags.contains(.maskShift) ? k.shift : k.plain, flags)
    }
    for (keys, command) in [
        ([try key(kVK_ANSI_T, .maskCommand), try key(kVK_ANSI_N)], EditorCommand.nthRoot),
        ([try key(kVK_ANSI_G, .maskCommand), try key(kVK_ANSI_D)], .greekCharacter("\u{3B4}")),
        ([try key(kVK_ANSI_G, .maskCommand), try key(kVK_ANSI_D, .maskShift)], .greekCharacter("\u{394}")),
    ] {
        for tapKnowsTheTarget in [true, false] {
            let out = try held(keys, for: target, on: layout, tapKnowsTheTarget: tapKnowsTheTarget)
            #expect(try results(out, on: layout) == [.pending, .command(command)], "\(name) \(command)")
        }
    }
}

/// The text is exact, whatever makes it: a key with Shift, Option or Caps Lock, a dead key and its letter, or a
/// program with another key code.
@Test(arguments: [HeldFor.editorAfterTheOpen, .editorAfterAnUpdate])
func theTextInTheEditorStaysExact(_ target: HeldFor) throws {
    let us = try #require(MacLayouts.all["US"])
    let keys = [
        try press(kVK_ANSI_X, "x"), try press(kVK_ANSI_X, "X", .maskShift), try press(kVK_ANSI_X, "X", .maskAlphaShift),
        try press(kVK_ANSI_A, "\u{E5}", .maskAlternate), try press(kVK_ANSI_7, "7"),
        try press(kVK_ANSI_E, "", .maskAlternate), try press(kVK_ANSI_E, "e"), // é
        try press(kVK_ANSI_E, "", .maskAlternate), try press(kVK_ANSI_X, "x"), // the accent and x
        try press(0, "n"), try press(0, "\u{5D3}"), try press(kVK_ANSI_X, "yz"),
    ]
    let out = try held(keys, for: target, on: us)
    let host = PagesHost(app: .current)
    let editor = EditorWindowController(host: host)
    defer { editor.closeWithoutCommit() }
    for e in out {
        let event = try #require(NSEvent(cgEvent: e))
        KeyLayout.$testLayout.withValue(us) { editor.equationView.keyDown(with: event) }
    }
    let text = String(String.UnicodeScalarView(editor.equationView.state.equation.root.items.compactMap(\.char?.scalar)))
    #expect(text == "xXX\u{E5}7\u{E9}\u{B4}xn\u{5D3}yz")
}

/// To Pages a letter goes as ever: only its text, with no key and no modifiers.
@Test(arguments: [true, false])
func aHeldLetterForPagesIsOnlyItsText(_ tapKnowsTheTarget: Bool) throws {
    for name in ["US", "Hebrew-PC"] {
        let layout = try #require(MacLayouts.all[name]), x = try #require(layout.keys[UInt16(kVK_ANSI_X)])
        let out = try held([try press(kVK_ANSI_X, x.plain), try press(kVK_ANSI_X, x.shift, .maskShift), try press(kVK_LeftArrow, "\u{F702}")],
                           for: .pages, on: layout, tapKnowsTheTarget: tapKnowsTheTarget)
        #expect(out.map { Int($0.getIntegerValueField(.keyboardEventKeycode)) } == [0, 0, kVK_LeftArrow])
        #expect(out.prefix(2).map { PagesKeys.ownString(of: $0) } == [x.plain, x.shift])
        #expect(out.prefix(2).allSatisfy { $0.flags.isEmpty })
    }
}
}
