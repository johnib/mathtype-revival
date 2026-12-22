// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import Testing
@testable import MathLayout

// Expected values were read independently with fontTools 4.x (ttLib MATH
// table) from /System/Library/Fonts/Supplemental/STIXTwoMath.otf.

private func font(_ size: Double = 1000) throws -> MathFont { try MathFont(size: size) }

@Test(.timeLimit(.minutes(1))) func unitsPerEmIs1000() throws {
    #expect(try font().unitsPerEm == 1000)
}

@Test(.timeLimit(.minutes(1))) func allMathConstantsMatchFontTools() throws {
    let expected = [
        70, 55, 1325, 1800, 150, 258, 480, 656, 210, 368, 160, 360, 252, 120, 230, 150, 380, 40,
        135, 300, 135, 670, 470, 780, 385, 690, 150, 300, 800, 590, 68, 68, 585, 640, 585, 640,
        68, 150, 68, 68, 150, 350, 68, 175, 68, 68, 175, 68, 68, 85, 170, 68, 78, 65, -335, 55,
    ]
    #expect(try font().table.rawConstants == expected)
}

@Test(.timeLimit(.minutes(1))) func constantsScaleWithSizeExceptPercentages() throws {
    let c = try font(20).constants
    #expect(c.scriptPercentScaleDown == 70)
    #expect(c.scriptScriptPercentScaleDown == 55)
    #expect(c.radicalDegreeBottomRaisePercent == 55)
    #expect(abs(c.axisHeight - 5.16) < 1e-9)            // 258 * 20/1000
    #expect(abs(c.fractionRuleThickness - 1.36) < 1e-9)  // 68
    #expect(abs(c.radicalKernAfterDegree - -6.7) < 1e-9) // -335
    #expect(abs(c.delimitedSubFormulaMinHeight - 26.5) < 1e-9)
    #expect(abs(c.displayOperatorMinHeight - 36) < 1e-9)
    #expect(abs(c.lowerLimitBaselineDropMin - 13.4) < 1e-9)
}

@Test(.timeLimit(.minutes(1))) func glyphInfoMatchesFontTools() throws {
    let t = try font().table
    #expect(t.italicsCorrection.count == 889)
    #expect(t.italicsCorrection[1221] == 40)   // uni210B
    #expect(t.italicsCorrection[1224] == 10)   // uni210E
    #expect(t.topAccentAttachment.count == 2652)
    #expect(t.topAccentAttachment[3] == 360)
    #expect(t.topAccentAttachment[5] == 380)
    #expect(t.extendedShapes.count == 494)
    #expect(t.kernInfo.count == 233)
    let k = try #require(t.kernInfo[3])
    #expect(k.topRight == MathKern(correctionHeights: [252, 352], kernValues: [0, -18, -66]))
    #expect(k.topLeft == nil && k.bottomRight == nil && k.bottomLeft == nil)
}

@Test(.timeLimit(.minutes(1))) func mathKernLookupFollowsSpec() {
    let k = MathKern(correctionHeights: [252, 352], kernValues: [0, -18, -66])
    #expect(k.kern(atHeight: -100) == 0)
    #expect(k.kern(atHeight: 251) == 0)
    #expect(k.kern(atHeight: 252) == -18)  // >= first entry -> second value
    #expect(k.kern(atHeight: 351) == -18)
    #expect(k.kern(atHeight: 352) == -66)  // >= last entry -> last value
}

@Test(.timeLimit(.minutes(1))) func variantCountsAndOverlap() throws {
    let t = try font().table
    #expect(t.minConnectorOverlap == 100)
    #expect(t.verticalConstructions.count == 118)
    #expect(t.horizontalConstructions.count == 47)
}

@Test(.timeLimit(.minutes(1))) func parenLeftVariantsAndAssembly() throws {
    let f = try font()
    let g = try #require(f.glyph(for: "("))
    #expect(g == 1064)
    let c = try #require(f.table.verticalConstructions[g])
    #expect(c.variants.map(\.glyph) == [1064] + Array(1301...1312))
    #expect(c.variants.map(\.advance) ==
            [933, 1187, 1427, 1667, 1907, 2145, 2385, 2625, 2865, 3101, 3341, 3581, 3821])
    #expect(c.assembly == GlyphAssembly(italicsCorrection: 0, parts: [
        GlyphPart(glyph: 4862, startConnectorLength: 0, endConnectorLength: 250, fullAdvance: 1273, isExtender: false),
        GlyphPart(glyph: 4861, startConnectorLength: 1000, endConnectorLength: 1000, fullAdvance: 1252, isExtender: true),
        GlyphPart(glyph: 4860, startConnectorLength: 250, endConnectorLength: 0, fullAdvance: 1273, isExtender: false),
    ]))
}

@Test(.timeLimit(.minutes(1))) func integralVariantsAndAssembly() throws {
    let f = try font()
    let g = try #require(f.glyph(for: "∫"))
    #expect(g == 1698)
    let c = try #require(f.table.verticalConstructions[g])
    #expect(c.variants == [GlyphVariant(glyph: 1698, advance: 954), GlyphVariant(glyph: 1699, advance: 2347)])
    #expect(c.assembly == GlyphAssembly(italicsCorrection: 80, parts: [
        GlyphPart(glyph: 4836, startConnectorLength: 0, endConnectorLength: 800, fullAdvance: 1896, isExtender: false),
        GlyphPart(glyph: 4815, startConnectorLength: 600, endConnectorLength: 600, fullAdvance: 1251, isExtender: true),
        GlyphPart(glyph: 4835, startConnectorLength: 800, endConnectorLength: 0, fullAdvance: 1630, isExtender: false),
    ]))
}

