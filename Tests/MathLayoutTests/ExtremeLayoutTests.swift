// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Testing
import MathCore
@testable import MathLayout

// #510: input that made the layout crash or take a very long time. The tests count the work: no clock.

private func count(_ s: Slot) -> Int {
    1 + s.items.reduce(0) { $0 + ($1.template?.slots.reduce(0) { $0 + count($1) } ?? 0) }
}

/// A left script needs the ink of the item on its right. That item was laid out for it and again on its
/// turn: with left scripts in each level, 32 levels took 2^32 layouts.
@Test(arguments: [TemplateKind.leftSuperscript, .leftSubscript, .leftSubSuperscript])
func aLayoutWorksOnEachSlotOnce(_ left: TemplateKind) {
    let script = Template(left, (0..<left.slotCount).map { _ in Slot(text: "a") })
    for base in [TemplateKind.parentheses, .superscript, left] {
        var s = Slot(text: "x")
        for _ in 0..<10 {
            var slots = [s]
            while slots.count < base.slotCount { slots.append(Slot(text: "b")) }
            s = Slot(items: [.template(script), .template(script), .template(Template(base, slots)), .char(Char("y"))])
        }
        let counter = LinearLayout.Counter()
        _ = LinearLayout.$counter.withValue(counter) { LinearLayout().layout(s) }
        #expect(counter.slots == count(s), "\(left) on \(base)")
    }
}

/// The left script still sits on the ink of its base, and the base is where it was.
@Test func aLeftScriptSitsOnATallBase() {
    let tall = Item.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))
    let script = Item.template(Template(.leftSuperscript, [Slot(text: "2")]))
    let e = LinearLayout()
    let low = e.layout(Slot(items: [script, .char(Char("x"))])), high = e.layout(Slot(items: [script, tall]))
    func y(_ r: RowLayout) -> Double { r.frame(for: SlotPath.root.appending(item: 0, slot: 0))!.origin.y }
    #expect(y(high) > y(low) + 1)
    let alone = e.layout(Slot(items: [tall]))
    #expect(high.rules.map(\.rect.height) == alone.rules.map(\.rect.height))
    #expect(high.rules.map(\.rect.minY) == alone.rules.map(\.rect.minY))
}

/// The number of repeats of a stretched sign is the least one that reaches the size, as the OpenType MATH
/// specification says: with one less it does not reach it.
@Test func aStretchedSignHasTheFewestExtenders() throws {
    let f = try MathFont(size: 10)
    var checked = 0
    for constructions in [f.table.verticalConstructions, f.table.horizontalConstructions] {
        for a in constructions.values.compactMap(\.assembly) {
            let min = f.table.minConnectorOverlap
            func largest(_ repeats: Int) -> Double {
                let seq = a.parts.flatMap { Array(repeating: $0, count: $0.isExtender ? repeats : 1) }
                let overlaps = zip(seq, seq.dropFirst()).map {
                    Swift.min(Double(min), max(Double(Swift.min($0.endConnectorLength, $1.startConnectorLength)),
                                               Swift.min(AssemblyLayout.seamOverlap, Double(max($0.endConnectorLength, $1.startConnectorLength)))))
                }
                return seq.reduce(0) { $0 + Double($1.fullAdvance) } - overlaps.reduce(0, +)
            }
            for target in stride(from: 0.0, through: 40_000, by: 1_111) {
                let r = try #require(AssemblyLayout.layout(a, minConnectorOverlap: min, target: target))
                #expect(r.repeats == 0 || !a.parts.contains { !$0.isExtender } && r.repeats == 1 || largest(r.repeats - 1) < target)
                #expect(!a.parts.contains(where: \.isExtender) || largest(r.repeats) >= target)
                checked += 1
            }
        }
    }
    #expect(checked > 1000)
}

/// A letter of the largest size under a root of the smallest one, and more than a font can do.
@Test func aSignMuchLargerThanItsFontIsLaidOut() {
    var sizes = SizeTable(fullPoints: 1)
    sizes.percent[.sub] = 1
    let big = Slot(items: [.char(Char("x", pointSize: 1e300))])
    for kind in [TemplateKind.squareRoot, .parentheses, .braces] {
        let row = LinearLayout(sizes: sizes).layout(Slot(items: [.template(Template(kind, [big]))]))
        #expect(row.width.isFinite && row.ascent.isFinite && row.ascent > 1_000)
        #expect(row.runs.first.map { $0.ascent < 2 * SizeTable.maximumPoints } == true, "the size has a limit")
    }
    let f = MathFontCache.font(size: 1)
    let g = f.glyph(for: "\u{221A}")!
    for height in [Double.infinity, .greatestFiniteMagnitude, .nan, -.infinity] {
        #expect(f.verticalVariant(for: g, minHeight: height).extenderRepeats <= 10_000)
    }
}
