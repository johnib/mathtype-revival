// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MathCore

/// Preferences > Customize Keyboard… (#234): the user's changes to `KeyBindingTable.standard`:
/// keys assigned to commands and standard keys removed. Kept in user defaults; the editor's
/// table is the standard one with these applied (`KeyBindingTable.customized(with:)`).
public struct KeyCustomization: Codable, Equatable, Sendable {
    /// A binding as JSON: the command by its name (`KeyCustomization.id`) and the strokes.
    public struct Stored: Codable, Hashable, Sendable {
        public var command: String
        public var strokes: [Stroke]
    }

    /// A stroke as JSON: a key code or a character, and the modifiers.
    public struct Stroke: Codable, Hashable, Sendable {
        public var code: UInt16?
        public var character: String?
        public var modifiers: UInt8

        init(_ s: KeyStroke) {
            switch s.key {
            case .code(let c): code = c; character = nil
            case .character(let ch): code = nil; character = ch
            }
            modifiers = s.modifiers.rawValue
        }

        var keyStroke: KeyStroke? {
            let m = KeyStroke.Modifiers(rawValue: modifiers)
            if let code { return KeyStroke(m, .code(code)) }
            if let character { return KeyStroke(m, .character(character)) }
            return nil
        }
    }

    /// What a key code means. None: 0.2.1, where it is the place of the key. 2: for a letter, the key of that
    /// letter on a U.S. keyboard, as in `KeyStroke` (#501, #548). 0.2.1 reads 2 as places, and drops the version.
    static let currentVersion = 2
    var version: Int? = currentVersion
    public var assigned: [Stored] = []
    public var removed: [Stored] = []
    public init() {}

    public var isEmpty: Bool { assigned.isEmpty && removed.isEmpty }

    /// The name a command is kept under: its Swift description (stable within this app).
    public static func id(_ command: EditorCommand) -> String { String(describing: command) }

    static func stored(_ sequence: [KeyStroke], _ command: EditorCommand) -> Stored {
        Stored(command: id(command), strokes: sequence.map(Stroke.init))
    }

    /// The keys of 0.2.1, saved by their place, as what they have on `layout`: the same key then runs the same command
    /// (#548). `removed` are keys of the standard table, which are saved as in 0.2.1.
    func converted(on layout: KeyLayout) -> KeyCustomization {
        var k = self
        k.version = Self.currentVersion
        for i in k.assigned.indices {
            let old = assigned[i].strokes
            k.assigned[i].strokes = old.enumerated().map { n, stroke in
                guard let code = stroke.code, let key = stroke.keyStroke else { return stroke }
                // The first keys of the app, such as Cmd+T, are now on the key with the letter: "Cmd+T, X" goes with them.
                if n == 0, old.count > 1, KeyBindingTable.standard.prefixes.contains(key) { return stroke }
                if let c = layout.key(code, key.modifiers) { return Stroke(.code(c, key.modifiers)) }
                // A sign at the place of a letter, such as ' for Q on Dvorak.
                return layout.characters(code, key.modifiers).first.map(Stroke.init) ?? stroke
            }
        }
        return k
    }

    /// Assigns `sequence` to `command`. A key that had another command gives this one only.
    public mutating func assign(_ sequence: [KeyStroke], to command: EditorCommand) {
        let s = Self.stored(sequence, command)
        removed.removeAll { $0 == s }
        assigned.removeAll { $0.strokes == s.strokes }
        assigned.append(s)
    }

    /// Removes `sequence` from `command` (an assigned key, or a standard one).
    public mutating func remove(_ sequence: [KeyStroke], from command: EditorCommand) {
        let s = Self.stored(sequence, command)
        if assigned.contains(s) { assigned.removeAll { $0 == s } } else if !removed.contains(s) { removed.append(s) }
    }

    /// Reset selection: the command's standard keys again, also those that another command has now (#566). If that
    /// one has no key left, it gets its own standard keys again, but not one that somebody else has.
    public mutating func reset(_ command: EditorCommand) {
        let standard = KeyBindingTable.standard
        func keys(of id: String) -> [[Stroke]] {
            standard.bindings.filter { Self.id($0.command) == id }.map { $0.sequence.map(Stroke.init) }
        }
        let id = Self.id(command)
        assigned.removeAll { $0.command == id }
        removed.removeAll { $0.command == id }
        let own = keys(of: id)
        let taken = assigned.filter { a in own.contains { Self.collide($0, a.strokes) } }
        assigned.removeAll(where: taken.contains)
        for other in Set(taken.map(\.command)) {
            guard !standard.customized(with: self).bindings.contains(where: { Self.id($0.command) == other }) else { continue }
            let free = keys(of: other).filter { key in !assigned.contains { Self.collide($0.strokes, key) } }
            removed.removeAll { $0.command == other && free.contains($0.strokes) }
        }
    }

    /// Only one of the two can work: they are the same, or one is the first key of the other.
    private static func collide(_ a: [Stroke], _ b: [Stroke]) -> Bool { a.starts(with: b) || b.starts(with: a) }

    /// The command `sequence` gives in `table`, if any.
    public static func owner(of sequence: [KeyStroke], in table: KeyBindingTable) -> EditorCommand? {
        table.bindings.first { $0.sequence == sequence }?.command
    }
}

