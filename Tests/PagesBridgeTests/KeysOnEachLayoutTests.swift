// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import Testing
@testable import EditorUI
@testable import PagesBridge

// #530: with a Hebrew keyboard on, Pages did not know the Control+F of the app, and every insert stopped.
// #529: on Dvorak it got Cmd+J and Cmd+K for Cmd+C and Cmd+V, and the hot key Cmd+E was the key of the period.

/// The keys of an insert, and those of the equation dialog of Pages.
@MainActor private let sentKeys: [KeySender.Key] = [KeySender.Key.left, .right, .shiftLeft, .shiftRight].map(\.inTextOrder)
    + [.left, .right, .shiftLeft, .shiftRight, .backspace, .copy, .paste,
       KeySender.Key(kVK_ANSI_A, .maskCommand), PagesEquationDialog.openKey]

/// Each key that the app sends, on each layout of macOS: from the event that goes out, Pages finds its command.
@MainActor
@Test func pagesKnowsEachKeyOfTheAppOnEveryLayout() throws {
    #expect(MacLayouts.all.count > 100)
    for (name, layout) in MacLayouts.all {
        for key in sentKeys {
            let input = FakeInput()
            try LiveSystem.$testInput.withValue(input) {
                try KeyLayout.$testLayout.withValue(layout) { try KeySender(gap: 0).posting(to: 42).send(key) }
            }
            let events = input.posted.map(\.event)
            #expect(events.prefix(2).map(\.type) == [.keyDown, .keyUp])
            #expect(input.posted.allSatisfy { $0.pid == 42 && OwnEvents.isOurs($0.event) })
            // After a string of its own: the key for the menus, which is not one that Pages knows.
            #expect(events.count == (PagesKeys.ownString(of: events[0]) == nil ? 2 : 4), "\(name) \(key)")
            #expect(events.dropFirst(2).allSatisfy { PagesKeys.command(of: $0, on: layout) == nil })
            for event in events.prefix(2) {
                #expect(PagesKeys.command(of: event, on: layout) == key, "\(name) \(key)")
            }
        }
    }
}

/// Pages shows its new selection about 1 s later after an event with a string of its own (measured). So an event has
/// one only where no key of the layout types the character: on U.S. all of them go out as before.
@MainActor
@Test func anEventHasAStringOnlyWhereTheLayoutHasNotTheLetter() throws {
    for (name, layout) in MacLayouts.all {
        for key in sentKeys {
            let letter = KeyLayout.us.keys[key.code].map { key.flags.contains(.maskShift) ? $0.shift : $0.plain }
            let hasIt = layout.keys.values.contains { (key.flags.contains(.maskShift) ? $0.shift : $0.plain) == letter }
            let needsOne = key.flags.contains(.maskControl) && !hasIt
            let events = try KeyLayout.$testLayout.withValue(layout) { try KeySender.events(for: key) }
            #expect(events.allSatisfy { (PagesKeys.ownString(of: $0) != nil) == needsOne }, "\(name) \(key)")
            if ["US", "ABC", "British", "French", "German", "Dvorak", "DVORAK-QWERTYCMD", "Colemak", "Turkish"].contains(name) { #expect(!needsOne) }
        }
    }
}

/// The key for the menus moves, selects, deletes and types nothing, on any layout: the key bindings of macOS have no
/// command for it. It is an F key (KANA has a space there).
@MainActor
@Test func theKeyForTheMenusDoesNothing() throws {
    let url = URL(filePath: "/System/Library/Frameworks/AppKit.framework/Resources/StandardKeyBinding.dict")
    let commands = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    #expect(commands["^f"] as? String == "moveForward:")
    func does(_ key: String) -> String? { commands[key].map { "\($0)" }.flatMap { $0 == "noop:" ? nil : $0 } }
    let key = KeySender.Key.forTheMenus, f18 = String(UnicodeScalar(NSF18FunctionKey)!)
    #expect(does("^" + f18) == nil && does(f18) == nil)
    for (name, layout) in MacLayouts.all {
        let typed = HeldKey.translate(key.code, flags: [], layout: try #require(layout.data)) ?? ""
        #expect(does("^" + typed) == nil, "\(name)")
        #expect(!HeldKey.isPrintable(typed) || typed == " " && name == "KANA", "\(name) \(typed)")
        let events = try KeyLayout.$testLayout.withValue(layout) { try KeySender.events(for: key) }
        #expect(events.map(\.type) == [.keyDown, .keyUp])
        #expect(events.allSatisfy { PagesKeys.ownString(of: $0) == nil && $0.flags == .maskControl }, "\(name)")
    }
}

/// It comes directly after an event with a string, and only there. It is for Pages only, and the hold of the user's
/// keys knows it as ours.
@MainActor
@Test(arguments: ["US", "Hebrew-PC", "Hebrew", "Russian"])
func theKeyForTheMenusComesAfterAStringOnly(_ name: String) throws {
    let layout = try #require(MacLayouts.all[name]), input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        try KeyLayout.$testLayout.withValue(layout) {
            let hold = KeyboardHold()
            hold.hold()
            defer { hold.releaseWithoutTyping() }
            var strings: [String] = []
            for key in sentKeys {
                let before = input.posted.count
                try KeySender(gap: 0).posting(to: 42).send(key)
                let new = input.posted.dropFirst(before).map(\.event)
                let codes = new.map { Int($0.getIntegerValueField(.keyboardEventKeycode)) }
                if let own = PagesKeys.ownString(of: new[0]) {
                    strings.append(own)
                    #expect(codes == [Int(key.code), Int(key.code), kVK_F18, kVK_F18])
                    #expect(new.map(\.type) == [.keyDown, .keyUp, .keyDown, .keyUp])
                } else {
                    #expect(codes == [Int(key.code), Int(key.code)])
                }
            }
            #expect(strings == (name == "US" ? [] : name == "Hebrew-PC" ? ["b", "f"] : ["b", "f", "B", "F"]))
            #expect(input.posted.allSatisfy { $0.pid == 42 && input.taps[0].passes($0.event.type, $0.event) })
            #expect(hold.kept.isEmpty)
        }
    }
}

