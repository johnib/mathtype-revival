// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
@testable import EditorUI

/// Builds synthetic key-down events as a US keyboard sends them.
enum Keys {
    typealias M = KeyStroke.Modifiers

    /// US layout: punctuation character -> (key code, needs Shift).
    static let usPunctuation: [String: (UInt16, Bool)] = [
        "/": (44, false), "?": (44, true),
        "[": (33, false), "{": (33, true),
        "]": (30, false), "}": (30, true),
        "\\": (42, false), "|": (42, true),
        ",": (43, false), "<": (43, true),
        ".": (47, false), ">": (47, true),
        "=": (24, false), "+": (24, true),
        "-": (27, false), "_": (27, true), "`": (50, false), "~": (50, true),
        "!": (18, true), "@": (19, true), "#": (20, true), "^": (22, true), "*": (28, true),
    ]

    static func flags(_ m: M) -> NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if m.contains(.command) { f.insert(.command) }
        if m.contains(.shift) { f.insert(.shift) }
        if m.contains(.control) { f.insert(.control) }
        if m.contains(.option) { f.insert(.option) }
        return f
    }

    static func event(code: UInt16, _ m: M, chars: String, ignoring: String,
                      type: NSEvent.EventType = .keyDown, extraFlags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags(m).union(extraFlags),
                         timestamp: 0, windowNumber: 0, context: nil,
                         characters: chars, charactersIgnoringModifiers: ignoring,
                         isARepeat: false, keyCode: code)!
    }

    /// A letter key. `c` is lowercase; Shift in `m` gives the capital.
    static func letter(_ c: Character, _ m: M = []) -> NSEvent {
        let s = m.contains(.shift) ? c.uppercased() : String(c)
        let typed = m.contains(.control) ? String(UnicodeScalar(UInt8(c.asciiValue! - 96))) : s
        return event(code: KeyCodes.letters[c]!, m, chars: typed, ignoring: s)
    }

    static func digit(_ c: Character, _ m: M = []) -> NSEvent {
        event(code: KeyCodes.digits[c]!, m, chars: String(c), ignoring: String(c))
    }

    /// A punctuation character typed on a US keyboard: Shift is added when needed.
    static func punct(_ s: String, _ m: M = []) -> NSEvent {
        let (code, shift) = usPunctuation[s]!
        return event(code: code, shift ? m.union(.shift) : m, chars: s, ignoring: s)
    }

    static func space(_ m: M = []) -> NSEvent { event(code: KeyCodes.space, m, chars: " ", ignoring: " ") }
    static func tab(_ m: M = []) -> NSEvent { event(code: KeyCodes.tab, m, chars: "\t", ignoring: "\t") }
    static func escape() -> NSEvent { event(code: KeyCodes.escape, [], chars: "\u{1B}", ignoring: "\u{1B}") }

    static func arrow(_ code: UInt16, _ m: M = []) -> NSEvent {
        // AppKit sets the function and numeric-pad flags on arrow keys.
        event(code: code, m, chars: "\u{F702}", ignoring: "\u{F702}", extraFlags: [.function, .numericPad])
    }

    /// F5..F10 as AppKit sends them: the function flag and the private-use character (#354).
    static func function(_ code: UInt16, _ m: M = []) -> NSEvent {
        let chars: [UInt16: UInt32] = [KeyCodes.f5: 0xF708, KeyCodes.f6: 0xF709, KeyCodes.f7: 0xF70A,
                                       KeyCodes.f8: 0xF70B, KeyCodes.f9: 0xF70C, KeyCodes.f10: 0xF70D]
        let s = String(UnicodeScalar(chars[code]!)!)
        return event(code: code, m, chars: s, ignoring: s, extraFlags: .function)
    }

    /// The US key-down event for a binding-table stroke.
    static func event(for stroke: KeyStroke) -> NSEvent {
        switch stroke.key {
        case .character(let s):
            return punct(s, stroke.modifiers)
        case .code(let code):
            if let c = KeyCodes.letter(for: code) { return letter(c, stroke.modifiers) }
            if let d = KeyCodes.digits.first(where: { $0.value == code })?.key { return digit(d, stroke.modifiers) }
            if code == KeyCodes.space { return space(stroke.modifiers) }
            if code == KeyCodes.tab { return tab(stroke.modifiers) }
            if [KeyCodes.f5, KeyCodes.f6, KeyCodes.f7, KeyCodes.f8, KeyCodes.f9, KeyCodes.f10].contains(code) {
                return function(code, stroke.modifiers)
            }
            return arrow(code, stroke.modifiers)
        }
    }
}
