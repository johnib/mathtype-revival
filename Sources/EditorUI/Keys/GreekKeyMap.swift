/// Latin letter -> Greek character for Cmd+G, then a letter.
///
/// Source: MathType 7 keyboard shortcuts, "Greek Characters" tables
/// (https://docs.wiris.com/en_US/using-mathtype-7/mathtype-7-keyboard-shortcuts),
/// which follow the Symbol font layout. The Unicode names there decide the
/// code points:
/// - F = "Greek phi symbol" U+03D5 ϕ, J = "Greek small letter phi" U+03C6 φ.
/// - V = "Greek pi symbol" U+03D6 ϖ, Shift+V = final sigma U+03C2 ς.
/// - Shift+J = "Greek theta symbol" U+03D1 ϑ.
/// - Shift+U has no entry in MathType 7; we use capital upsilon U+03A5 Υ (Symbol font U).
/// Every other uppercase letter gives the Greek capital.
public enum GreekKeyMap {
    public static let map: [Character: Character] = [
        "a": "α", "b": "β", "c": "χ", "d": "δ", "e": "ε", "f": "\u{03D5}", "g": "γ",
        "h": "η", "i": "ι", "j": "\u{03C6}", "k": "κ", "l": "λ", "m": "μ", "n": "ν",
        "o": "ο", "p": "π", "q": "θ", "r": "ρ", "s": "σ", "t": "τ", "u": "υ",
        "v": "ϖ", "w": "ω", "x": "ξ", "y": "ψ", "z": "ζ",
        "A": "Α", "B": "Β", "C": "Χ", "D": "Δ", "E": "Ε", "F": "Φ", "G": "Γ",
        "H": "Η", "I": "Ι", "J": "ϑ", "K": "Κ", "L": "Λ", "M": "Μ", "N": "Ν",
        "O": "Ο", "P": "Π", "Q": "Θ", "R": "Ρ", "S": "Σ", "T": "Τ", "U": "Υ",
        "V": "ς", "W": "Ω", "X": "Ξ", "Y": "Ψ", "Z": "Ζ",
    ]

    public static let reverse: [Character: Character] =
        Dictionary(uniqueKeysWithValues: map.map { ($0.value, $0.key) })

    public static func greek(for latin: Character) -> Character? { map[latin] }
}