/// The fake Pages sees what a program has set on an event, and not the string that macOS puts in, which is
/// of the layout of this Mac.
@MainActor
@Test func theFakePagesReadsTheCharactersOfTheEvent() throws {
    func event(_ code: Int, _ flags: CGEventFlags, _ text: String? = nil) throws -> CGEvent {
        let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(code), keyDown: true))
        e.flags = flags
        if let text { e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16)) }
        return e
    }
    let us = KeyLayout.us, hebrew = try #require(MacLayouts.all["Hebrew-PC"]), f = kVK_ANSI_F
    #expect(PagesKeys.ownString(of: try event(f, .maskControl)) == nil)
    #expect(PagesKeys.ownString(of: try event(f, .maskControl, "f")) == "f")
    #expect(PagesKeys.command(of: try event(f, .maskControl), on: us) == .right.inTextOrder)
    #expect(PagesKeys.command(of: try event(f, .maskControl), on: hebrew) == nil, "it types a Hebrew letter")
    #expect(PagesKeys.command(of: try event(f, [.maskControl, .maskShift]), on: hebrew) == .shiftRight.inTextOrder,
            "with Shift it types F")
    // The case and not the Shift flag: a wrong one selects the user's text, or loses the selection.
    #expect(PagesKeys.command(of: try event(f, [.maskControl, .maskShift], "f"), on: hebrew) == .right.inTextOrder)
    #expect(PagesKeys.command(of: try event(f, .maskControl, "F"), on: hebrew) == .shiftRight.inTextOrder)
    #expect(PagesKeys.command(of: try event(f, .maskControl, "\u{6}"), on: us) == nil, "the control character")
    #expect(PagesKeys.command(of: try event(kVK_ANSI_C, .maskCommand), on: hebrew) == .copy)
    #expect(PagesKeys.command(of: try event(kVK_ANSI_C, .maskCommand, "c"), on: hebrew) == nil, "a menu does not take it")
}

/// A key as macOS gives it to the tap; `text`: what it types.
@MainActor
private func press(_ code: UInt16, _ text: String, _ flags: CGEventFlags = [], down: Bool = true) throws -> CGEvent {
    let e = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: code, keyDown: down))
    e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
    e.flags = flags
    return e
}

