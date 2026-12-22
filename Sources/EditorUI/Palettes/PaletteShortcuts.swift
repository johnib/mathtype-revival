// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// The shortcut text for a palette item, from the key binding table.
/// Format: strokes joined by ", " (for example "⌃M, 2", "⌘G, A").
public enum PaletteShortcuts {
    public static func shortcut(for action: PaletteAction, table: KeyBindingTable = .standard) -> String? {
        guard case .command(let command) = action else { return nil }
        if case .greekCharacter(let c) = command {
            guard let latin = GreekKeyMap.reverse[c], let lower = latin.lowercased().first,
                  KeyCodes.letters[lower] != nil else { return nil }
            let second = KeyStroke.letter(lower, latin.isUppercase ? .shift : [])
            return format([table.greekPrefix, second])
        }
        return table.bindings.first { $0.command == command }.map { format($0.sequence) }
    }

    public static func format(_ sequence: [KeyStroke]) -> String {
        sequence.map(\.description).joined(separator: ", ")
    }

    /// Tooltip and status bar text: the name, then the shortcut if any.
    public static func label(for item: PaletteItem, table: KeyBindingTable = .standard) -> String {
        shortcut(for: item.action, table: table).map { "\(item.name)  \($0)" } ?? item.name
    }
}
