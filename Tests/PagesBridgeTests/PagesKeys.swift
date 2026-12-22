// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import Testing
@testable import EditorUI
@testable import PagesBridge

/// The keys as Pages gets them (#530). A fake Pages reads them here and not from `KeySender.Key`: that says
/// what the app wants, and an insert that no Hebrew keyboard could do passed every test.
///
/// The rules are those of AppKit, measured in Pages and in a menu and a text view, with Hebrew - PC on:
/// - An event with a string that a program has set has these characters. Any other event has the characters
///   that its key code types on the layout in use, whatever string macOS had put in it.
/// - A menu goes by the character with Cmd. It does not find an item for an event with a string of its own.
/// - The key bindings of a text view (^f, ^F) go by the character without Control. Its case says if the caret
///   moves or the selection grows, and not the Shift flag.
@MainActor
enum PagesKeys {
    /// `key` as Pages gets it on the layout in use, with U.S. key codes. nil: Pages does nothing with it.
    static func read(_ key: KeySender.Key) throws -> KeySender.Key? {
        command(of: try KeySender.events(for: key)[0], on: .current)
    }

    static func command(of event: CGEvent, on layout: KeyLayout) -> KeySender.Key? {
        let flags = event.flags, own = ownString(of: event)
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let typed = layout.keys[UInt16(code)]
        if flags.contains(.maskCommand) {
            guard own == nil, let letter = typed?.command else { return nil }
            // No key gives a Latin letter with Cmd: by the place on a U.S. keyboard.
            let places = layout.keys.values.contains { $0.command == "c" } ? [:] : [kVK_ANSI_C: "c", kVK_ANSI_V: "v", kVK_ANSI_A: "a", kVK_ANSI_E: "e"]
            switch (places[code] ?? letter, flags.contains(.maskAlternate)) {
            case ("c", false): return .copy
            case ("v", false): return .paste
            case ("a", false): return .init(kVK_ANSI_A, .maskCommand)
            case ("e", true): return PagesEquationDialog.openKey
            default: return nil
            }
        }
        if flags.contains(.maskControl) {
            switch own ?? (flags.contains(.maskShift) ? typed?.shift : typed?.plain) {
            case "b": return .left.inTextOrder
            case "f": return .right.inTextOrder
            case "B": return .shiftLeft.inTextOrder
            case "F": return .shiftRight.inTextOrder
            default: return nil
            }
        }
        // Arrows and Delete are the same key on each layout.
        return own == nil ? .init(code, flags.intersection(.maskShift)) : nil
    }

    /// What an app gets as the characters of `event`, with Cmd too, on the layout in use.
    static func characters(of event: CGEvent) -> String {
        if let own = ownString(of: event) { return own }
        guard let typed = KeyLayout.current.keys[UInt16(event.getIntegerValueField(.keyboardEventKeycode))] else { return "" }
        if event.flags.contains(.maskCommand) { return typed.command }
        return event.flags.contains(.maskShift) ? typed.shift : typed.plain
    }

    /// The string that a program has set on `event`, nil for the one that macOS puts in each key event.
    static func ownString(of event: CGEvent) -> String? {
        var n = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &n, unicodeString: &chars)
        // To set the same string again changes only an event that had none of its own.
        guard let again = event.copy() else { return nil }
        again.keyboardSetUnicodeString(stringLength: n, unicodeString: chars)
        guard let a = event.data as Data?, let b = again.data as Data?, a == b else { return nil }
        return String(utf16CodeUnits: chars, count: n)
    }
}

extension KeySender.Key {
    /// The arrow key for a text-order move (the inverse of `inTextOrder`).
    var asArrow: Self {
        for arrow in [Self.left, .right, .shiftLeft, .shiftRight] where arrow.inTextOrder == self { return arrow }
        return self
    }
}

/// Every keyboard layout of macOS, by its name. Only read: no test chooses one.
@MainActor
enum MacLayouts {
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

    /// The layout data of U.S., whatever the layout in use is.
    static func us() throws -> Data { try #require(all["US"]?.data) }
}
