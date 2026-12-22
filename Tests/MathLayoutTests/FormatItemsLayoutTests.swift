// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Testing
import MathCore
@testable import MathLayout

// #219: nudges, pile line spacing, fence alignment in the layout.

private let engine = LinearLayout()
private func close(_ a: Double, _ b: Double, _ tol: Double = 0.01) -> Bool { abs(a - b) <= tol }
private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }

@Test(.timeLimit(.minutes(1))) func aNudgedItemMovesAndNothingElseDoes() {
    let plain = engine.layout(Slot(text: "abc"))
    let nudged = engine.layout(Slot(items: [.char(Char("a")), .char(Char("b", nudge: Nudge(dx: 1.5, dy: -2))), .char(Char("c"))]))
    #expect(close(nudged.runs[1].x, plain.runs[1].x + 1.5) && close(nudged.runs[1].y, -2))
    #expect(close(nudged.runs[2].x, plain.runs[2].x) && close(nudged.runs[0].x, plain.runs[0].x))
    #expect(nudged.caretX == plain.caretX, "the insertion points stay")
    // A template moves with its slots.
    var t = Template(.fraction, [Slot(text: "1"), Slot(text: "2")])
    let a = engine.layout(Slot(items: [.template(t)]))
    t.nudge = Nudge(dx: 0, dy: 3)
    let b = engine.layout(Slot(items: [.template(t)]))
    #expect(close(b.frame(for: path((0, 0)))!.origin.y, a.frame(for: path((0, 0)))!.origin.y + 3))
    #expect(close(Double(b.rules[0].rect.minY), Double(a.rules[0].rect.minY) + 3))
}

@Test(.timeLimit(.minutes(1))) func lineSpacingSetsTheGapAboveItsLine() {
    var l1 = Slot(text: "b")
    l1.lineSpacing = 300
    let t = Template(kind: .pile, slots: [Slot(text: "a"), l1, Slot(text: "c")])
    let r = engine.layout(Slot(items: [.template(t)]))
    let y = (0..<3).map { r.frame(for: path((0, $0)))!.origin.y }
    #expect(close(y[0] - y[1], 300 * 12 / 100), "line 1: its own spacing")
    #expect(close(y[1] - y[2], engine.spacing.lineSpacing * 12 / 100), "line 2: Define Spacing's")
}

@Test(.timeLimit(.minutes(1))) func fenceAlignmentPlacesTheFenceOrTheContents() throws {
    // Contents well above the axis: x with a superscript that has a superscript.
    let high = Slot(items: [.char(Char("x")), .template(Template(.superscript, [Slot(items: [
        .char(Char("y")), .template(Template(.superscript, [Slot(text: "z")], in: .sub))])]))])
    func layout(_ a: FenceAlignment?) -> RowLayout {
        var t = Template(.parentheses, [high])
        t.fenceAlignment = a
        return engine.layout(Slot(items: [.template(t)]))
    }
    let axisHeight = engine.mathFont(.full).constants.axisHeight
    let axis = layout(nil), content = layout(.content), centered = layout(.centered)
    let contentY = { (r: RowLayout) in r.frame(for: path((0, 0)))!.origin.y }
    // Axis: the fence is centered on the math axis; the contents stay on the baseline.
    #expect(close(Double(axis.glyphs[0].bounds.midY), axisHeight))
    #expect(close(contentY(axis), 0))
    // Content: the contents stay; the fence covers just them, so it is shorter and higher.
    #expect(close(contentY(content), 0))
    #expect(content.glyphs[0].bounds.height <= axis.glyphs[0].bounds.height)
    #expect(Double(content.glyphs[0].bounds.midY) > axisHeight + 0.5)
    // Centered: the fence covers the contents, then all of it is centered on the axis: the
    // contents move down.
    #expect(contentY(centered) < -0.5)
    #expect(close(Double(centered.glyphs[0].bounds.midY), axisHeight, 0.05))
}
