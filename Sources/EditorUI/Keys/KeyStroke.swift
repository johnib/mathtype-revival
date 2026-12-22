// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox

/// One key press: modifiers plus a key.
///
/// Two kinds of key:
/// - `.code`: a letter, or a physical key (digits, Space, Tab, arrows). The code of a
///   letter is its place on a US keyboard; the key that has this letter on the layout
///   in use matches (`KeyLayout`, #501). The others match on the virtual key code.
///   Shift is part of the match: Cmd+E and Cmd+Shift+E are different strokes.
/// - `.character`: punctuation. Matches on the character the key produces with
///   Shift applied (`KeyLayout.characters`), so Cmd+Shift+[ on a US keyboard is
///   the stroke Cmd+"{". Shift is not compared for these strokes.
public struct KeyStroke: Hashable, Sendable, CustomStringConvertible {
    public enum Key: Hashable, Sendable {
        case code(UInt16)
        case character(String)
    }

    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        /// Keeps Control, Option, Shift and Command. Drops Caps Lock, Fn and
        /// the numeric-pad flag that AppKit sets on arrow keys.
        public init(_ flags: NSEvent.ModifierFlags) {
            var m: Modifiers = []
            if flags.contains(.control) { m.insert(.control) }
            if flags.contains(.option) { m.insert(.option) }
            if flags.contains(.shift) { m.insert(.shift) }
            if flags.contains(.command) { m.insert(.command) }
            self = m
        }

        /// Mac menu order: ⌃⌥⇧⌘.
        public var symbols: String {
            (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "")
                + (contains(.shift) ? "⇧" : "") + (contains(.command) ? "⌘" : "")
        }
    }

    public let modifiers: Modifiers
    public let key: Key

    /// For `.character` keys Shift is dropped, because it is already in the character.
    public init(_ modifiers: Modifiers, _ key: Key) {
        if case .character = key {
            self.modifiers = modifiers.subtracting(.shift)
        } else {
            self.modifiers = modifiers
        }
        self.key = key
    }

    public var description: String {
        let name: String
        switch key {
        case .character(let c): name = c
        case .code(let code): name = KeyCodes.name(code)
        }
        return modifiers.symbols + name
    }
}

/// Virtual key codes (Carbon kVK_*, US ANSI positions) used by the binding table.
public enum KeyCodes {
    public static let letters: [Character: UInt16] = [
        "a": UInt16(kVK_ANSI_A), "b": UInt16(kVK_ANSI_B), "c": UInt16(kVK_ANSI_C),
        "d": UInt16(kVK_ANSI_D), "e": UInt16(kVK_ANSI_E), "f": UInt16(kVK_ANSI_F),
        "g": UInt16(kVK_ANSI_G), "h": UInt16(kVK_ANSI_H), "i": UInt16(kVK_ANSI_I),
        "j": UInt16(kVK_ANSI_J), "k": UInt16(kVK_ANSI_K), "l": UInt16(kVK_ANSI_L),
        "m": UInt16(kVK_ANSI_M), "n": UInt16(kVK_ANSI_N), "o": UInt16(kVK_ANSI_O),
        "p": UInt16(kVK_ANSI_P), "q": UInt16(kVK_ANSI_Q), "r": UInt16(kVK_ANSI_R),
        "s": UInt16(kVK_ANSI_S), "t": UInt16(kVK_ANSI_T), "u": UInt16(kVK_ANSI_U),
        "v": UInt16(kVK_ANSI_V), "w": UInt16(kVK_ANSI_W), "x": UInt16(kVK_ANSI_X),
        "y": UInt16(kVK_ANSI_Y), "z": UInt16(kVK_ANSI_Z),
    ]
    public static let digits: [Character: UInt16] = [
        "0": UInt16(kVK_ANSI_0), "1": UInt16(kVK_ANSI_1), "2": UInt16(kVK_ANSI_2),
        "3": UInt16(kVK_ANSI_3), "4": UInt16(kVK_ANSI_4), "5": UInt16(kVK_ANSI_5),
        "6": UInt16(kVK_ANSI_6), "7": UInt16(kVK_ANSI_7), "8": UInt16(kVK_ANSI_8),
        "9": UInt16(kVK_ANSI_9),
    ]
    public static let space = UInt16(kVK_Space)
    public static let tab = UInt16(kVK_Tab)
    public static let escape = UInt16(kVK_Escape)
    public static let leftArrow = UInt16(kVK_LeftArrow)
    public static let rightArrow = UInt16(kVK_RightArrow)
    public static let upArrow = UInt16(kVK_UpArrow)
    public static let downArrow = UInt16(kVK_DownArrow)
    public static let returnKey = UInt16(kVK_Return)
    public static let keypadEnter = UInt16(kVK_ANSI_KeypadEnter)
    /// Cmd+F5..F10: the toolbar keys (#354).
    public static let f5 = UInt16(kVK_F5), f6 = UInt16(kVK_F6), f7 = UInt16(kVK_F7)
    public static let f8 = UInt16(kVK_F8), f9 = UInt16(kVK_F9), f10 = UInt16(kVK_F10)
    /// F1 to F20: the keys that can be a shortcut alone (#567).
    static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ].map { UInt16($0) }

    private static let names: [UInt16: String] = {
        var n: [UInt16: String] = [:]
        for (c, code) in letters { n[code] = c.uppercased() }
        for (c, code) in digits { n[code] = String(c) }
        n[space] = "Space"; n[tab] = "Tab"; n[escape] = "Esc"; n[returnKey] = "Return"
        n[leftArrow] = "←"; n[rightArrow] = "→"; n[upArrow] = "↑"; n[downArrow] = "↓"
        for (i, code) in functionKeys.enumerated() { n[code] = "F\(i + 1)" }
        return n
    }()

    /// The letter on a key of a US keyboard.
    public static func letter(for code: UInt16) -> Character? {
        letters.first { $0.value == code }?.key
    }

    public static func name(_ code: UInt16) -> String { names[code] ?? "key \(code)" }
    static func isNamed(_ code: UInt16) -> Bool { names[code] != nil }
}

public extension KeyStroke {
    static func letter(_ c: Character, _ m: Modifiers = []) -> KeyStroke {
        KeyStroke(m, .code(KeyCodes.letters[c]!))
    }
    static func digit(_ c: Character, _ m: Modifiers = []) -> KeyStroke {
        KeyStroke(m, .code(KeyCodes.digits[c]!))
    }
    static func char(_ s: String, _ m: Modifiers = []) -> KeyStroke {
        KeyStroke(m, .character(s))
    }
    static func code(_ code: UInt16, _ m: Modifiers = []) -> KeyStroke {
        KeyStroke(m, .code(code))
    }
}
