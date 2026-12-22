// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Foundation
import Testing
import MathCore
import MathLayout
@testable import EditorUI

/// The characters a palette cell, a tabbed-bar expression or a symbol shortcut inserts.
private func chars(_ items: [Item]) -> [Char] {
    items.flatMap { item -> [Char] in
        switch item {
        case .char(let c): return [c]
        case .template(let t): return t.slots.flatMap { chars($0.items) }
        }
    }
}

private func inserted(_ command: EditorCommand) -> [Char] {
    switch command {
    case .symbol(let s, let style): return [Char(s, style: style)]
    case .greekCharacter(let c):
        guard let s = c.unicodeScalars.first else { return [] }
        return [Char(s, style: GreekLetters.style(for: s))]
    default: return []
    }
}

private var everyInsertedChar: [Char] {
    var out: [Char] = []
    for item in PaletteCatalog.allItems {
        switch item.action {
        case .insert(let s, let style): out.append(Char(s, style: style))
        case .command(let c): out += inserted(c)
        case .expression(let id): out += chars(BarExpressions.items(for: id) ?? [])
        case .pending: break
        }
    }
    out += KeyBindingTable.standard.bindings.flatMap { inserted($0.command) }
    var seen: [Char] = []
    for c in out where !seen.contains(c) { seen.append(c) }
    return seen
}

/// #162: every symbol the palettes, bars and shortcuts insert is drawn with a font of the
/// style table (Times, Symbol, Courier) or the math font, never a system fallback
/// (Apple Symbols, Hiragino, Songti...), whose size and weight do not match.
@Test(.noVisibleWindows) func everyPaletteAndShortcutSymbolDrawsInAStyleFont() {
    let allowed = Set(FontTable.standard.specs.values.map(\.name)).union(["STIXTwoMath-Regular"])
    let engine = LinearLayout()
    var bad: [String] = []
    for ch in everyInsertedChar where !MathSpace.isSpace(ch.scalar) {
        let r = engine.layout(Slot(items: [.char(ch)]))
        for run in r.runs {
            for glyphRun in CTLineGetGlyphRuns(run.line) as! [CTRun] {
                let attrs = CTRunGetAttributes(glyphRun) as NSDictionary
                let font = attrs[kCTFontAttributeName] as! CTFont
                let name = CTFontCopyPostScriptName(font) as String
                if !allowed.contains(name) {
                    bad.append("\(Character(ch.scalar)) U+\(String(ch.scalar.value, radix: 16, uppercase: true)) style \(ch.style.map { "\($0)" } ?? "math"): \(name)")
                }
            }
        }
    }
    #expect(everyInsertedChar.count > 100)
    #expect(bad.isEmpty, "\(bad.count) fallback fonts:\n\(Set(bad).sorted().joined(separator: "\n"))")
}

private func scalars(_ p: Palette) -> [(Unicode.Scalar, Style?)] {
    p.items.compactMap { if case .insert(let s, let style) = $0.action { (s, style) } else { nil } }
}

/// #166: ⊆ ⊇ were set tight. Every relation of the palettes gets the relation space each side,
/// every operator the binary space, and the brackets are fences.
@Test(.noVisibleWindows) func paletteRelationsAndOperatorsGetTheirSpacing() {
    let engine = LinearLayout()
    let rel = Spacing.standard.relation * 12 / 100, bin = Spacing.standard.binary * 12 / 100
    let brackets: Set<Unicode.Scalar> = ["⟨", "⟩", "⟦", "⟧"]
    let ordinary: Set<Unicode.Scalar> = ["∪", "∩", "∅", "∃", "∀", "¬", "∧", "∨"]
    var relations = scalars(PaletteCatalog.relational) + scalars(PaletteCatalog.arrows)
    relations += scalars(PaletteCatalog.setTheory).filter { !ordinary.contains($0.0) }
    relations += scalars(PaletteCatalog.logical).filter { ["∴", "∵", "∍"].contains($0.0) }
    var binaries = scalars(PaletteCatalog.operators).filter { !brackets.contains($0.0) }
    binaries += scalars(PaletteCatalog.setTheory).filter { ["∪", "∩"].contains($0.0) }
    binaries += scalars(PaletteCatalog.logical).filter { ["∧", "∨"].contains($0.0) }
    func gaps(_ s: Unicode.Scalar, _ style: Style?) -> (Double, Double) {
        let r = engine.layout(Slot(items: [.char(Char("a")), .char(Char(s, style: style)), .char(Char("b"))]))
        return (r.runs[1].x - r.runs[0].advance, r.runs[2].x - r.runs[1].x - r.runs[1].advance)
    }
    for (s, style) in relations {
        let (l, r) = gaps(s, style)
        #expect(abs(l - rel) < 1e-9 && abs(r - rel) < 1e-9, "\(Character(s)) U+\(String(s.value, radix: 16)): \(l), \(r)")
    }
    for (s, style) in binaries {
        let (l, r) = gaps(s, style)
        #expect(abs(l - bin) < 1e-9 && abs(r - bin) < 1e-9, "\(Character(s)) U+\(String(s.value, radix: 16)): \(l), \(r)")
    }
    #expect(relations.count > 50 && binaries.count >= 16)
    for s in brackets {
        let cls = Slot(items: [.char(Char(s))]).resolved()[0].mathClass
        #expect(cls == ("⟨⟦".unicodeScalars.contains(s) ? .open : .close), "\(Character(s))")
    }
}