@Test(.timeLimit(.minutes(1))) func radicalVariantsAndAssembly() throws {
    let f = try font()
    let g = try #require(f.glyph(for: "√"))
    #expect(g == 1657)
    let c = try #require(f.table.verticalConstructions[g])
    #expect(c.variants.map(\.glyph) == [1657, 1658, 1659, 1660])
    #expect(c.variants.map(\.advance) == [1188, 1855, 2371, 2892])
    #expect(c.assembly?.parts.map(\.glyph) == [1661, 1664, 1662])
    #expect(c.assembly?.parts.map(\.isExtender) == [false, true, false])
    #expect(c.assembly?.parts.map(\.fullAdvance) == [1905, 651, 642])
}

@Test(.timeLimit(.minutes(1))) func overBraceHorizontalAssembly() throws {
    let f = try font()
    let brace = try #require(f.glyph(for: "⏞"))
    let c = try #require(f.table.horizontalConstructions[brace])
    #expect(c.variants.map(\.advance) == [631, 1001, 1501, 1771, 2181, 2601])
    #expect(c.assembly?.parts.map(\.glyph) == [2106, 2073, 2107, 2073, 2108])
    #expect(c.assembly?.parts.map(\.isExtender) == [false, true, false, true, false])
}

@Test(.timeLimit(.minutes(1))) func picksSmallestVariantThatIsTallEnough() throws {
    let f = try font(10)
    let g = try #require(f.glyph(for: "("))
    let c = f.verticalVariant(for: g, minHeight: 14.28) // 1428 units: just above .s2 (1427)
    #expect(!c.isAssembly)
    #expect(c.glyphs.map(\.glyph) == [1303])
    #expect(abs(c.size - 16.67) < 1e-9)
}

@Test(.timeLimit(.minutes(1))) func parenAtFiveTimesIsAssemblyWithExtenders() throws {
    let f = try font(10)
    let g = try #require(f.glyph(for: "("))
    let target = 5 * 9.33 // 5 x the base advance of '(' (933 units at 10 pt)
    let c = f.verticalVariant(for: g, minHeight: target)
    #expect(c.isAssembly)
    #expect(c.extenderRepeats == 2)
    #expect(c.glyphs.map(\.glyph) == [4862, 4861, 4861, 4860])
    #expect(c.size >= target - 1e-9)
    #expect(abs(c.size - target) < 1e-9) // loosened exactly to the goal
    let minOverlap = Double(f.table.minConnectorOverlap) * f.scale
    for o in c.overlaps { #expect(o >= minOverlap - 1e-9) }
    // Connector limits: 250 | 1000 | 250 units.
    let maxOverlaps = [2.5, 10, 2.5]
    for (o, m) in zip(c.overlaps, maxOverlaps) { #expect(o <= m + 1e-9) }
    // Offsets follow from advances and overlaps.
    #expect(abs(c.glyphs[1].offset - (12.73 - c.overlaps[0])) < 1e-9)
    #expect(abs(c.size - (c.glyphs.last!.offset + 12.73)) < 1e-9)
}

@Test(.timeLimit(.minutes(1))) func assemblyDistributesGrowthEquallyAndCapsAtConnector() {
    // Connections can loosen by 150 (end caps) and 900 (extender-extender).
    let a = GlyphAssembly(italicsCorrection: 0, parts: [
        GlyphPart(glyph: 1, startConnectorLength: 0, endConnectorLength: 250, fullAdvance: 1273, isExtender: false),
        GlyphPart(glyph: 2, startConnectorLength: 1000, endConnectorLength: 1000, fullAdvance: 1252, isExtender: true),
        GlyphPart(glyph: 3, startConnectorLength: 250, endConnectorLength: 0, fullAdvance: 1273, isExtender: false),
    ])
    // Two extenders: sum 5050, min overlaps 300 -> largest 4750, max overlaps 1500 -> smallest 3550.
    // Target 4000: tighten by 750 total = 150 (cap) + 150 (cap) + 450.
    let r = AssemblyLayout.layout(a, minConnectorOverlap: 100, target: 4000)!
    #expect(r.repeats == 2)
    #expect(r.overlaps == [250, 550, 250])
    #expect(r.size == 4000)
    // Target 4700: tighten by 50 over three connections equally.
    let r2 = AssemblyLayout.layout(a, minConnectorOverlap: 100, target: 4700)!
    #expect(r2.repeats == 2)
    for o in r2.overlaps { #expect(abs(o - (100 + 50.0 / 3)) < 1e-9) }
    // Without extenders the range is 2296...2446; target 2400 needs no extender.
    let r3 = AssemblyLayout.layout(a, minConnectorOverlap: 100, target: 2400)!
    #expect(r3.repeats == 0)
    #expect(r3.size == 2400)
}

@Test(.timeLimit(.minutes(1))) func horizontalAssemblyReachesWidth() throws {
    let f = try font(10)
    let g = try #require(f.glyph(for: "⏞"))
    let c = f.horizontalVariant(for: g, minWidth: 100)
    #expect(c.isAssembly && c.orientation == .horizontal)
    #expect(c.size >= 100 - 1e-9)
    #expect(c.glyphs.first?.glyph == 2106 && c.glyphs.last?.glyph == 2108)
}

@Test(.timeLimit(.minutes(1))) func missingFontGivesClearError() {
    #expect(throws: MathTableError.fontNotFound(path: "/nope/STIXTwoMath.otf")) {
        try MathFont(url: URL(fileURLWithPath: "/nope/STIXTwoMath.otf"), size: 12)
    }
}

@Test(.timeLimit(.minutes(1))) func truncatedTableThrowsInsteadOfCrashing() throws {
    #expect(throws: MathTableError.self) { try MathTable(data: [0, 1, 0, 0, 0, 10]) }
}
