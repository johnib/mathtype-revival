// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// The parts of a key-down event that the matcher reads. Built from NSEvent
/// by `EditorKeyHandler`, or directly in tests.
public struct KeyInput: Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: KeyStroke.Modifiers
    /// `NSEvent.characters`: what the key types (Shift applied).
    public var characters: String
    /// `NSEvent.charactersIgnoringModifiers`: Shift applied, Cmd/Control/Option not.
    public var charactersIgnoringModifiers: String

    public init(keyCode: UInt16, modifiers: KeyStroke.Modifiers,
                characters: String, charactersIgnoringModifiers: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.characters = characters
        self.charactersIgnoringModifiers = charactersIgnoringModifiers
    }

    /// The strokes this input can match: by key code first, then by character.
    var strokes: [KeyStroke] {
        var s = [KeyStroke(modifiers, .code(keyCode))]
        if !charactersIgnoringModifiers.isEmpty {
            s.append(KeyStroke(modifiers, .character(charactersIgnoringModifiers)))
        }
        return s
    }
}

/// State machine for one- and two-stroke shortcuts (Cmd+T, Control+M and Cmd+G
/// prefixes). Esc or a key with no binding after a prefix cancels the prefix.
/// No timeout.
public struct KeySequenceMatcher: Sendable {
    public enum Result: Hashable, Sendable {
        case command(EditorCommand)
        /// A prefix was pressed; the next key completes the shortcut.
        case pending
        /// A prefix was pending and Esc or an unknown key cancelled it. The key is consumed.
        case cancelled
        /// No prefix pending and no binding: the key is for normal input.
        case unmatched
    }

    public let table: KeyBindingTable
    public private(set) var pendingPrefix: KeyStroke?
    private let single: [KeyStroke: EditorCommand]
    private let double: [[KeyStroke]: EditorCommand]
    private let prefixes: Set<KeyStroke>

    public init(table: KeyBindingTable = .standard) {
        self.table = table
        var single: [KeyStroke: EditorCommand] = [:]
        var double: [[KeyStroke]: EditorCommand] = [:]
        for b in table.bindings {
            if b.sequence.count == 1 { single[b.sequence[0]] = b.command } else { double[b.sequence] = b.command }
        }
        self.single = single
        self.double = double
        self.prefixes = table.prefixes
    }

    /// Status bar text while a prefix is pending, for example "⌘T…".
    public var pendingPrefixDescription: String? {
        pendingPrefix.map { "\($0)…" }
    }

    public mutating func reset() { pendingPrefix = nil }

    public mutating func feed(_ input: KeyInput) -> Result {
        guard let prefix = pendingPrefix else {
            for stroke in input.strokes {
                if let c = single[stroke] { return .command(c) }
                if prefixes.contains(stroke) { pendingPrefix = stroke; return .pending }
            }
            return .unmatched
        }
        pendingPrefix = nil
        if input.keyCode == KeyCodes.escape { return .cancelled }
        if prefix == table.greekPrefix {
            return greekLetter(input).map { .command(.greekCharacter($0)) } ?? .cancelled
        }
        if let style = table.oneShots[prefix] {
            return typedCharacter(input).map { .command(.styledCharacter($0, style)) } ?? .cancelled
        }
        for stroke in input.strokes {
            if let c = double[[prefix, stroke]] { return .command(c) }
        }
        return .cancelled
    }

    /// The one character a key types with no Cmd or Control (Shift and Option allowed), for one-shots.
    private func typedCharacter(_ input: KeyInput) -> Character? {
        guard input.modifiers.isSubset(of: [.shift, .option]), input.characters.count == 1,
              let c = input.characters.first, let s = c.unicodeScalars.first,
              s.properties.generalCategory != .control, !(0xF700...0xF8FF).contains(s.value) else { return nil }
        return c
    }

    /// The Latin letter typed (Shift gives the capital), mapped to Greek.
    /// Uses the typed character when it is a Latin letter, else the letter on
    /// the physical key, so Cmd+G works on Hebrew or Russian layouts too.
    private func greekLetter(_ input: KeyInput) -> Character? {
        guard input.modifiers.isSubset(of: .shift) else { return nil }
        var latin: Character?
        if input.characters.count == 1, let c = input.characters.first, c.isASCII, c.isLetter {
            latin = c
        } else if let c = KeyCodes.letter(for: input.keyCode) {
            latin = c
        }
        guard var letter = latin else { return nil }
        if input.modifiers.contains(.shift) { letter = Character(letter.uppercased()) }
        return GreekKeyMap.greek(for: letter)
    }
}
