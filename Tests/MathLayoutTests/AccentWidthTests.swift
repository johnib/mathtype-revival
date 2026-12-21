import CoreText
import Testing
import MathCore
@testable import MathLayout

// #422: an over arrow or hat over one letter was 1.6–2x the letter's width over p, y, g, q, F
// and σ. As TeX and the OpenType MATH accent rules do, the accent is the largest size variant
// that is not wider than the base (its advance); only a base wider than every variant stretches it.

private let engine = LinearLayout()

private func accentOver(_ letter: Unicode.Scalar, _ kind: AccentKind) throws -> (accent: Double, base: Double) {
    let item = Item.template(Template(.accent(kind), [Slot(items: [.char(Char(letter))])], in: .full))
    let r = engine.layout(Equation(root: Slot(items: [item])))
    let glyph = try #require(r.glyphs.first)
    let slot = try #require(r.frame(for: SlotPath([.init(item: 0, slot: 0)])))
    return (Double(glyph.construction.size), slot.width)
}

@Test(.timeLimit(.minutes(1))) func accentOverOneLetterIsNotWiderThanTheLetter() throws {
    // The issue's letters: p, y, g, q, F and σ got the next, much wider variant; v did not.
    for kind in [AccentKind.overRightArrow, .hat] {
        var sizes: [Double] = []
        for letter in ["p", "y", "g", "q", "F", "v", "\u{3C3}"] as [Unicode.Scalar] {
            let (accent, base) = try accentOver(letter, kind)
            #expect(accent <= base + 0.001, "\(kind) over \(letter): accent \(accent) wider than the letter \(base)")
            sizes.append(accent)
        }
        if kind == .overRightArrow {
            #expect(Set(sizes).count == 1, "one arrow size over these single letters: \(sizes)")
        }
    }
}

/// A base wider than every variant still gets an accent as wide as it (an arrow over a long
/// expression stretches; a hat stops at its largest variant).
@Test(.timeLimit(.minutes(1))) func accentOverAWideBaseStillCoversIt() throws {
    let item = Item.template(Template(.accent(.overRightArrow), [Slot(text: "ABCDEFGH")], in: .full))
    let r = engine.layout(Equation(root: Slot(items: [item])))
    let glyph = try #require(r.glyphs.first)
    let slot = try #require(r.frame(for: SlotPath([.init(item: 0, slot: 0)])))
    #expect(Double(glyph.bounds.width) >= slot.width * 0.95)
}