extension KeyBindingTable {
    /// This table with `k` applied: removed keys out, assigned keys in (in place of a binding with
    /// the same keys). Commands are found by name among this table's commands. An assigned first key that types a
    /// character is left out: older versions took it, and then it could not be typed (#567). So is a shortcut with a
    /// key that the menu always gets, or with Esc as the second key: it cannot work (#635, #640).
    public func customized(with k: KeyCustomization) -> KeyBindingTable {
        guard !k.isEmpty else { return self }
        var byID: [String: EditorCommand] = [:]
        for b in bindings { byID[KeyCustomization.id(b.command)] = b.command }
        func binding(_ s: KeyCustomization.Stored) -> KeyBinding? {
            let strokes = s.strokes.compactMap(\.keyStroke)
            guard let command = byID[s.command], strokes.count == s.strokes.count, (1...2).contains(strokes.count) else { return nil }
            return KeyBinding(strokes, command)
        }
        let removed = Set(k.removed.compactMap(binding))
        let added = k.assigned.compactMap(binding).filter { !$0.sequence[0].typesCharacter && KeyStroke.canWork($0.sequence) }
        let taken = Set(added.map(\.sequence))
        var t = self
        t.bindings = bindings.filter { !removed.contains($0) && !taken.contains($0.sequence) } + added
        return t
    }
}

/// The commands Customize Keyboard lists: each bound command once, with a category and a name.
public enum KeyboardCommands {
    public struct Entry: Hashable, Sendable {
        public let category: String
        public let name: String
        public let command: EditorCommand
    }

    @MainActor public static var all: [Entry] {
        var seen = Set<EditorCommand>()
        let names = paletteNames
        return KeyBindingTable.standard.bindings.compactMap { b in
            guard seen.insert(b.command).inserted else { return nil }
            return Entry(category: category(b.command), name: names[b.command] ?? fallbackName(b.command), command: b.command)
        }
    }

    /// The categories in list order.
    public static let categories = ["Templates", "Symbols", "Embellishments", "Matrices", "Styles", "Sizes",
                                    "Spaces", "Moving and editing", "Toolbar"]

    static func category(_ c: EditorCommand) -> String {
        switch c {
        case .symbol: "Symbols"
        case .embellish, .removeEmbellishments: "Embellishments"
        case .matrix, .matrixDialog, .vectorDialog, .matrixEdit, .changeMatrix: "Matrices"
        case .style, .styledCharacter, .greekCharacter: "Styles"
        case .smaller, .larger: "Sizes"
        case .thinSpace, .thickSpace, .zeroSpace, .onePointSpace, .emSpace: "Spaces"
        case .nextSlot, .previousSlot, .selectSlot, .skipLeft, .skipRight, .nudge, .align, .verticalAlign, .rotateFenceAlignment: "Moving and editing"
        case .focusToolbar, .bringTabToFront: "Toolbar"
        default: "Templates"
        }
    }

    /// Names from the toolbar items that send the same command (or insert the same symbol).
    @MainActor static var paletteNames: [EditorCommand: String] {
        var out: [EditorCommand: String] = [:]
        var symbols: [Unicode.Scalar: String] = [:]
        for item in PaletteCatalog.allItems {
            switch item.action {
            case .command(let c): if out[c] == nil { out[c] = item.name }
            case .insert(let s, _): if symbols[s] == nil { symbols[s] = item.name }
            default: break
            }
        }
        for b in KeyBindingTable.standard.bindings {
            if case .symbol(let s, _) = b.command, out[b.command] == nil {
                out[b.command] = symbols[s].map { "\($0) \(Character(s))" } ?? "Symbol \(Character(s))"
            }
        }
        return out
    }

    static func fallbackName(_ c: EditorCommand) -> String {
        switch c {
        case .style(let s): return "Style: \(s.rawValue)"
        case .matrix(let r, let cols): return "Matrix \(r) x \(cols)"
        case .matrixDialog: return "Matrix…"
        case .changeMatrix: return "Change Matrix…"
        case .matrixEdit(let e): return "Matrix: \(e.rawValue)"
        case .nudge(let d): return "Nudge \(d.rawValue)"
        case .align(let a): return "Align \(a.rawValue)"
        case .smaller: return "Smaller"
        case .larger: return "Larger"
        case .nextSlot: return "Next slot"
        case .previousSlot: return "Previous slot"
        case .selectSlot: return "Select slot"
        case .skipLeft: return "Skip left"
        case .skipRight: return "Skip right"
        case .thinSpace: return "Thin space"
        case .thickSpace: return "Thick space"
        case .zeroSpace: return "Zero space"
        case .onePointSpace: return "1-point space"
        case .emSpace: return "Em space"
        case .rotateFenceAlignment: return "Next fence alignment"
        case .focusToolbar(let part): return "Toolbar: \(part.title)"
        case .bringTabToFront(let i): return "Toolbar: tab \(i + 1)"
        default:
            return String(describing: c).replacingOccurrences(of: "MathCore.", with: "")
                .replacingOccurrences(of: "EditorUI.", with: "")
        }
    }
}
