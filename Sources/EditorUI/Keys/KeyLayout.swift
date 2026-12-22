// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Carbon.HIToolbox
import Foundation
import MathLayout

/// What each key of a keyboard layout types, so that a shortcut follows the layout as the menus of
/// macOS do (#501).
///
/// - With Cmd, macOS uses the letter that the layout gives for Cmd. On Dvorak and Colemak it is the
///   letter that the key types. On Dvorak - QWERTY ⌘ it is the QWERTY letter. A layout with no Latin
///   letters (Hebrew, Russian, Greek) gives the Latin character of that key.
/// - With no Cmd (the second key of Cmd+T, then N), it is the character that the key types, and on a
///   layout with no Latin letters again the Latin character of that key.
/// - A character that needs Option ([ on a German or French keyboard) also counts with Cmd (#513). So
///   does the key at its place on a U.S. keyboard, when that key has no shortcut of its own.
public struct KeyLayout: Sendable {
    /// The characters of one key, in each modifier state the shortcuts use. No dead keys.
    struct Key: Hashable, Sendable {
        var plain = "", shift = "", option = "", optionShift = "", command = "", commandShift = "", control = ""
    }

    let keys: [UInt16: Key]
    /// The layout as macOS has it. nil: the built-in U.S. table.
    public let data: Data?
    /// False: Hebrew, Russian, Greek… Some of these have a Latin letter or two.
    public let typesLatinLetters: Bool
    /// Hebrew, Arabic…
    public let typesFromRightToLeft: Bool
    /// False: French and Czech, where the digits need Shift. The digit is then the key's place.
    private let typesDigits: Bool
    /// The characters that the layout types with no Option, for a shortcut.
    private let direct: Set<String>

    init(keys: [UInt16: Key], data: Data? = nil) {
        self.keys = keys
        self.data = data
        let latin = Set(keys.values.compactMap { Self.latinLetter($0.plain) }).count > 13
        typesLatinLetters = latin
        typesFromRightToLeft = keys.values.filter { $0.plain.unicodeScalars.first.map(RightToLeft.has) == true }.count > 13
        let digits = keys.values.filter { Self.digit($0.plain) != nil }.count > 5
        typesDigits = digits
        direct = Set(keys.flatMap { code, k -> [String] in
            // On a Czech keyboard + is on the 1 key, which is the digit in a shortcut.
            if !digits, KeyCodes.digits.values.contains(code) { return [] }
            return latin ? [k.plain, k.shift] : [k.command, Self.latin(k, shift: true)]
        })
    }

    /// U.S., from the tables below: in tests, and when macOS has no layout data.
    public static let us: KeyLayout = {
        let plain = Array("asdfhgzxcv§bqweryt123465=97-80]ou[ip\rlj'k;\\,/nm.\t `")
        var keys: [UInt16: Key] = [:]
        for (i, c) in plain.enumerated() where !fixed.contains(UInt16(i)) {
            let s = String(c)
            var k = Key(plain: s, shift: usShift[s] ?? s.uppercased(), command: s, commandShift: s, control: s)
            if let a = c.asciiValue, c.isLetter { k.control = String(UnicodeScalar(a - 96)) }
            keys[UInt16(i)] = k
        }
        return KeyLayout(keys: keys)
    }()

    static let usShift: [String: String] = [
        "`": "~", "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(", "0": ")",
        "-": "_", "=": "+", "[": "{", "]": "}", "\\": "|", ";": ":", "'": "\"", ",": "<", ".": ">", "/": "?", "§": "±",
    ]

    /// Keys that are the same on each layout: Return, Tab, Space.
    private static let fixed: Set<UInt16> = [KeyCodes.returnKey, KeyCodes.tab, KeyCodes.space]

    // MARK: The layout of macOS

