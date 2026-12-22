// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Testing
import MathCore
@testable import MathLayout

private let engine = LinearLayout()
private let c12 = engine.mathFont(.full).constants
private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }
private func tpl(_ k: TemplateKind, _ slots: Slot..., align: [HAlignment] = []) -> Item {
    .template(Template(k, slots, in: .full, alignments: align))
}
private func eq(_ items: Item...) -> Equation { Equation(root: Slot(items: items)) }
private func close(_ a: Double, _ b: Double, _ tol: Double = 0.01) -> Bool { abs(a - b) <= tol }
private func midX(_ f: SlotFrame) -> Double { f.origin.x + f.width / 2 }

// MARK: Big operators

@Test(.timeLimit(.minutes(1))) func sumLimitsAreCenteredOnTheOperatorAndTheOperatorOnTheAxis() throws {
    let r = engine.layout(eq(tpl(.bigOperator(.sum, .underOver), Slot(text: "x"), Slot(text: "i=1"), Slot(text: "n"))))
    let op = try #require(r.glyphs.first)
    // The operator is drawn at the Symbol size (150% of 12 pt) and centered on the math axis.
    #expect(close(op.font.size, 18))
    #expect(close(Double(op.bounds.midY), c12.axisHeight))
    let lower = try #require(r.frame(for: path((0, 1)))), upper = try #require(r.frame(for: path((0, 2))))
    // The wide lower limit sets the column; the operator and the upper limit are centered on it.
    #expect(close(midX(lower), midX(upper)))
    let opAdvance = Double(CTFontGetAdvancesForGlyphs(op.font.ctFont, .horizontal, [op.construction.glyphs[0].glyph], nil, 1))
    #expect(close(Double(op.origin.x) + opAdvance / 2, midX(lower)))
    // Limits at the Subscript size, above and below the operator ink with the MATH gaps.
    #expect(lower.size == .sub && upper.size == .sub)
    #expect(upper.origin.y - Double(op.bounds.maxY) >= c12.upperLimitBaselineRiseMin - 1e-9)
    #expect(Double(op.bounds.minY) - lower.origin.y >= c12.lowerLimitBaselineDropMin - 1e-9)
    // The operand sits on the baseline after the column, with the operator gap.
    let operand = try #require(r.frame(for: path((0, 0))))
    #expect(operand.origin.y == 0)
    let column = max(lower.origin.x + lower.width, upper.origin.x + upper.width, Double(op.origin.x) + opAdvance)
    #expect(close(operand.origin.x, column + engine.spacing.bigOperatorGap * 12 / 100))
}

@Test(.timeLimit(.minutes(1))) func operatorInAScriptUsesTheSubSymbolSize() throws {
    let sup = Template(.superscript, [Slot(items: [tpl(.bigOperator(.sum, .none), Slot(text: "k"))])], in: .full)
    let r = engine.layout(eq(.char(Char("e")), .template(sup)))
    let op = try #require(r.glyphs.first)
    #expect(close(op.font.size, 12)) // Sub-symbol, 100%
}

@Test(.timeLimit(.minutes(1))) func scriptLimitsGoRightAndIntegralLowerLimitTucksIn() throws {
    let r = engine.layout(eq(tpl(.bigOperator(.integral, .subSup), Slot(text: "f"), Slot(text: "0"), Slot(text: "1"))))
    let op = try #require(r.glyphs.first)
    let lower = try #require(r.frame(for: path((0, 1)))), upper = try #require(r.frame(for: path((0, 2))))
    #expect(lower.origin.x < upper.origin.x, "the slanted integral: lower limit left of the upper")
    let italic = op.font.italicsCorrection(for: op.construction.glyphs[0].glyph)
    #expect(italic > 0)
    #expect(close(upper.origin.x - lower.origin.x, italic))
    #expect(upper.origin.y > c12.axisHeight && lower.origin.y < 0)
    #expect(upper.origin.x >= Double(op.bounds.maxX) - italic - 0.01, "limits right of the operator")
}

