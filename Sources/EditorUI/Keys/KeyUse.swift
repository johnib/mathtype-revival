// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

/// What a shortcut does now, for Customize Keyboard (#507): the same rules as `KeySequenceMatcher`, and
/// the commands of the menu.
enum KeyUse: Equatable {
    case command(EditorCommand)
    /// The first key of two-key shortcuts (⌘T).
    case prefix
    /// ⌘G: the next letter is Greek.
    case greekPrefix
    /// ⌘B: the next character has this style, also with that key (⌘B, X).
    case oneShot(Style)
    /// A command of the menu. `isFixed`: the menu always gets the key, also as the second one (`KeyStroke.isMenuCommand`).
    case menu(String?, isFixed: Bool)
    /// Two keys, and the first one alone has this use already: the second is never read.
    indirect case firstKey(KeyStroke, KeyUse)
    /// Esc as the second key: it cancels the first one (#640).
    case cancel

    /// An assigned key would never reach the editor.
    var blocksAssign: Bool {
        switch self {
        case .menu(_, let isFixed): isFixed
        case .firstKey, .cancel: true
        default: false
        }
    }
}

extension KeyInput {
    @MainActor init(_ event: NSEvent) {
        self.init(keyCode: event.keyCode, modifiers: KeyStroke.Modifiers(event.modifierFlags), characters: event.characters ?? "",
                  charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "", layout: .current)
    }

    /// The stroke to keep for a key with no use yet: a letter, a digit or a named key, else the character.
    var ownStroke: KeyStroke {
        let all = strokes
        return all.first { if case .code(let c) = $0.key { KeyCodes.isNamed(c) } else { true } }
            ?? KeyStroke(modifiers, .code(keyCode))
    }
}

extension KeyBindingTable {
    /// The strokes that the pressed keys are in this table: a sign key can match as a key or as the
    /// character that it types.
    func strokes(for inputs: [KeyInput]) -> [KeyStroke] {
        guard let first = inputs.first else { return [] }
        let used = Set(bindings.map { $0.sequence[0] }).union(prefixes)
        var out = [first.strokes.first(where: used.contains) ?? first.ownStroke]
        for second in inputs.dropFirst() {
            let after = Set(bindings.filter { $0.sequence.count == 2 && $0.sequence[0] == out[0] }.map { $0.sequence[1] })
            out.append(second.strokes.first(where: after.contains) ?? second.ownStroke)
        }
        return out
    }

    /// What `sequence` does with this table and `menu`. Nil: nothing.
    @MainActor func use(of sequence: [KeyStroke], menu: NSMenu) -> KeyUse? {
        guard let first = sequence.first else { return nil }
        let inMenu = menu.title(of: first)
        if first.isMenuCommand { return .menu(inMenu, isFixed: true) }
        if let c = KeyCustomization.owner(of: sequence, in: self) { return .command(c) }
        let alone: KeyUse? = KeyCustomization.owner(of: [first], in: self).map { .command($0) }
        if sequence.count > 1 {
            if let alone { return .firstKey(first, alone) }
            if sequence[1].cancelsShortcut { return .cancel }
            if sequence[1].isMenuCommand { return .menu(menu.title(of: sequence[1]), isFixed: true) } // #635
            if first == greekPrefix, let l = sequence[1].letter, sequence[1].modifiers.isSubset(of: .shift) {
                let latin = sequence[1].modifiers.contains(.shift) ? Character(l.uppercased()) : l
                return GreekKeyMap.greek(for: latin).map { .command(.greekCharacter($0)) }
            }
            if let style = oneShots[first] { return .oneShot(style) }
            // A first key of its own is new: it takes the key from the menu.
            return prefixes.contains(first) ? nil : inMenu.map { .menu($0, isFixed: false) }
        }
        if first == greekPrefix { return .greekPrefix }
        if let style = oneShots[first] { return .oneShot(style) }
        if prefixes.contains(first) { return .prefix }
        return inMenu.map { .menu($0, isFixed: false) }
    }
}

extension KeyStroke {
    var letter: Character? {
        if case .code(let c) = key { KeyCodes.letter(for: c) } else { nil }
    }

    /// After a first key, with any modifier (`KeySequenceMatcher.feed`).
    var cancelsShortcut: Bool { key == .code(KeyCodes.escape) || key == .character("\u{1b}") }

    /// These two keys can be a shortcut: the second one comes to the editor as a key of it (#635, #640).
    static func canWork(_ sequence: [KeyStroke]) -> Bool {
        !sequence.contains(where: \.isMenuCommand) && !sequence.dropFirst().contains(where: \.cancelsShortcut)
    }

    /// The menu always gets it, also after a first key: as `KeyInput.isMenuCommand`, for a kept key.
    var isMenuCommand: Bool {
        modifiers == .command && (letter.map(KeyInput.menuLetters.contains) ?? (self == .char(",", .command)))
    }

    /// Cmd or Control, or a function key: the first key of a shortcut that a user can assign (#567).
    var canStartShortcut: Bool {
        guard modifiers.isDisjoint(with: [.command, .control]) else { return true }
        return switch key {
        case .code(let c): KeyCodes.functionKeys.contains(c)
        // How older versions kept F1 to F4 and F11 to F20.
        case .character(let s): s.unicodeScalars.allSatisfy { (0xF704...0xF717).contains($0.value) }
        }
    }

    /// The key types this character, so as the first key of a shortcut it could not be typed any more. Shift+Space is a key
    /// of the standard table.
    var typesCharacter: Bool {
        guard !canStartShortcut else { return false }
        return switch key {
        case .code(KeyCodes.space): !modifiers.contains(.shift)
        case .code(let c): KeyCodes.letters.values.contains(c) || KeyCodes.digits.values.contains(c)
        case .character(let s): s.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value) }
        }
    }
}

private extension NSMenu {
    /// The title of the item whose key is `stroke`.
    func title(of stroke: KeyStroke) -> String? {
        for item in items {
            if let t = item.submenu?.title(of: stroke) { return t }
            guard !item.keyEquivalent.isEmpty, let c = item.keyEquivalent.first else { continue }
            let m = KeyStroke.Modifiers(item.keyEquivalentModifierMask)
            let own: KeyStroke = KeyCodes.letters[c].map { KeyStroke(m, .code($0)) } ?? KeyCodes.digits[c].map { KeyStroke(m, .code($0)) }
                ?? .char(m.contains(.shift) ? KeyLayout.usShift[String(c)] ?? String(c) : String(c), m)
            if own == stroke { return item.title }
        }
        return nil
    }
}
