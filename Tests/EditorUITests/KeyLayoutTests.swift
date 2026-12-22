// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import Testing
import MathCore
@testable import EditorUI

// #501: the shortcuts on the keyboard layouts of macOS. The layouts are read from macOS; no test
// chooses one, so the layout of the user stays as it is.

@MainActor
enum Layouts {
    /// Every keyboard layout that macOS has, by its name.
    static let all: [String: KeyLayout] = {
        let filter = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource] as CFDictionary
        let list = TISCreateInputSourceList(filter, true).takeRetainedValue() as! [TISInputSource]
        var out: [String: KeyLayout] = [:]
        for source in list {
            guard let data = KeyLayout.data(of: source),
                  let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { continue }
            let name = Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String
            out[name.replacingOccurrences(of: "com.apple.keylayout.", with: "")] = KeyLayout(data: data)
        }
        return out
    }()

    static func named(_ name: String) throws -> KeyLayout { try #require(all[name], "macOS has no layout \(name)") }

    nonisolated static let checked = [
        "US", "ABC", "Hebrew", "Hebrew-PC", "Hebrew-QWERTY", "Russian", "RussianWin", "Greek", "Dvorak",
        "DVORAK-QWERTYCMD", "Colemak", "German", "French", "ABC-AZERTY", "Spanish", "Spanish-ISO",
        "SwissGerman", "Italian", "Italian-Pro", "Portuguese", "Swedish", "Swedish-Pro", "Norwegian", "Danish", "Turkish",
        "Turkish-QWERTY", "British", "Brazilian",
    ]
    /// These have a character of a shortcut only on Option and a letter that the menu uses.
    nonisolated static let others = ["Croatian-PC", "Latvian", "Hungarian", "Czech", "Slovak", "Polish", "Dvorak-Left", "Arabic", "Ukrainian"]

    /// A press of a key as macOS sends it on `layout`.
    static func press(_ code: UInt16, _ m: KeyStroke.Modifiers = [], on layout: KeyLayout) -> KeyInput {
        let k = layout.keys[code]!
        let shift = m.contains(.shift)
        let typed = m.contains(.control) ? k.control
            : m.contains(.command) ? (shift ? k.commandShift : k.command)
            : m.contains(.option) ? (shift ? k.optionShift : k.option) : (shift ? k.shift : k.plain)
        return KeyInput(keyCode: code, modifiers: m, characters: typed,
                        charactersIgnoringModifiers: shift ? k.shift : k.plain, layout: layout)
    }

    /// The same as an event, for the editor.
    static func event(_ code: UInt16, _ m: KeyStroke.Modifiers = [], on layout: KeyLayout) -> NSEvent {
        let i = press(code, m, on: layout)
        return Keys.event(code: code, m, chars: i.characters, ignoring: i.charactersIgnoringModifiers)
    }

    /// The press with which a person gives `stroke` on `layout`: the key with that letter, or the keys
    /// that type that character. Nil: the layout cannot type it.
    static func input(for stroke: KeyStroke, on layout: KeyLayout) -> KeyInput? {
        let m = stroke.modifiers
        switch stroke.key {
        case .code(let code):
            guard let letter = KeyCodes.letter(for: code) else {
                return layout.keys[code] == nil
                    ? KeyInput(keyCode: code, modifiers: m, characters: "", charactersIgnoringModifiers: "", layout: layout)
                    : press(code, m, on: layout)
            }
            let l = String(letter)
            let control = String(UnicodeScalar(letter.asciiValue! - 96))
            let key = layout.keys.sorted { $0.key < $1.key }.first { _, k in
                if m.contains(.command) { return k.command == l }
                if m.contains(.control) { return k.control == control }
                return layout.typesLatinLetters ? k.plain == l : k.command == l
            }
            return key.map { press($0.key, m, on: layout) }
        case .character(let c):
            // With no Shift if possible; Option last.
            let states: [(KeyStroke.Modifiers, (KeyLayout.Key) -> String)] = layout.typesLatinLetters
                ? [([], m.contains(.command) ? \.command : \.plain), (.shift, m.contains(.command) && layout.keys[1]!.command != layout.keys[1]!.plain ? \.commandShift : \.shift),
                   (.option, \.option), ([.option, .shift], \.optionShift)]
                : [([], \.command), (.shift, \.commandShift)]
            for (extra, text) in states {
                if let key = layout.keys.sorted(by: { $0.key < $1.key }).first(where: { text($0.value) == c }) {
                    return press(key.key, m.union(extra), on: layout)
                }
            }
            return nil
        }
    }
}

