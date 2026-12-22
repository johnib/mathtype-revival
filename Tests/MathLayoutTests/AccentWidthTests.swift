// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Testing
import MathCore
@testable import MathLayout

// #422: an over arrow or hat over one letter was 1.6–2x the letter's width over p, y, g, q, F
// and σ: the accent took the smallest size variant at least as wide as the letter's ink, and
// the variants about double at each size. A template accent now takes the size variant closest
// to the slot's width (an arrow or brace stretches to it when its assembly can be that short).

private let engine = LinearLayout()

/// The accent's width and the slot's width for an accent template over `base`.
private func accentOver(_ base: String, _ kind: AccentKind) throws -> (accent: Double, base: Double) {
    let item = Item.template(Template(.accent(kind), [Slot(text: base)], in: .full))
    let r = engine.layout(Equation(root: Slot(items: [item])))
    let glyph = try #require(r.glyphs.first)
    let slot = try #require(r.frame(for: SlotPath([.init(item: 0, slot: 0)])))
    return (Double(glyph.construction.size), slot.width)
}

/// The font's size variants of the accent, in points.
private func variants(_ kind: AccentKind) throws -> [Double] {
    let mf = engine.mathFont(.full)
    let g = try #require(mf.glyph(for: Character(kind.scalar)))
    let c = try #require(mf.table.horizontalConstructions[g])
    return c.variants.map { Double($0.advance) * mf.scale }
}

@Test(.timeLimit(.minutes(1))) func accentOverTheIssuesLettersIsAboutTheLettersWidth() throws {
    // Before: arrow 10.72 pt and hat 6.89–12.04 pt over letters about 5.3–7.3 pt wide.
    for letter in ["p", "y", "g", "q", "F", "\u{3C3}"] {
        let (arrow, base) = try accentOver(letter, .overRightArrow)
        #expect(arrow <= base + 0.001, "arrow over \(letter): \(arrow) wider than the letter \(base)")
        for kind in [AccentKind.hat, .tilde] {
            let (a, b) = try accentOver(letter, kind)
            #expect(a < 1.3 * b, "\(kind) over \(letter): \(a) for a letter \(b) wide")
        }
    }
    let arrows = try ["p", "y", "g", "q", "F", "v", "\u{3C3}"].map { try accentOver($0, .overRightArrow).accent }
    #expect(Set(arrows).count == 1, "one arrow size over these single letters: \(arrows)")
}

/// Hat, tilde and arc take the variant closest to the slot's width; over two letters they span them.
@Test(.timeLimit(.minutes(1))) func fixedAccentsTakeTheVariantClosestToTheSlotWidth() throws {
    for kind in [AccentKind.hat, .tilde, .arc] {
        let sizes = try variants(kind)
        for base in ["p", "y", "w", "i", "xy", "PQ", "AB", "ab"] {
            let (a, b) = try accentOver(base, kind)
            let best = sizes.map { abs($0 - b) }.min()!
            #expect(abs(abs(a - b) - best) < 0.001, "\(kind) over \(base): \(a), a variant is closer to \(b)")
        }
        for base in ["xy", "PQ"] {
            let (a, b) = try accentOver(base, kind)
            #expect(abs(a - b) <= 0.15 * b, "\(kind) over \(base): \(a) for a slot \(b) wide")
        }
    }
}

/// Arrows stretch to a slot wider than their smallest size, as wide as the slot.
@Test(.timeLimit(.minutes(1))) func arrowsSpanTwoLettersAndWideSlots() throws {
    for base in ["xy", "PQ", "AB", "ABCDEFGH"] {
        let (a, b) = try accentOver(base, .overRightArrow)
        #expect(abs(a - b) <= 0.15 * b, "arrow over \(base): \(a) for a slot \(b) wide")
    }
}
