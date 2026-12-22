// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// Latin letter -> Greek character for Cmd+G, then a letter.
///
/// Source: MathType 7 keyboard shortcuts, "Greek Characters" tables
/// (https://docs.wiris.com/en_US/using-mathtype-7/mathtype-7-keyboard-shortcuts),
/// which follow the Symbol font layout. The Unicode names there decide the
/// code points:
/// - F = "Greek phi symbol" U+03D5 ϕ, J = "Greek small letter phi" U+03C6 φ.
///   Shape check (#22): the Mac 5.x manual (p.42, Tutorial) types Cmd+G, f and its
///   picture shows the stroked phi (a circle with a vertical stroke). Since Unicode 3.0
///   that shape is the reference glyph of U+03D5, and the loopy shape is U+03C6, so
///   F = U+03D5 keeps the 6.x shape on screen. Best guess, not verified on 6.7h.
/// - V = "Greek pi symbol" U+03D6 ϖ, Shift+V = final sigma U+03C2 ς.
/// - Shift+J = "Greek theta symbol" U+03D1 ϑ.
/// - Shift+U has no entry in MathType 7; we use capital upsilon U+03A5 Υ (Symbol font U).
/// Every other uppercase letter gives the Greek capital.
public enum GreekKeyMap {
    public static let map: [Character: Character] = GreekLetters.map

    public static let reverse: [Character: Character] =
        Dictionary(uniqueKeysWithValues: map.map { ($0.value, $0.key) })

    public static func greek(for latin: Character) -> Character? { map[latin] }
}
