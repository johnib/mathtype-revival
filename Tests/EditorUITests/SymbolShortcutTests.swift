// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

@MainActor
private func editor() -> (EditorWindowController, EquationView) {
    let c = EditorWindowController()
    c.window?.makeFirstResponder(c.equationView)
    return (c, c.equationView)
}

@MainActor
private func press(_ v: EquationView, _ events: NSEvent...) {
    for e in events where !v.performKeyEquivalent(with: e) { v.keyDown(with: e) }
}

@MainActor private var cmdK: NSEvent { Keys.letter("k", .command) }
@MainActor private var cmdShiftK: NSEvent { Keys.letter("k", [.command, .shift]) }
@MainActor private var cmdD: NSEvent { Keys.letter("d", .command) }

@MainActor
private func chars(_ v: EquationView) -> [Char] { v.state.equation.root.items.compactMap(\.char) }

// MARK: #122: Cmd+K, Cmd+Shift+K and Cmd+D symbol shortcuts (K7 list)

/// Second key, the expected character. Written out by hand from the MathType 7 list
/// (docs/reference/mathtype6-mac-ui.md section 5, K7), independent of the binding table.
@MainActor
private let cmdKSymbols: [(String, NSEvent, Unicode.Scalar)] = [
    (",", Keys.punct(","), "≤"), (".", Keys.punct("."), "≥"), ("⌥~", Keys.punct("~", .option), "∼"),
    ("~", Keys.punct("~"), "≈"), ("+", Keys.punct("+"), "≠"), ("=", Keys.punct("="), "≡"),
    ("P", Keys.letter("p"), "∝"), ("T", Keys.letter("t"), "×"), ("E", Keys.letter("e"), "∈"),
    ("⇧E", Keys.letter("e", .shift), "∉"), ("U", Keys.letter("u"), "∪"), ("X", Keys.letter("x"), "∩"),
    ("⇧U", Keys.letter("u", .shift), "∪"), ("⇧X", Keys.letter("x", .shift), "∩"),
    ("C", Keys.letter("c"), "⊂"), ("S", Keys.letter("s"), "⊃"), ("⇧C", Keys.letter("c", .shift), "⊄"),
    ("O", Keys.letter("o"), "∅"), ("D", Keys.letter("d"), "∂"), ("A", Keys.letter("a"), "ℵ"),
    ("⇧I", Keys.letter("i", .shift), "ℑ"), ("⇧R", Keys.letter("r", .shift), "ℜ"), ("I", Keys.letter("i"), "∞"),
    ("H", Keys.letter("h"), "ℏ"), ("L", Keys.letter("l"), "ƛ"),
    ("⌥←", Keys.arrow(KeyCodes.leftArrow, .option), "↔"), ("→", Keys.arrow(KeyCodes.rightArrow), "→"),
    ("←", Keys.arrow(KeyCodes.leftArrow), "←"), ("⌥↑", Keys.arrow(KeyCodes.upArrow, .option), "↕"),
    ("↑", Keys.arrow(KeyCodes.upArrow), "↑"), ("↓", Keys.arrow(KeyCodes.downArrow), "↓"),
    ("⌥⇧←", Keys.arrow(KeyCodes.leftArrow, [.option, .shift]), "⇔"),
    ("⇧→", Keys.arrow(KeyCodes.rightArrow, .shift), "⇒"), ("⇧←", Keys.arrow(KeyCodes.leftArrow, .shift), "⇐"),
    ("⌥⇧↑", Keys.arrow(KeyCodes.upArrow, [.option, .shift]), "⇕"),
    ("⇧↑", Keys.arrow(KeyCodes.upArrow, .shift), "⇑"), ("⇧↓", Keys.arrow(KeyCodes.downArrow, .shift), "⇓"),
    ("Tab", Keys.tab(), "↦"),
]

@MainActor
private let cmdShiftKSymbols: [(String, NSEvent, Unicode.Scalar)] = [
    ("=", Keys.punct("="), "±"), ("+", Keys.punct("+"), "∓"), ("*", Keys.punct("*"), "∗"), ("/", Keys.punct("/"), "÷"),
    (".", Keys.punct("."), "⋅"), ("8", Keys.digit("8"), "•"), ("<", Keys.punct("<"), "⟨"),
    (">", Keys.punct(">"), "⟩"), ("[", Keys.punct("["), "⟦"), ("]", Keys.punct("]"), "⟧"),
    ("T", Keys.letter("t"), "∴"), ("B", Keys.letter("b"), "∵"), ("E", Keys.letter("e"), "∃"),
    ("A", Keys.letter("a"), "∀"), ("N", Keys.letter("n"), "¬"), ("7", Keys.digit("7"), "∧"),
    ("\\", Keys.punct("\\"), "∨"), ("O", Keys.letter("o"), "Ω"), ("⇧O", Keys.letter("o", .shift), "℧"),
    ("L", Keys.letter("l"), "ℓ"), ("D", Keys.letter("d"), "°"), ("⇧A", Keys.letter("a", .shift), "∠"),
    ("⌥A", Keys.letter("a", .option), "∡"), ("⌥⇧A", Keys.letter("a", [.option, .shift]), "∢"),
    ("P", Keys.letter("p"), "⊥"), ("|", Keys.punct("|"), "∥"),
]