@MainActor
@Suite(.noVisibleWindows, .ownDefaults) struct KeyLayoutTests {
    typealias Result = KeySequenceMatcher.Result

    /// One table for all: to make it takes longer than a key.
    private static let matcher = KeySequenceMatcher()

    private func run(_ inputs: [KeyInput]) -> [Result] {
        var m = Self.matcher
        return inputs.map { m.feed($0) }
    }

    /// Every shortcut of the table (the user guide lists a part of it), on each layout.
    @Test(arguments: Layouts.checked) func everyShortcutWorksOnTheLayout(_ name: String) throws {
        let layout = try Layouts.named(name)
        var missing: [String] = []
        // ⌘K, ⌥~: where ~ needs Option, Option cannot also mean "∼". The next test finds its key.
        for b in KeyBindingTable.standard.bindings where !b.sequence.contains(.char("~", .option)) {
            let inputs = b.sequence.compactMap { Layouts.input(for: $0, on: layout) }
            guard inputs.count == b.sequence.count else {
                missing.append(PaletteShortcuts.format(b.sequence))
                continue
            }
            let got = run(inputs)
            #expect(got.last == .command(b.command), "\(name) \(PaletteShortcuts.format(b.sequence)): keys \(inputs.map(\.keyCode))")
            #expect(got.dropLast().allSatisfy { $0 == .pending })
        }
        #expect(missing.isEmpty, "\(name) cannot type \(missing)")
    }

    /// #513: each shortcut has a key, whatever it is.
    @Test(arguments: Layouts.checked + Layouts.others) func everyShortcutHasAKeyOnTheLayout(_ name: String) throws {
        let layout = try Layouts.named(name)
        let table = KeyBindingTable.standard
        let states: [KeyStroke.Modifiers] = (0..<16).map { KeyStroke.Modifiers(rawValue: $0) }
        let presses = layout.keys.keys.flatMap { code in states.map { Layouts.press(code, $0, on: layout) } }
        var commands = Set<EditorCommand>()
        var prefixes: [KeyStroke: KeySequenceMatcher] = [:]
        for p in presses {
            var m = Self.matcher
            switch m.feed(p) {
            case .command(let c): commands.insert(c)
            case .pending where m.pendingPrefix != table.greekPrefix && table.oneShots[m.pendingPrefix!] == nil:
                prefixes[m.pendingPrefix!] = m
            default: break
            }
        }
        for start in prefixes.values {
            for p in presses where !p.modifiers.contains(.command) {
                var m = start
                if case .command(let c) = m.feed(p) { commands.insert(c) }
            }
        }
        for b in table.bindings where b.sequence.allSatisfy({ s in if case .code(let c) = s.key { layout.keys[c] != nil } else { true } }) {
            #expect(commands.contains(b.command), "\(name) has no key for \(PaletteShortcuts.format(b.sequence))")
        }
    }