@Test(.timeLimit(.minutes(1))) func underLimitOnlyHasNoUpperSlot() throws {
    let r = engine.layout(eq(tpl(.bigOperator(.union, .under), Slot(text: "A"), Slot(text: "i"))))
    #expect(r.slots.count == 3) // root, operand, lower
    let lower = try #require(r.frame(for: path((0, 1))))
    let op = try #require(r.glyphs.first)
    #expect(lower.origin.y < Double(op.bounds.minY))
}

// MARK: Matrices and piles

@Test(.timeLimit(.minutes(1))) func matrixColumnsAlignLeftCenterRight() throws {
    let cells = ["1", "2", "3", "100", "200", "300"].map { Slot(text: $0) }
    let t = Template(kind: .matrix(rows: 2, columns: 3), slots: cells, alignments: [.left, .center, .right])
    let r = engine.layout(eq(.template(t)))
    let f = (0..<6).map { r.frame(for: path((0, $0)))! }
    #expect(close(f[0].origin.x, f[3].origin.x), "left column: same left edge")
    #expect(close(midX(f[1]), midX(f[4])), "center column: same center")
    #expect(close(f[2].origin.x + f[2].width, f[5].origin.x + f[5].width), "right column: same right edge")
    #expect(!close(f[0].origin.x + f[0].width, f[3].origin.x + f[3].width), "cells differ in width")
    // Rows: one baseline per row, at least the Matrix row spacing apart; columns spaced.
    #expect(f[0].origin.y == f[1].origin.y && f[1].origin.y == f[2].origin.y)
    #expect(f[0].origin.y - f[3].origin.y >= engine.spacing.matrixRowSpacing * 12 / 100 - 1e-9)
    #expect(close(f[4].origin.x - (f[3].origin.x + f[3].width), engine.spacing.matrixColumnSpacing * 12 / 100))
    // The matrix is centered on the math axis.
    let top = max(f[0].origin.y + f[0].ascent, f[1].origin.y + f[1].ascent)
    let bottom = f[3].origin.y - f[3].descent
    #expect(close((top + bottom) / 2, c12.axisHeight))
}

@Test(.timeLimit(.minutes(1))) func pileLinesStackWithTheLineSpacing() throws {
    let t = Template(kind: .pile, slots: [Slot(text: "a"), Slot(text: "bbb"), Slot(text: "c")], alignments: [.right])
    let r = engine.layout(eq(.template(t)))
    let f = (0..<3).map { r.frame(for: path((0, $0)))! }
    #expect(close(f[0].origin.y - f[1].origin.y, engine.spacing.lineSpacing * 12 / 100))
    #expect(close(f[1].origin.y - f[2].origin.y, engine.spacing.lineSpacing * 12 / 100))
    #expect(close(f[0].origin.x + f[0].width, f[1].origin.x + f[1].width), "right aligned")
    #expect(f[0].origin.x > f[1].origin.x)
}

// MARK: Bars, accents, arrows, boxes, fences

@Test(.timeLimit(.minutes(1))) func overbarSitsAboveTheInkWithTheMathGap() throws {
    let r = engine.layout(eq(tpl(.bar(.over), Slot(text: "x"))))
    let rule = try #require(r.rules.first).rect
    let ink = r.runs.map { CTLineGetBoundsWithOptions($0.line, .useGlyphPathBounds) }[0]
    #expect(close(Double(rule.minY - ink.maxY), c12.overbarVerticalGap))
    #expect(close(Double(rule.height), c12.overbarRuleThickness))
    let double = engine.layout(eq(tpl(.bar(.underDouble), Slot(text: "x"))))
    #expect(double.rules.count == 2)
    #expect(double.rules.allSatisfy { $0.rect.maxY < 0 })
}

@Test(.timeLimit(.minutes(1))) func accentStretchesOverWideContent() throws {
    let narrow = engine.layout(eq(tpl(.accent(.overRightArrow), Slot(text: "x"))))
    let wide = engine.layout(eq(tpl(.accent(.overRightArrow), Slot(text: "ABCDE"))))
    let a = try #require(narrow.glyphs.first), b = try #require(wide.glyphs.first)
    #expect(b.bounds.width > 2 * a.bounds.width)
    let content = try #require(wide.frame(for: path((0, 0))))
    #expect(Double(b.bounds.width) >= Double(wide.inkBounds.width) * 0.95 || b.bounds.width >= CGFloat(content.width) * 0.9)
    #expect(close(Double(b.bounds.midX), midX(content), 0.5))
    let under = engine.layout(eq(tpl(.accent(.underBrace), Slot(text: "a+b"))))
    #expect(try #require(under.glyphs.first).bounds.maxY < 0)
}