/// With U.S. and with the layouts that have no Latin letters, the same keys as ever go out.
@MainActor
@Test(arguments: ["US", "ABC", "Hebrew", "Hebrew-PC", "Hebrew-QWERTY", "Russian", "Greek", "Arabic"])
func theKeyCodesStayWithoutAMovedLetter(_ name: String) throws {
    let layout = try #require(MacLayouts.all[name])
    try KeyLayout.$testLayout.withValue(layout) {
        for key in sentKeys {
            let events = try KeySender.events(for: key)
            #expect(events.allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == Int64(key.code) })
        }
        for code in [kVK_ANSI_E, kVK_ANSI_S, kVK_ANSI_W, kVK_ANSI_Q] { #expect(KeyLayout.current.commandKey(UInt16(code)) == UInt16(code)) }
    }
}

// MARK: The hot key and the tap

/// The hot key is on the key that types e with Cmd, and the tap knows the same key for it. So for Cmd+S, Cmd+W
/// and Cmd+Q.
@MainActor
@Test func theHotKeyAndTheTapUseTheSameKeysOnEveryLayout() throws {
    for (name, layout) in MacLayouts.all {
        let input = FakeInput()
        try LiveSystem.$testInput.withValue(input) {
            try KeyLayout.$testLayout.withValue(layout) {
                let hotKey = HotKey(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(cmdKey)) {}
                try hotKey.register()
                defer { hotKey.unregister() }
                let code = UInt16(input.hotKeyLog[0])
                if code != kVK_ANSI_E || layout.keys.values.contains(where: { $0.command == "e" }) {
                    #expect(layout.keys[code]!.command == "e", "\(name)")
                }
                for (other, key) in layout.keys {
                    let e = try press(other, key.plain, .maskCommand)
                    #expect(KeyboardHold.isHotKey(e) == (other == code), "\(name) \(other)")
                    if ["s", "w"].contains(key.command) { #expect(KeyboardHold.isCommitKey(e), "\(name) \(key.command)") }
                    let isQuit = HeldKey(e).isSystemShortcut([])
                    if key.command == "q" { #expect(isQuit, "\(name) Quit") }
                    if ["a", "c", "v", "x", "z"].contains(key.command) { #expect(!isQuit, "\(name) \(key.command)") }
                }
                #expect(KeyboardHold().decide(.keyUp, try press(code, "e", down: false)) == .pass)
            }
        }
    }
}

/// Lets the other tasks run until `done`, for a limited number of turns. The last ones take some time: a task can
/// wait for a thread of its own.
@MainActor
private func turns(until done: @MainActor () -> Bool) async {
    for n in 0..<1_000 where !done() {
        if n < 900 { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(10)) }
    }
}

@MainActor
private func withGate(_ input: FakeInput, commitIsOver: @escaping @MainActor () async -> Void = {},
                      _ body: @MainActor (AppGatedHotKey, _ presses: @MainActor () -> Int) async throws -> Void) async throws {
    try await LiveSystem.$testInput.withValue(input) {
        var presses = 0
        let gate = AppGatedHotKey(hotKey: HotKey(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(cmdKey)) { presses += 1 },
                                  bundleIDs: ["pages"])
        gate.commitIsOver = commitIsOver
        defer { gate.hotKey.unregister() }
        try await body(gate) { presses }
    }
}

/// A change of the layout with Pages in front: the new key is ours before the old one goes, so there is always one.
@MainActor
@Test func theHotKeyFollowsAChangeOfTheLayout() async throws {
    let dvorak = try #require(MacLayouts.all["Dvorak"]), hebrew = try #require(MacLayouts.all["Hebrew"])
    let input = FakeInput(), e = kVK_ANSI_E, d = kVK_ANSI_D // Dvorak types e with the D key
    try await withGate(input) { gate, _ in
        var updates: [Bool] = []
        gate.onUpdate = { updates.append($0) }
        gate.update(frontmost: "pages")
        await KeyLayout.$testLayout.withValue(dvorak) {
            gate.layoutChanged()
            #expect(input.hotKeyLog == [e, d])
            await turns { input.hotKeyLog.count == 3 }
            #expect(input.hotKeyLog == [e, d, -e])
            #expect(updates == [true, true], "the hold reads the new layout")
        }
        KeyLayout.$testLayout.withValue(hebrew) { gate.layoutChanged() }
        await turns { input.hotKeyLog.count == 5 }
        #expect(input.hotKeyLog == [e, d, -e, e, -d])
        gate.layoutChanged() // U.S.: the same key, nothing is taken off or put on
        await turns { false }
        #expect(input.hotKeyLog == [e, d, -e, e, -d])
        // With another app in front the key is not ours, and the next time it comes on the right one.
        gate.update(frontmost: "other")
        KeyLayout.$testLayout.withValue(dvorak) {
            gate.layoutChanged()
            #expect(input.hotKeyLog == [e, d, -e, e, -d, -e])
            gate.update(frontmost: "pages")
            #expect(input.hotKeyLog == [e, d, -e, e, -d, -e, d])
        }
    }
}

/// A commit runs: the old key stays until its end, also when the layout changes again. A press that macOS has
/// taken for the old key before still opens the editor.
@MainActor
@Test func theOldHotKeyStaysUntilTheCommitIsOver() async throws {
    let dvorak = try #require(MacLayouts.all["Dvorak"])
    let input = FakeInput(), e = kVK_ANSI_E, d = kVK_ANSI_D
    let (commit, end) = AsyncStream<Void>.makeStream()
    let over = Task { for await _ in commit {} }
    var waits = 0
    try await withGate(input, commitIsOver: { waits += 1; await over.value }) { gate, presses in
        gate.update(frontmost: "pages")
        let id = HotKeyCenter.shared.nextID
        await KeyLayout.$testLayout.withValue(dvorak) {
            gate.layoutChanged()
            await turns { waits == 1 }
            #expect(input.hotKeyLog == [e, d])
            #expect(KeyboardHold.isHotKey(try! press(UInt16(d), "e", .maskCommand)))
            #expect(!KeyboardHold.isHotKey(try! press(UInt16(e), ".", .maskCommand)), "Cmd+. is held like any other key")
        }
        gate.layoutChanged() // back to U.S.
        await turns { waits == 2 }
        #expect(input.hotKeyLog == [e, d], "the key is still ours")
        HotKeyCenter.shared.handlers[id]?()
        #expect(presses() == 1)
        end.finish()
        await turns { input.hotKeyLog.count == 3 }
        #expect(input.hotKeyLog == [e, d, -d])
    }
}

/// Another app has the key of the new layout: the app says so, and does not keep a key that is another shortcut now.
@MainActor
@Test func aNewHotKeyThatIsTakenIsSaid() async throws {
    let dvorak = try #require(MacLayouts.all["Dvorak"])
    let input = FakeInput(), e = kVK_ANSI_E
    input.takenHotKey = UInt32(kVK_ANSI_D)
    try await withGate(input) { gate, _ in
        var errors = 0, updates: [Bool] = []
        gate.onError = { _ in errors += 1 }
        gate.onUpdate = { updates.append($0) }
        gate.update(frontmost: "pages")
        KeyLayout.$testLayout.withValue(dvorak) { gate.layoutChanged() }
        #expect(errors == 1)
        #expect(input.hotKeyLog == [e, -e])
        gate.layoutChanged() // U.S. again
        #expect(input.hotKeyLog == [e, -e, e])
        #expect(gate.lastError == nil)
        #expect(updates == [true, false, true])
    }
}

// MARK: The keys that the hold types again

/// Each key of a layout, with Shift and with Option: it comes out of the hold with the character that it types
/// there. Dead keys, and other keys that change the next one, have tests of their own.
@MainActor
@Test(arguments: ["US", "ABC", "Hebrew", "Hebrew-PC", "Hebrew-QWERTY", "Russian", "Greek", "Arabic", "Dvorak", "DVORAK-QWERTYCMD",
                  "Dvorak-Left", "Colemak", "French", "German", "Turkish", "Czech", "Vietnamese", "Thai", "Devanagari"])
func aHeldKeyKeepsItsCharacterOnTheLayout(_ name: String) throws {
    let layout = try #require(MacLayouts.all[name]), data = try #require(layout.data), input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        try KeyLayout.$testLayout.withValue(layout) {
            let hold = KeyboardHold()
            hold.gap = 0
            hold.frontmost = { getpid() }
            hold.keyboardApp = { getpid() }
            hold.hold()
            let tap = try #require(input.taps.first)
            var typed: [String] = []
            for (code, key) in layout.keys.sorted(by: { $0.key < $1.key }) {
                let states: [(String, CGEventFlags)] = [(key.plain, []), (key.shift, .maskShift), (key.option, .maskAlternate),
                                                        (key.optionShift, [.maskAlternate, .maskShift])]
                for (text, flags) in states where HeldKey.isPrintable(text) {
                    var state: UInt32 = 0
                    _ = HeldKey.translate(code, flags: flags, layout: data, deadKeys: true, state: &state)
                    guard state == 0 else { continue }
                    #expect(!tap.passes(.keyDown, try press(code, text, flags)))
                    typed.append(text)
                }
            }
            hold.release()
            #expect(typed.count > 80)
            #expect(input.posted.filter { $0.event.type == .keyDown }.map { PagesKeys.characters(of: $0.event) } == typed)
        }
    }
}

/// A shortcut that is held for the editor is the same one there: its key, with no string, so a menu finds it. A
/// Quit is not typed again. On French the app took Cmd+A for a Quit, and Cmd+Q went out.
@MainActor
@Test(arguments: ["US", "Hebrew", "Hebrew-PC", "Russian", "Dvorak", "DVORAK-QWERTYCMD", "Colemak", "French", "German", "Turkish"])
func aHeldShortcutStaysTheSameForTheEditor(_ name: String) throws {
    let layout = try #require(MacLayouts.all[name]), input = FakeInput()
    try LiveSystem.$testInput.withValue(input) {
        try KeyLayout.$testLayout.withValue(layout) {
            let hold = KeyboardHold()
            hold.gap = 0
            hold.beep = {}
            hold.frontmost = { getpid() }
            hold.editorHasKeyboard = { true }
            hold.systemShortcuts = { [] }
            hold.hold()
            for letter in ["a", "q", "s", "z"] {
                let key = try #require(layout.keys.first { $0.value.command == letter })
                #expect(!input.taps[0].passes(.keyDown, try press(key.key, key.value.plain, .maskCommand)))
            }
            hold.release(toEditor: true)
            let downs = input.posted.map(\.event).filter { $0.type == .keyDown }
            #expect(downs.map { PagesKeys.characters(of: $0) } == ["a", "s", "z"])
            #expect(downs.allSatisfy { PagesKeys.ownString(of: $0) == nil && $0.flags.contains(.maskCommand) })
        }
    }
}

/// A key press with no modifiers, as the keyboard makes it. Its string `text` is of the modifiers that the session
/// has, not of its own, and after a Cmd+W that can still be Cmd. Seen on screen with Hebrew - PC: the first letter
/// after Cmd+W came out as "a", not as the Hebrew letter.
@MainActor
private func pressOfTheKeyboard(_ code: UInt16, _ text: String) throws -> CGEvent {
    let e = try press(code, text)
    e.setIntegerValueField(.eventSourceUnixProcessID, value: 0) // no program sent it
    return e
}

@MainActor
@Test(arguments: ["Hebrew", "Hebrew-PC", "Hebrew-QWERTY", "Russian", "Greek", "Arabic", "DVORAK-QWERTYCMD"])
func aHeldLetterIsNotTheOneThatTheKeyHasWithCmd(_ name: String) throws {
    let layout = try #require(MacLayouts.all[name]), data = try #require(layout.data)
    var checked = 0
    for (code, key) in layout.keys where HeldKey.isPrintable(key.plain) && ![key.plain, key.shift].contains(key.command) {
        var dead: UInt32 = 0
        if HeldKey.translate(code, flags: [], layout: data, deadKeys: true, state: &dead) == "" { continue }
        checked += 1
        let hold = KeyboardHold()
        hold.use(layout: data)
        hold.take(try pressOfTheKeyboard(code, key.command))
        #expect(hold.kept.map(\.text) == [key.plain], "\(name) \(code) \(key.command)")
    }
    #expect(checked > 20)
}

/// The same letters from a program (a text expander: any key code, mostly 0, and a string that it has set) stay
/// what they are, also when the key has that character with Cmd or with Shift.
@MainActor
@Test(arguments: ["US", "Hebrew-PC", "Russian", "Dvorak"])
func theTextOfAProgramStaysExact(_ name: String) throws {
    let hold = KeyboardHold()
    hold.use(layout: try #require(MacLayouts.all[name]?.data))
    let texts = ["a", "A", "\u{E5}", "\u{5E9}", "b", "Dear Sir,"]
    for text in texts { hold.take(try press(0, text)) }
    #expect(hold.kept.map(\.text) == texts)
}