    /// From the layout data of an input source.
    init(data: Data) {
        func text(_ code: UInt16, _ modifiers: Int) -> String {
            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return "" }
                var dead: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 8)
                let status = UCKeyTranslate(base.assumingMemoryBound(to: UCKeyboardLayout.self), code,
                                            UInt16(kUCKeyActionDown), UInt32(modifiers >> 8), UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
                return status == noErr ? String(utf16CodeUnits: chars, count: length) : ""
            }
        }
        var keys: [UInt16: Key] = [:]
        for code in UInt16(0)...50 where !Self.fixed.contains(code) {
            keys[code] = Key(plain: text(code, 0), shift: text(code, shiftKey), option: text(code, optionKey),
                             optionShift: text(code, optionKey | shiftKey), command: text(code, cmdKey),
                             commandShift: text(code, cmdKey | shiftKey), control: text(code, controlKey))
        }
        self.init(keys: keys, data: data)
    }

    @MainActor static func data(of source: TISInputSource) -> Data? {
        TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData).map {
            Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() as Data
        }
    }

    /// The layout in use. U.S. until the app calls `followTheMac` at launch: a test does not depend on
    /// the layout of the Mac it runs on.
    @MainActor public static var current: KeyLayout { testLayout ?? live?() ?? .us }
    /// For a test: the layout to use.
    @TaskLocal static var testLayout: KeyLayout?
    @MainActor private static var live: (() -> KeyLayout?)?

    @MainActor public static func followTheMac() {
        var last: (data: Data, layout: KeyLayout)?
        live = {
            guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
                  let data = data(of: source) else { return nil }
            if let last, last.data == data { return last.layout }
            let layout = KeyLayout(data: data)
            last = (data, layout)
            return layout
        }
    }

    /// What a key types, nil for a key that is the same on each layout.
    public func character(_ code: UInt16, shift: Bool) -> String? { keys[code].map { shift ? $0.shift : $0.plain } }

    // MARK: What a key means in a shortcut

    static func latinLetter(_ s: String) -> Character? {
        guard s.utf8.count == 1, let c = s.first, c.isLetter else { return nil }
        return Character(c.lowercased())
    }

    private static func digit(_ s: String) -> Character? {
        s.first.flatMap { s.utf8.count == 1 && KeyCodes.digits[$0] != nil ? $0 : nil }
    }

    /// The letter or the digit of a key, as its key on a U.S. keyboard. A key with another character is
    /// itself, but not at the place of a letter or a digit that the layout has on another key.
    func key(_ code: UInt16, _ m: KeyStroke.Modifiers) -> UInt16? {
        guard let k = keys[code] else { return code }
        if let c = letter(code, m) { return KeyCodes.letters[c] }
        if typesDigits {
            if let d = Self.digit(k.plain) { return KeyCodes.digits[d] }
            if KeyCodes.digits.values.contains(code) { return nil }
        }
        return KeyCodes.letter(for: code) == nil ? code : nil
    }

    /// The Latin letter of a key, or nil when it has none (Q on Dvorak types an apostrophe).
    func letter(_ code: UInt16, _ m: KeyStroke.Modifiers) -> Character? {
        guard let k = keys[code] else { return nil }
        if m.contains(.command) { return Self.latinLetter(k.command) }
        // Control+A...Z type the control characters 1...26.
        if m.contains(.control), let s = k.control.unicodeScalars.first, (1...26).contains(s.value) {
            return Character(UnicodeScalar(UInt8(s.value) + 96))
        }
        return Self.latinLetter(k.plain) ?? (typesLatinLetters ? nil : Self.latinLetter(k.command))
    }

    /// The characters of a key for a shortcut, the one that counts first, and the modifiers left with it.
    func characters(_ code: UInt16, _ m: KeyStroke.Modifiers) -> [KeyStroke] {
        guard let k = keys[code] else { return [] }
        let shift = m.contains(.shift)
        let typed = shift ? k.shift : k.plain
        var out: [KeyStroke] = []
        func add(_ s: String, _ m: KeyStroke.Modifiers) { if !s.isEmpty { out.append(KeyStroke(m, .character(s))) } }
        if !typesLatinLetters {
            add(Self.latin(k, shift: shift), m)
            if !m.contains(.command) { add(typed, m) }
        } else {
            add(m.contains(.command) && k.command != k.plain ? Self.latin(k, shift: shift) : typed, m)
        }
        let letter = letter(code, m)
        // Option+Cmd with these letters is a command of the menu.
        if m.contains(.option), !(m.contains(.command) && letter.map(Self.optionMenuLetters.contains) == true) {
            add(shift ? k.optionShift : k.option, m.subtracting(.option))
        }
        // With Cmd, a key with a letter is only that letter: the menu can have it.
        if letter == nil || !m.contains(.command), let us = KeyLayout.us.keys[code].map({ shift ? $0.shift : $0.plain }), !direct.contains(us),
           Self.digit(us) == nil {
            add(us, m)
        }
        return out
    }

    /// The View menu's toolbar parts, Toolbar and Ruler, and Hide Others.
    static let optionMenuLetters: Set<Character> = ["k", "t", "f", "l", "s", "b", "r", "h"]

    /// The character for Cmd, with Shift applied. Some layouts give the same one with and without Shift.
    private static func latin(_ k: Key, shift: Bool) -> String {
        guard shift else { return k.command }
        return k.commandShift != k.command ? k.commandShift : usShift[k.command] ?? k.command
    }
}