@Test(.timeLimit(.minutes(1))) func labeledArrowFitsTheLabelAndCentersIt() throws {
    let r = engine.layout(eq(tpl(.labeledArrow(.right, .both), Slot(text: "abcdefgh"), Slot(text: "k"))))
    let arrow = try #require(r.glyphs.first)
    let upper = try #require(r.frame(for: path((0, 0)))), lower = try #require(r.frame(for: path((0, 1))))
    // The arrow (its advance length) covers the label plus the padding on each side.
    #expect(arrow.construction.size >= upper.width + 2 * engine.spacing.labeledArrowPadding * 12 / 100 - 1e-9)
    #expect(Double(arrow.bounds.width) > upper.width)
    #expect(close(midX(upper), Double(arrow.bounds.midX), 0.3))
    #expect(close(midX(lower), Double(arrow.bounds.midX), 0.3))
    #expect(upper.origin.y > Double(arrow.bounds.maxY) && lower.origin.y < Double(arrow.bounds.minY))
    #expect(close(Double(arrow.bounds.midY), c12.axisHeight, 0.05), "arrow on the math axis")
    // A double arrow draws two arrows, one above the other.
    let d = engine.layout(eq(tpl(.labeledArrow(.double, .upper), Slot(text: "x"))))
    #expect(d.glyphs.count == 2)
    #expect(d.glyphs[0].bounds.minY > d.glyphs[1].bounds.maxY)
}

@Test(.timeLimit(.minutes(1))) func boxDrawsItsSides() {
    #expect(engine.layout(eq(tpl(.box(.all), Slot(text: "E")))).rules.count == 4)
    let bl = engine.layout(eq(tpl(.box([.bottom, .left]), Slot(text: "E"))))
    #expect(bl.rules.count == 2)
    let vertical = bl.rules.filter { $0.rect.height > $0.rect.width }.map(\.rect)
    let horizontal = bl.rules.filter { $0.rect.width > $0.rect.height }.map(\.rect)
    #expect(vertical.count == 1 && horizontal.count == 1)
    #expect(vertical[0].minX == 0, "the left side")
    #expect(horizontal[0].maxY < 0, "the bottom side, below the baseline")
}

@Test(.timeLimit(.minutes(1))) func oneSidedFenceHasOneGlyph() {
    let r = engine.layout(eq(tpl(.fence(open: "{", close: nil), Slot(text: "x"))))
    #expect(r.glyphs.count == 1)
    let both = engine.layout(eq(tpl(.fence(open: "\u{230A}", close: "\u{230B}"), Slot(text: "x"))))
    #expect(both.glyphs.count == 2)
    #expect(both.width > r.width)
}

// MARK: Embellishments

@Test(.timeLimit(.minutes(1))) func dotSitsCenteredAboveTheCharacter() throws {
    let plain = engine.layout(Slot(items: [.char(Char("x", style: .text))]))
    let r = engine.layout(Slot(items: [.char(Char("x", style: .text, embellishments: [.dot]))]))
    let dot = try #require(r.glyphs.first)
    let ink = CTLineGetBoundsWithOptions(r.runs[0].line, .useGlyphPathBounds)
    #expect(close(Double(dot.bounds.minY - ink.maxY), engine.spacing.embellishmentGap * 12 / 100))
    #expect(close(Double(dot.bounds.midX), Double(ink.midX)), "upright: no lean")
    #expect(r.width == plain.width, "a dot does not change the advance")
}

@Test(.timeLimit(.minutes(1))) func primeAddsWidthAfterTheCharacter() throws {
    let plain = engine.layout(Slot(text: "f"))
    let r = engine.layout(Slot(items: [.char(Char("f", embellishments: [.prime]))]))
    #expect(r.runs.count == 2)
    #expect(r.runs[1].x > r.runs[0].x)
    #expect(r.width > plain.width)
    #expect(r.caretX.count == 2, "one character: two gaps")
    // The prime counts with its ink only, so the line is not taller than the letter's.
    #expect(r.ascent == plain.ascent)
}