    /// Cmd+G then each letter, and the one-character styles (Cmd+B, Cmd+U, Option+Cmd+U).
    @Test(arguments: Layouts.checked) func greekLettersAndOneCharacterStylesWorkOnTheLayout(_ name: String) throws {
        let layout = try Layouts.named(name)
        let table = KeyBindingTable.standard
        for (latin, greek) in GreekKeyMap.map {
            let stroke = KeyStroke.letter(Character(latin.lowercased()), latin.isUppercase ? .shift : [])
            let keys = [table.greekPrefix, stroke].compactMap { Layouts.input(for: $0, on: layout) }
            #expect(run(keys) == [.pending, .command(.greekCharacter(greek))], "\(name) ⌘G \(latin)")
        }
        for (stroke, style) in table.oneShots {
            // The character that the key types, so a Hebrew letter on a Hebrew layout.
            let keys = [try #require(Layouts.input(for: stroke, on: layout)), Layouts.press(0, on: layout)]
            #expect(run(keys) == [.pending, .command(.styledCharacter(Character(layout.keys[0]!.plain), style))], "\(name) \(stroke)")
        }
    }

    /// The items of the menu bar with a key: (title, letter or character, modifiers). Not Style and Size:
    /// their keys are shortcuts of the editor too, for the same commands.
    private var menuItems: [(title: String, key: String, modifiers: KeyStroke.Modifiers)] {
        func items(_ m: NSMenu) -> [NSMenuItem] { m.items.flatMap { [$0] + ($0.submenu.map(items) ?? []) } }
        return MainMenu.make().items.filter { !["Style", "Size"].contains($0.title) }.compactMap(\.submenu).flatMap(items)
            .filter { !$0.keyEquivalent.isEmpty }
            .map { ($0.title, $0.keyEquivalent, KeyStroke.Modifiers($0.keyEquivalentModifierMask)) }
    }

    /// The editor never takes the key of a menu command, on any layout of macOS, also not in the middle
    /// of a two-key shortcut for the commands that each app has.
    @Test func theEditorLeavesTheMenuKeysOnEveryLayout() {
        let items = menuItems
        for key in ["q", "w", "s", "x", "c", "v", "z", "y", "a", "h", "m"] {
            #expect(items.contains { $0.key == key && $0.modifiers == .command }, "⌘\(key) is in the menu")
        }
        #expect(Layouts.all.count > 100)
        for (name, layout) in Layouts.all {
            for (code, k) in layout.keys {
                for item in items + [("Settings", ",", .command)] where k.command.lowercased() == item.key {
                    let press = Layouts.press(code, item.modifiers, on: layout)
                    #expect(run([press]) == [.unmatched], "\(name) key \(code) \(item.modifiers.symbols)\(item.key) \(item.title)")
                    if press.isMenuCommand, let prefix = Layouts.input(for: KeyBindingTable.templatePrefix, on: layout) {
                        #expect(run([prefix, press, press]) == [.pending, .unmatched, .unmatched], "\(name) ⌘T, ⌘\(item.key)")
                    }
                }
            }
        }
    }

    // The same rules with keys that a person can check.

    @Test(arguments: ["Hebrew", "Hebrew-PC", "Hebrew-QWERTY"]) func hebrew(_ name: String) throws {
        let l = try Layouts.named(name)
        let q = UInt16(kVK_ANSI_Q), slash = UInt16(kVK_ANSI_Slash), bracket = UInt16(kVK_ANSI_LeftBracket)
        #expect(run([Layouts.press(q, .command, on: l)]) == [.unmatched], "Quit; the key types / in Hebrew")
        #expect(run([Layouts.press(slash, .command, on: l)]) == [.command(.diagonalFraction)])
        #expect(run([Layouts.press(bracket, .command, on: l)]) == [.command(.brackets)], "it types ] in Hebrew")
        #expect(run([Layouts.press(bracket, [.command, .shift], on: l)]) == [.command(.braces)])
        #expect(run([Layouts.press(UInt16(kVK_ANSI_Comma), [.command, .shift], on: l)]) == [.command(.smaller)])
        #expect(run([Layouts.press(UInt16(kVK_ANSI_T), .command, on: l), Layouts.press(UInt16(kVK_ANSI_N), on: l)])
                == [.pending, .command(.nthRoot)])
        #expect(run([Layouts.press(UInt16(kVK_ANSI_G), .command, on: l), Layouts.press(q, on: l)])
                == [.pending, .command(.greekCharacter("θ"))])
    }

    @Test func dvorak() throws {
        let l = try Layouts.named("Dvorak")
        // The keys at the places of U.S. S, X, C, V type o, q, j, k.
        #expect(run([Layouts.press(UInt16(kVK_ANSI_C), .command, on: l)]) == [.command(.subSuperscript)])
        #expect(run([Layouts.press(UInt16(kVK_ANSI_X), .command, on: l)]) == [.unmatched], "Quit")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_I), .command, on: l)]) == [.unmatched], "Copy")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_Y), .command, on: l)]) == [.command(.fraction)])
        // The key at the place of Q has no letter: no Greek letter.
        #expect(run([Layouts.press(UInt16(kVK_ANSI_U), .command, on: l), Layouts.press(UInt16(kVK_ANSI_Q), on: l)])
                == [.pending, .cancelled])
        // Dvorak - QWERTY ⌘: QWERTY with Cmd, Dvorak for the second key.
        let q = try Layouts.named("DVORAK-QWERTYCMD")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_F), .command, on: q)]) == [.command(.fraction)])
        #expect(run([Layouts.press(UInt16(kVK_ANSI_C), .command, on: q)]) == [.unmatched], "Copy")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_T), .command, on: q), Layouts.press(UInt16(kVK_ANSI_L), on: q)])
                == [.pending, .command(.nthRoot)], "the key types n")
    }

    @Test func germanAndFrench() throws {
        let de = try Layouts.named("German")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_Y), .command, on: de)]) == [.unmatched], "Undo: the key types z")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_7), [.command, .shift], on: de)]) == [.command(.diagonalFraction)])
        #expect(run([Layouts.press(UInt16(kVK_ANSI_5), [.command, .option], on: de)]) == [.command(.brackets)], "Option+5 types [")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_Grave), .command, on: de)]) == [.command(.smaller)], "< has a key of its own")
        let fr = try Layouts.named("French")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_Q), .command, on: fr)]) == [.unmatched], "Select All: the key types a")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_9), .command, on: fr)]) == [.command(.parentheses)], "the 9 key, with no Shift")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_T), .command, on: fr), Layouts.press(UInt16(kVK_ANSI_L), [.option, .shift], on: fr)])
                == [.pending, .command(.absoluteValue)])
        #expect(run([Layouts.press(UInt16(kVK_ANSI_M), .control, on: fr)]) == [.unmatched], "the key types a comma")
        #expect(run([Layouts.press(UInt16(kVK_ANSI_Semicolon), .control, on: fr)]) == [.pending], "⌃M")
    }

    /// In the editor window: Cmd+Q on a Hebrew layout goes on to the menu and changes nothing.
    @Test func hebrewCmdQGoesFromTheEquationToTheMenu() throws {
        let l = try Layouts.named("Hebrew")
        KeyLayout.$testLayout.withValue(l) {
            let v = EditorWindowController(settings: EditorSettings(defaults: testDefaults("hebrew"))).equationView
            v.window!.makeFirstResponder(v)
            #expect(!v.performKeyEquivalent(with: Layouts.event(UInt16(kVK_ANSI_Q), .command, on: l)))
            #expect(v.state.equation.root.items.isEmpty)
            #expect(v.performKeyEquivalent(with: Layouts.event(UInt16(kVK_ANSI_Slash), .command, on: l)))
            #expect(v.state.equation.root.items.first?.template?.kind == .diagonalFraction)
        }
    }

    /// #529: the key with a letter of the menus, for the keys that the app sends and for its hot key.
    @Test func theCommandKeyIsTheKeyWithThatLetter() throws {
        let c = UInt16(kVK_ANSI_C), v = UInt16(kVK_ANSI_V), e = UInt16(kVK_ANSI_E)
        func keys(_ name: String) throws -> [Int] { try [c, v, e].map { Int(try Layouts.named(name).commandKey($0)) } }
        #expect(try keys("US") == [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_E])
        #expect(try keys("Hebrew-PC") == [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_E])
        #expect(try keys("Dvorak") == [kVK_ANSI_I, kVK_ANSI_Period, kVK_ANSI_D])
        #expect(try keys("DVORAK-QWERTYCMD") == [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_E], "QWERTY with Cmd")
        #expect(try keys("Colemak") == [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_K])
        for (name, layout) in Layouts.all {
            for (letter, us) in KeyCodes.letters {
                let key = layout.commandKey(us), has = layout.keys.values.contains { $0.command.lowercased() == String(letter) }
                #expect(has ? layout.keys[key]!.command.lowercased() == String(letter) : key == us, "\(name) \(letter)")
            }
            for code in [KeyCodes.leftArrow, KeyCodes.f5, KeyCodes.returnKey] { #expect(layout.commandKey(code) == code) }
        }
    }

    /// The layout changes while the app runs. The hot key is on its new key before the event tap knows of it.
    @Test func aChangeOfTheLayoutIsSeen() throws {
        @MainActor final class Mac {
            var data: Data?
            var follower: LayoutFollower?
            var changes: [(now: UInt16?, tap: UInt16?)] = []
        }
        let mac = Mac()
        mac.data = try Layouts.named("US").data
        let e = UInt16(kVK_ANSI_E), d = UInt16(kVK_ANSI_D)
        let follower = LayoutFollower(read: { mac.data }, onChange: {
            mac.changes.append((mac.follower?.look().commandKey(e), mac.follower?.last?.commandKey(e)))
        })
        mac.follower = follower
        #expect(follower.last == nil)
        #expect(follower.look().commandKey(e) == e)
        #expect(mac.changes.isEmpty, "the first look is no change")
        mac.data = try Layouts.named("Dvorak").data
        #expect(follower.last?.commandKey(e) == e)
        #expect(follower.look().commandKey(e) == d)
        #expect(follower.last?.commandKey(e) == d)
        _ = follower.look()
        #expect(mac.changes.count == 1)
        #expect(mac.changes.first?.now == d && mac.changes.first?.tap == e)
        mac.data = nil // macOS has no layout data: as on a U.S. keyboard
        #expect(follower.look().commandKey(e) == e)
        #expect(follower.last?.commandKey(e) == e)
    }

    /// The table for U.S. in the code is the layout of macOS.
    @Test func theBuiltInTableIsTheUSLayout() throws {
        let us = try Layouts.named("US")
        for (code, k) in KeyLayout.us.keys {
            #expect([k.plain, k.shift, k.command] == [us.keys[code]!.plain, us.keys[code]!.shift, us.keys[code]!.command], "key \(code)")
        }
        #expect(KeyLayout.us.keys.count == us.keys.count)
    }
}
