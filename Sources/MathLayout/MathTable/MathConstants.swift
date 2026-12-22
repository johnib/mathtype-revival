// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// All MathConstants fields, in the order of the OpenType spec.
/// Lengths are in points for the font size they were made for (design units
/// times size / unitsPerEm). The three `...Percent...` fields are percentages
/// and do not scale. Device-table corrections are ignored.
public struct MathConstants: Equatable, Sendable {
    public var scriptPercentScaleDown: Int
    public var scriptScriptPercentScaleDown: Int
    public var delimitedSubFormulaMinHeight: Double
    public var displayOperatorMinHeight: Double
    public var mathLeading: Double
    public var axisHeight: Double
    public var accentBaseHeight: Double
    public var flattenedAccentBaseHeight: Double
    public var subscriptShiftDown: Double
    public var subscriptTopMax: Double
    public var subscriptBaselineDropMin: Double
    public var superscriptShiftUp: Double
    public var superscriptShiftUpCramped: Double
    public var superscriptBottomMin: Double
    public var superscriptBaselineDropMax: Double
    public var subSuperscriptGapMin: Double
    public var superscriptBottomMaxWithSubscript: Double
    public var spaceAfterScript: Double
    public var upperLimitGapMin: Double
    public var upperLimitBaselineRiseMin: Double
    public var lowerLimitGapMin: Double
    public var lowerLimitBaselineDropMin: Double
    public var stackTopShiftUp: Double
    public var stackTopDisplayStyleShiftUp: Double
    public var stackBottomShiftDown: Double
    public var stackBottomDisplayStyleShiftDown: Double
    public var stackGapMin: Double
    public var stackDisplayStyleGapMin: Double
    public var stretchStackTopShiftUp: Double
    public var stretchStackBottomShiftDown: Double
    public var stretchStackGapAboveMin: Double
    public var stretchStackGapBelowMin: Double
    public var fractionNumeratorShiftUp: Double
    public var fractionNumeratorDisplayStyleShiftUp: Double
    public var fractionDenominatorShiftDown: Double
    public var fractionDenominatorDisplayStyleShiftDown: Double
    public var fractionNumeratorGapMin: Double
    public var fractionNumDisplayStyleGapMin: Double
    public var fractionRuleThickness: Double
    public var fractionDenominatorGapMin: Double
    public var fractionDenomDisplayStyleGapMin: Double
    public var skewedFractionHorizontalGap: Double
    public var skewedFractionVerticalGap: Double
    public var overbarVerticalGap: Double
    public var overbarRuleThickness: Double
    public var overbarExtraAscender: Double
    public var underbarVerticalGap: Double
    public var underbarRuleThickness: Double
    public var underbarExtraDescender: Double
    public var radicalVerticalGap: Double
    public var radicalDisplayStyleVerticalGap: Double
    public var radicalRuleThickness: Double
    public var radicalExtraAscender: Double
    public var radicalKernBeforeDegree: Double
    public var radicalKernAfterDegree: Double
    public var radicalDegreeBottomRaisePercent: Int

    /// Number of fields in the table: 2 int16, 2 UFWORD, 51 MathValueRecord, 1 int16.
    static let fieldCount = 56
    /// Byte size of the MathConstants table.
    static let byteSize = 2 * 2 + 2 * 2 + 51 * 4 + 2