@Test(.timeLimit(.minutes(1))) func strikeCrossesTheCharacterInk() throws {
    let r = engine.layout(Slot(items: [.char(Char("x", embellishments: [.crossOut]))]))
    #expect(r.strokes.count == 2)
    let ink = CTLineGetBoundsWithOptions(r.runs[0].line, .useGlyphPathBounds)
    #expect(close(Double(r.strokes[0].from.x), Double(ink.minX)) && close(Double(r.strokes[0].to.y), Double(ink.maxY)))
}

// MARK: Operator spacing in reduced slots (#55)

@Test(.timeLimit(.minutes(1))) func relationInALimitSlotHasNoOperatorSpace() throws {
    // MathType 5 Mac manual p.103: thick spaces around relations and operators in full-size
    // slots, and none when the slot is smaller, as a subscript is.
    let r = engine.layout(eq(tpl(.bigOperator(.sum, .underOver), Slot(text: "x"), Slot(text: "i=1"), Slot(text: "n"))))
    let lower = try #require(r.frame(for: path((0, 1))))
    #expect(lower.size == .sub)
    // The same three characters side by side at the Subscript size, with no space between them.
    // The italics correction of i before = stays (#171).
    let tight = ["i", "=", "1"].map { engine.layout(Slot(text: $0, size: .sub)).width }.reduce(0, +)
        + engine.italicCorrection(Char("i"), style: .variable, in: .sub)
    #expect(close(lower.width, tight), "i=1 in a limit: \(lower.width), unspaced: \(tight)")
    // A full-size slot keeps its relation spaces.
    let full = engine.layout(Slot(text: "i=1")).width
    let fullTight = ["i", "=", "1"].map { engine.layout(Slot(text: $0)).width }.reduce(0, +)
        + engine.italicCorrection(Char("i"), style: .variable, in: .full)
    #expect(close(full, fullTight + 2 * engine.spacing.relation * 12 / 100))
}

@Test(.timeLimit(.minutes(1))) func binaryOperatorInAScriptHasNoOperatorSpace() throws {
    let r = engine.layout(eq(.char(Char("x")), tpl(.superscript, Slot(text: "n+1"))))
    let sup = try #require(r.frame(for: path((1, 0))))
    let tight = ["n", "+", "1"].map { engine.layout(Slot(text: $0, size: .sub)).width }.reduce(0, +)
    #expect(close(sup.width, tight))
}

// MARK: Function space after a limit (#92)

@Test(.timeLimit(.minutes(1))) func limitTemplateGetsTheFunctionSpaceBeforeItsArgument() throws {
    // lim under x→∞, then 1/x: a thin space after the template, as after sin (M5 p.97, p.103).
    let lim = Item.template(Template(kind: .limit(.under), slots: [Slot(text: "lim"), Slot(text: "x", size: .sub)]))
    let frac = Item.template(Template(kind: .fraction, slots: [Slot(text: "1"), Slot(text: "x")]))
    let with = LinearLayout().layout(Equation(root: Slot(items: [lim, frac])))
    // A base that is not a function name ("ab") gets no space.
    let plain = Item.template(Template(kind: .limit(.under), slots: [Slot(text: "ab"), Slot(text: "x", size: .sub)]))
    let without = LinearLayout().layout(Equation(root: Slot(items: [plain, frac])))
    let thin = (Spacing.standard.functionArgument + Spacing.standard.fractionSide) * 12 / 100 // the side of a fraction: #623
    let gapWith = with.caretX[1] - (with.frame(for: SlotPath([.init(item: 0, slot: 0)]))!.rect.maxX)
    let gapWithout = without.caretX[1] - (without.frame(for: SlotPath([.init(item: 0, slot: 0)]))!.rect.maxX)
    #expect(abs((gapWith - gapWithout) - thin) < 0.01)
    // Nothing after the template: no space.
    let alone = LinearLayout().layout(Equation(root: Slot(items: [lim])))
    let aloneGap = alone.caretX[1] - alone.frame(for: SlotPath([.init(item: 0, slot: 0)]))!.rect.maxX
    #expect(abs(aloneGap - gapWithout) < 0.01)
}