@MainActor
private let cmdDSymbols: [(String, NSEvent, Unicode.Scalar)] = [
    ("⇧R", Keys.letter("r", .shift), "ℝ"), ("⇧Z", Keys.letter("z", .shift), "ℤ"),
    ("⇧C", Keys.letter("c", .shift), "ℂ"), ("⇧Q", Keys.letter("q", .shift), "ℚ"),
    ("⇧N", Keys.letter("n", .shift), "ℕ"),
]

@MainActor
@Test(.noVisibleWindows) func symbolShortcutsInsertTheirSymbol() {
    for (prefixName, prefix, table) in [("⌘K", cmdK, cmdKSymbols), ("⌘⇧K", cmdShiftK, cmdShiftKSymbols), ("⌘D", cmdD, cmdDSymbols)] {
        for (name, key, expected) in table {
            let (c, v) = editor()
            press(v, prefix, key)
            #expect(chars(v).map(\.scalar) == [expected], "\(prefixName), \(name)")
            _ = c
        }
    }
}

/// Every symbol binding is in the hand-written tables above (so none goes untested).
@MainActor
@Test(.noVisibleWindows) func everySymbolBindingIsInTheHandTables() {
    let hand = cmdKSymbols.count + cmdShiftKSymbols.count + cmdDSymbols.count + 1 // + Cmd+K, Return (↵)
    let bound = KeyBindingTable.standard.bindings.filter { if case .symbol = $0.command { return true }; return false }
    #expect(bound.count == hand)
}

@MainActor
@Test(.noVisibleWindows) func cmdKReturnIsCarriageReturnArrow() {
    var m = KeySequenceMatcher()
    _ = m.feed(KeyInput(keyCode: KeyCodes.letters["k"]!, modifiers: .command, characters: "k", charactersIgnoringModifiers: "k"))
    let r = m.feed(KeyInput(keyCode: KeyCodes.returnKey, modifiers: [], characters: "\r", charactersIgnoringModifiers: "\r"))
    #expect(r == .command(.symbol("\u{21B5}", style: nil)))
}

/// The issue's steps: Cmd+K, I then Cmd+K, comma give ∞ then ≤, and the key after the prefix is not lost.
@MainActor
@Test(.noVisibleWindows) func cmdKInfinityThenLessOrEqual() {
    let (c, v) = editor()
    press(v, cmdK, Keys.letter("i"), cmdK, Keys.punct(","), Keys.letter("x"))
    #expect(chars(v).map(\.scalar) == ["∞", "≤", "x"])
    _ = c
}

/// A shortcut symbol gets the style its palette item has (ℝ is Extra Math, ∞ Symbol), so
/// shortcut and palette insert the same character.
@MainActor
@Test(.noVisibleWindows) func symbolShortcutsUseThePaletteStyle() {
    let paletteStyles = Dictionary(
        PaletteCatalog.symbolPalettes.flatMap(\.items).compactMap { item -> (Unicode.Scalar, [Style?])? in
            if case .insert(let s, let style) = item.action { return (s, [style]) }
            return nil
        }, uniquingKeysWith: +)
    for b in KeyBindingTable.standard.bindings {
        guard case .symbol(let s, let style) = b.command, let styles = paletteStyles[s] else { continue }
        #expect(styles.contains(style), "\(b.sequence) \(s): \(String(describing: style)) not in \(styles)")
    }
    let (c, v) = editor()
    press(v, cmdD, Keys.letter("r", .shift))
    #expect(chars(v).first?.style == .extraMath)
    _ = c
}

// MARK: #117: one-shot styles

@MainActor
@Test(.noVisibleWindows) func cmdBMakesTheNextCharacterVectorMatrix() {
    let (c, v) = editor()
    press(v, Keys.letter("b", .command), Keys.letter("u"), Keys.letter("v"))
    #expect(chars(v).map(\.scalar) == ["u", "v"])
    #expect(chars(v).map(\.style) == [.vectorMatrix, nil], "one character, then the style goes back")
    _ = c
}

@MainActor
@Test(.noVisibleWindows) func cmdUAndCmdOptionUAreUserStyleOneShots() {
    let (c, v) = editor()
    press(v, Keys.letter("u", .command), Keys.letter("a"), Keys.letter("u", [.command, .option]), Keys.letter("b"),
          Keys.letter("c"))
    #expect(chars(v).map(\.style) == [.user1, .user2, nil])
    _ = c
}

@MainActor
@Test(.noVisibleWindows) func escapeCancelsAOneShot() {
    let (c, v) = editor()
    press(v, Keys.letter("b", .command), Keys.escape(), Keys.letter("u"))
    #expect(chars(v).map(\.style) == [nil])
    _ = c
}