    /// `raw` holds the 56 values in spec order, in design units.
    init(raw: [Int], scale: Double) {
        precondition(raw.count == Self.fieldCount)
        scriptPercentScaleDown = Int(raw[0])
        scriptScriptPercentScaleDown = Int(raw[1])
        delimitedSubFormulaMinHeight = Double(raw[2]) * scale
        displayOperatorMinHeight = Double(raw[3]) * scale
        mathLeading = Double(raw[4]) * scale
        axisHeight = Double(raw[5]) * scale
        accentBaseHeight = Double(raw[6]) * scale
        flattenedAccentBaseHeight = Double(raw[7]) * scale
        subscriptShiftDown = Double(raw[8]) * scale
        subscriptTopMax = Double(raw[9]) * scale
        subscriptBaselineDropMin = Double(raw[10]) * scale
        superscriptShiftUp = Double(raw[11]) * scale
        superscriptShiftUpCramped = Double(raw[12]) * scale
        superscriptBottomMin = Double(raw[13]) * scale
        superscriptBaselineDropMax = Double(raw[14]) * scale
        subSuperscriptGapMin = Double(raw[15]) * scale
        superscriptBottomMaxWithSubscript = Double(raw[16]) * scale
        spaceAfterScript = Double(raw[17]) * scale
        upperLimitGapMin = Double(raw[18]) * scale
        upperLimitBaselineRiseMin = Double(raw[19]) * scale
        lowerLimitGapMin = Double(raw[20]) * scale
        lowerLimitBaselineDropMin = Double(raw[21]) * scale
        stackTopShiftUp = Double(raw[22]) * scale
        stackTopDisplayStyleShiftUp = Double(raw[23]) * scale
        stackBottomShiftDown = Double(raw[24]) * scale
        stackBottomDisplayStyleShiftDown = Double(raw[25]) * scale
        stackGapMin = Double(raw[26]) * scale
        stackDisplayStyleGapMin = Double(raw[27]) * scale
        stretchStackTopShiftUp = Double(raw[28]) * scale
        stretchStackBottomShiftDown = Double(raw[29]) * scale
        stretchStackGapAboveMin = Double(raw[30]) * scale
        stretchStackGapBelowMin = Double(raw[31]) * scale
        fractionNumeratorShiftUp = Double(raw[32]) * scale
        fractionNumeratorDisplayStyleShiftUp = Double(raw[33]) * scale
        fractionDenominatorShiftDown = Double(raw[34]) * scale
        fractionDenominatorDisplayStyleShiftDown = Double(raw[35]) * scale
        fractionNumeratorGapMin = Double(raw[36]) * scale
        fractionNumDisplayStyleGapMin = Double(raw[37]) * scale
        fractionRuleThickness = Double(raw[38]) * scale
        fractionDenominatorGapMin = Double(raw[39]) * scale
        fractionDenomDisplayStyleGapMin = Double(raw[40]) * scale
        skewedFractionHorizontalGap = Double(raw[41]) * scale
        skewedFractionVerticalGap = Double(raw[42]) * scale
        overbarVerticalGap = Double(raw[43]) * scale
        overbarRuleThickness = Double(raw[44]) * scale
        overbarExtraAscender = Double(raw[45]) * scale
        underbarVerticalGap = Double(raw[46]) * scale
        underbarRuleThickness = Double(raw[47]) * scale
        underbarExtraDescender = Double(raw[48]) * scale
        radicalVerticalGap = Double(raw[49]) * scale
        radicalDisplayStyleVerticalGap = Double(raw[50]) * scale
        radicalRuleThickness = Double(raw[51]) * scale
        radicalExtraAscender = Double(raw[52]) * scale
        radicalKernBeforeDegree = Double(raw[53]) * scale
        radicalKernAfterDegree = Double(raw[54]) * scale
        radicalDegreeBottomRaisePercent = Int(raw[55])
    }

    /// Reads the 56 raw values from a MathConstants table at `at`.
    static func readRaw(_ r: BinaryReader, at: Int) throws -> [Int] {
        var raw: [Int] = []
        raw.append(Int(try r.i16(at)))         // scriptPercentScaleDown
        raw.append(Int(try r.i16(at + 2)))     // scriptScriptPercentScaleDown
        raw.append(Int(try r.u16(at + 4)))     // delimitedSubFormulaMinHeight (UFWORD)
        raw.append(Int(try r.u16(at + 6)))     // displayOperatorMinHeight (UFWORD)
        for i in 0..<51 { raw.append(Int(try r.mathValue(at + 8 + 4 * i))) }
        raw.append(Int(try r.i16(at + 8 + 51 * 4))) // radicalDegreeBottomRaisePercent
        return raw
    }
}