/// #623: the space after a name with a limit, as in TeX: a thin one before a letter, a root, a fence template and another
/// name, also for a name in the Function style (argmax), and none before a "(" character or a relation. A fraction has
/// free space at its sides in TeX.
@Test(.timeLimit(.minutes(1))) func theSpaceAfterANameWithALimit() throws {
    let thin = engine.spacing.functionArgument * 12 / 100, side = engine.spacing.fractionSide * 12 / 100
    let argmax = Slot(items: "argmax".unicodeScalars.map { .char(Char($0, style: .function)) })
    func chars(_ s: String) -> [Item] { Slot(text: s).items }
    func tail(_ s: String) -> Double { max(0, -Double(engine.layout(Slot(text: s)).inkBounds.minX)) }
    #expect(tail("f") > 1)
    let next: [(items: [Item], space: Double)] = [
        // The tail of an f does not go into the space: in the font of TeX it has none that leaves its box.
        (chars("x"), thin + tail("x")), (chars("f(x)"), thin + tail("f")), (chars("|x|"), thin), (chars("2"), thin), ([tpl(.squareRoot, Slot(text: "x"))], thin),
        ([tpl(.parentheses, Slot(text: "x"))], thin), ([tpl(.fraction, Slot(text: "1"), Slot(text: "x"))], thin + side),
        ([tpl(.reducedFraction, Slot(text: "1"), Slot(text: "x"))], thin + side), (chars("sinx"), thin),
        ([tpl(.bigOperator(.sum, .none), Slot(text: "x"))], thin), ([tpl(.limit(.under), Slot(text: "lim"), Slot(text: "y"))], thin),
        (chars("(x)"), 0), (chars("[x]"), 0), (chars(")"), 0), (chars(","), 0), ([], 0),
    ]
    for name in [Slot(text: "lim"), Slot(text: "max"), argmax] {
        for kind in [TemplateKind.limit(.under), .limit(.over), .limit(.overUnder)] {
            let limit = Item.template(Template(kind, Array([name, Slot(text: "x\u{2192}0"), Slot(text: "n")].prefix(kind.slotCount))))
            let alone = engine.layout(Slot(items: [limit])).width
            for (items, space) in next {
                let r = engine.layout(Slot(items: [limit] + items))
                // What follows begins there: at the insertion point after the limit, or after a space of its own.
                let rest = engine.layout(Slot(items: items)).width
                #expect(close(r.width - alone - (items.isEmpty ? 0 : rest), space), "\(name.linearText) \(kind) \(items.first.map { "\($0)".prefix(60) } ?? "")")
            }
        }
    }
    // A fraction with no name before it, and one after a name with no limit, stay where they are.
    let fraction = tpl(.fraction, Slot(text: "1"), Slot(text: "x"))
    #expect(close(engine.layout(Slot(items: chars("a") + [fraction])).caretX[1], engine.layout(Slot(text: "a")).width))
    #expect(close(engine.layout(Slot(items: chars("sin") + [fraction])).caretX[3], engine.layout(Slot(text: "sin")).width + thin))
}

// #120: 1/(2πi)∮ — the fraction ran into the integral sign.
@Test(.timeLimit(.minutes(1))) func bigOperatorAfterAnOperandGetsAThinSpace() throws {
    for op in [BigOperator.contourIntegral, .integral, .sum] {
        let r = engine.layout(eq(tpl(.fraction, Slot(text: "1"), Slot(text: "2i")),
                                 tpl(.bigOperator(op, .sub), Slot(text: "f"), Slot(text: "γ"))))
        let bar = try #require(r.rules.first).rect
        let sign = try #require(r.glyphs.first { $0.construction.glyphs.count >= 1 && $0.bounds.minX > bar.minX }).bounds
        let gap = Double(sign.minX - bar.maxX)
        #expect(gap > 1, "\(op): fraction to operator gap \(gap)")
    }
    // After a letter too; none at the start or after a relation's own space.
    let x = engine.layout(eq(.char(Char("x")), tpl(.bigOperator(.integral, .none), Slot(text: "f"))))
    let start = engine.layout(eq(tpl(.bigOperator(.integral, .none), Slot(text: "f"))))
    #expect(close(x.glyphs[0].origin.x - x.runs[0].advance, start.glyphs[0].origin.x + engine.spacing.beforeBigOperator * 12 / 100))
    let rel = engine.layout(eq(.char(Char("=")), tpl(.bigOperator(.integral, .none), Slot(text: "f"))))
    #expect(close(rel.glyphs[0].origin.x - rel.runs[0].advance, start.glyphs[0].origin.x + engine.spacing.relation * 12 / 100))
}

// #173: the → assembly abutted the arrow head on the extender with no overlap (the head's start
// connector is 0), so a hairline showed at high zoom. Each part's ink overlaps the next one.
@Test(.timeLimit(.minutes(1))) func stretchedArrowPartsOverlap() {
    for kind in ArrowKind.allCases {
        let r = engine.layout(eq(tpl(.labeledArrow(kind, .upper), Slot(text: "\u{394}"))))
        for g in r.glyphs where g.construction.isAssembly {
            var inks: [CGRect] = []
            for part in g.construction.glyphs {
                var glyph = part.glyph
                let b = CTFontGetBoundingRectsForGlyphs(g.font.ctFont, .horizontal, &glyph, nil, 1)
                inks.append(b.offsetBy(dx: g.origin.x + part.offset, dy: g.origin.y))
            }
            for k in 1..<inks.count {
                let overlap = Double(inks[k - 1].maxX - inks[k].minX)
                #expect(overlap >= 0.05, "\(kind): parts \(k - 1)-\(k) overlap \(overlap) pt")
            }
        }
    }
}

// #171 item 3: the arrow over an italic F sat on the box center, left of the slanted letter.
// Marks and accents over an italic letter center on its MATH top accent attachment.
@Test(.timeLimit(.minutes(1))) func accentsOverItalicLettersCenterOnTheTopAccentAttachment() throws {
    for letter in ["F", "A", "V", "x", "f", "\u{3B4}"] as [Unicode.Scalar] {
        let style = Slot(items: [.char(Char(letter))]).resolved()[0].style
        let attach = try #require(engine.topAccentAttachment(Char(letter), style: style, points: 12))
        // A char embellishment (Embellishments palette, over right arrow and hat).
        for mark in [Embellishment.rightArrow, .hat] {
            let r = engine.layout(eq(.char(Char(letter, embellishments: [mark]))))
            let mid = Double(try #require(r.glyphs.first).bounds.midX)
            #expect(abs(mid - attach) < 0.01, "\(letter) \(mark): mark center \(mid), attachment \(attach)")
        }
        // An accent template over the one letter (Cmd+Shift+Hyphen style hat, over arrow).
        for kind in [AccentKind.hat, .overRightArrow] {
            let r = engine.layout(eq(tpl(.accent(kind), Slot(items: [.char(Char(letter))]))))
            let slot = try #require(r.frame(for: path((0, 0))))
            let mid = Double(try #require(r.glyphs.first).bounds.midX)
            #expect(abs(mid - (slot.origin.x + attach)) < 0.01, "\(letter) \(kind): accent center \(mid)")
        }
    }
    // The slanted capitals lean right: the attachment is right of the ink center.
    for letter in ["F", "A"] as [Unicode.Scalar] {
        let r = engine.layout(eq(.char(Char(letter))))
        let ink = CTLineGetBoundsWithOptions(r.runs[0].line, .useGlyphPathBounds)
        let attach = try #require(engine.topAccentAttachment(Char(letter), style: .variable, points: 12))
        #expect(attach > Double(ink.midX) + 0.2, "\(letter)")
    }
}

// MARK: #164: Align At = / . / Top / Center / Bottom, row alignment

/// The x of the gap before item `k` of the slot at `p`.
private func gapX(_ r: RowLayout, _ p: SlotPath, _ k: Int) -> Double { r.frame(for: p)!.caretX[k] }

@Test(.timeLimit(.minutes(1))) func pileAlignsAtTheFirstEqualsSign() throws {
    let t = Template(kind: .pile, slots: [Slot(text: "a=b"), Slot(text: "x+yy=1"), Slot(text: "c")], alignments: [.equals])
    let r = engine.layout(eq(.template(t)))
    let eq0 = gapX(r, path((0, 0)), 1), eq1 = gapX(r, path((0, 1)), 4)
    #expect(close(eq0, eq1), "= under =: \(eq0) vs \(eq1)")
    // A line without = ends at the alignment point.
    let c = try #require(r.frame(for: path((0, 2))))
    #expect(close(c.origin.x + c.width, eq1))
    // The pile is as wide as the widest left part plus the widest right part.
    let l1 = try #require(r.frame(for: path((0, 1))))
    #expect(close(r.width, l1.origin.x + l1.width))
}

/// #542: the = of a line that starts with it is under the = of the line above.
@Test(.timeLimit(.minutes(1))) func theSignOfALineThatStartsWithItIsUnderTheOther() throws {
    func x(_ lines: String...) -> [Double] { // of each character
        engine.layout(eq(.template(Template(kind: .pile, slots: lines.map { Slot(text: $0) }, alignments: [.equals])))).runs.map(\.x)
    }
    let c = x("a=b", "=c", "ab<d")
    #expect(close(c[1], c[7]) && close(c[3], c[7]), "\(c)")
    let marked = x("a=b", "=c\u{2060}d"), plain = x("a=b", "xc\u{2060}d") // at its mark, not at its =
    #expect(close(marked[1] - marked[6], plain[1] - plain[6]))
    let sides = x("=b", "<c") // nothing on the left of the signs: no space there
    #expect(sides[0] == 0 && sides[2] == 0)
}

/// #542: the alignment mark has no width and no ink, and its line splits there.
@Test(.timeLimit(.minutes(1))) func theAlignmentMarkIsNotDrawn() throws {
    let with = engine.layout(Slot(text: "ab\u{2060}c")), without = engine.layout(Slot(text: "abc"))
    #expect(with.width == without.width && with.inkBounds == without.inkBounds && with.descent == without.descent)
    #expect(with.caretX[2] == with.caretX[3])
}

@Test(.timeLimit(.minutes(1))) func matrixColumnAlignsAtTheDecimalPoint() throws {
    let cells = ["3.14", "x", "100.5", "y", "7", "z"].map { Slot(text: $0) }
    let t = Template(kind: .matrix(rows: 3, columns: 2), slots: cells, alignments: [.decimal, .center])
    let r = engine.layout(eq(.template(t)))
    let p0 = gapX(r, path((0, 0)), 1), p1 = gapX(r, path((0, 2)), 3)
    #expect(close(p0, p1), "point under point")
    let seven = try #require(r.frame(for: path((0, 4))))
    #expect(close(seven.origin.x + seven.width, p0), "7 ends at the point")
    // The second column starts after the widest left part plus the widest right part.
    let x = try #require(r.frame(for: path((0, 1))))
    #expect(x.origin.x > gapX(r, path((0, 0)), 4))
}

@Test(.timeLimit(.minutes(1))) func verticalAlignmentPutsTheFirstOrLastLineOnTheBaseline() throws {
    let lines = [Slot(text: "a"), Slot(text: "b"), Slot(text: "c")]
    func first(_ v: VAlignment) -> (Double, Double) {
        let r = engine.layout(eq(.template(Template(kind: .pile, slots: lines, verticalAlignment: v))))
        return (r.frame(for: path((0, 0)))!.origin.y, r.frame(for: path((0, 2)))!.origin.y)
    }
    #expect(close(first(.top).0, 0), "Top: the first line on the baseline")
    #expect(close(first(.bottom).1, 0), "Bottom: the last line on the baseline")
    let center = first(.center)
    #expect(!close(center.0, 0) && !close(center.1, 0))
    // Matrices too.
    let m = Template(kind: .matrix(rows: 2, columns: 1), slots: [Slot(text: "1"), Slot(text: "2")], verticalAlignment: .top)
    #expect(close(engine.layout(eq(.template(m))).frame(for: path((0, 0)))!.origin.y, 0))
}

@Test(.timeLimit(.minutes(1))) func rowAlignmentPlacesCellsAtTheRowTopOrBottom() throws {
    // Row 0: a tall cell (a fraction) beside a short one.
    let tall = Slot(items: [.template(Template(.fraction, [Slot(text: "1"), Slot(text: "2")]))])
    func short(_ a: RowAlignment) -> SlotFrame {
        let t = Template(kind: .matrix(rows: 1, columns: 2), slots: [tall, Slot(text: "x")], rowAlignments: [a])
        return engine.layout(eq(.template(t))).frame(for: path((0, 1)))!
    }
    let row = engine.layout(eq(.template(Template(kind: .matrix(rows: 1, columns: 2), slots: [tall, Slot(text: "x")]))))
    let tallFrame = try #require(row.frame(for: path((0, 0))))
    #expect(close(short(.baseline).origin.y, tallFrame.origin.y))
    let top = short(.top), bottom = short(.bottom)
    #expect(close(top.origin.y + top.ascent, tallFrame.origin.y + tallFrame.ascent), "top edges meet")
    #expect(close(bottom.origin.y - bottom.descent, tallFrame.origin.y - tallFrame.descent), "bottom edges meet")
}

@Test(.timeLimit(.minutes(1))) func equalColumnWidthsAndRowHeights() throws {
    let tall = Slot(items: [.template(Template(.fraction, [Slot(text: "1"), Slot(text: "2")]))])
    let cells = [Slot(text: "a"), Slot(text: "wwww"), Slot(text: "b"), tall]
    var t = Template(kind: .matrix(rows: 2, columns: 2), slots: cells)
    let plain = engine.layout(eq(.template(t)))
    t.equalColumnWidths = true
    t.equalRowHeights = true
    let equal = engine.layout(eq(.template(t)))
    let w = try #require(plain.frame(for: path((0, 1)))).width, gap = engine.spacing.matrixColumnSpacing * 12 / 100
    #expect(close(equal.width, 2 * w + gap), "two columns as wide as the widest")
    #expect(equal.width > plain.width)
    // Rows as tall as the tallest: the row gap grows to the fraction's height.
    let gapPlain = plain.frame(for: path((0, 0)))!.origin.y - plain.frame(for: path((0, 2)))!.origin.y
    let gapEqual = equal.frame(for: path((0, 0)))!.origin.y - equal.frame(for: path((0, 2)))!.origin.y
    #expect(gapEqual > gapPlain)
}

@Test(.timeLimit(.minutes(1))) func partitionLinesAreDrawnBetweenCells() throws {
    var t = Template(kind: .matrix(rows: 2, columns: 2), slots: (0..<4).map { _ in Slot(text: "x") })
    #expect(engine.layout(eq(.template(t))).rules.isEmpty)
    t.columnLines = [.solid]
    t.rowLines = [.solid]
    let r = engine.layout(eq(.template(t)))
    #expect(r.rules.count == 2)
    let thick = engine.spacing.matrixLineThickness * 12 / 100
    let v = try #require(r.rules.first { $0.rect.height > $0.rect.width }).rect
    let h = try #require(r.rules.first { $0.rect.width > $0.rect.height }).rect
    #expect(close(Double(v.width), thick) && close(Double(h.height), thick))
    // The vertical line is between the columns, the horizontal one between the rows.
    let c0 = r.frame(for: path((0, 0)))!, c1 = r.frame(for: path((0, 1)))!, c2 = r.frame(for: path((0, 2)))!
    #expect(Double(v.minX) > c0.origin.x + c0.width && Double(v.maxX) < c1.origin.x)
    #expect(Double(h.minY) > c2.origin.y + c2.ascent && Double(h.maxY) < c0.origin.y - c0.descent)
    #expect(close(Double(h.width), r.width), "across the whole matrix")
    // Dashed and dotted lines are made of segments.
    t.columnLines = [.dashed]
    t.rowLines = [.dotted]
    let d = engine.layout(eq(.template(t)))
    #expect(d.rules.count > 4)
    #expect(d.rules.filter { $0.rect.height > $0.rect.width }.allSatisfy { close(Double($0.rect.width), thick) })
}
