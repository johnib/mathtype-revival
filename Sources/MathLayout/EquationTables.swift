// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

// What Define Styles, Define Sizes and Define Spacing mean for the layout: for the editor, and for `mtr`, which
// has only the tables in the equation (#516).

/// The 30 Define Spacing dimensions, in the dialog's order, with the factory
/// values (docs/reference/mathtype6-mac-ui.md section 6, from the 6.x factory file).
/// Values are percent of the Full size unless the label says "of normal".
public enum SpacingDimension: String, CaseIterable, Codable, Sendable {
    case lineSpacing, matrixRowSpacing, matrixColumnSpacing, superscriptHeight, subscriptDepth,
         subSupGap, limitHeight, limitDepth, limitLineSpacing, numeratorHeight, denominatorDepth,
         fractionBarOverhang, fractionBarThickness, subfractionBarThickness, fractionGap,
         fenceOverhang, operatorSpacing, nonOperatorSpacing, characterWidth, minimumGap,
         radicalGapVertical, radicalGapHorizontal, radicalWidth, embellishmentGap, primeHeight,
         boxStrokeThickness, strikeThroughThickness, matrixLineThickness, radicalStrokeThickness,
         horizontalFenceGap

    public var label: String {
        switch self {
        case .lineSpacing: "Line spacing"
        case .matrixRowSpacing: "Matrix row spacing"
        case .matrixColumnSpacing: "Matrix column spacing"
        case .superscriptHeight: "Superscript height"
        case .subscriptDepth: "Subscript depth"
        case .subSupGap: "Sub/superscript gap"
        case .limitHeight: "Limit height"
        case .limitDepth: "Limit depth"
        case .limitLineSpacing: "Limit line spacing"
        case .numeratorHeight: "Numerator height"
        case .denominatorDepth: "Denominator depth"
        case .fractionBarOverhang: "Fraction bar overhang"
        case .fractionBarThickness: "Fraction bar thickness"
        case .subfractionBarThickness: "Subfraction bar thickness"
        case .fractionGap: "Fraction gap"
        case .fenceOverhang: "Fence overhang"
        case .operatorSpacing: "Operator spacing (of normal)"
        case .nonOperatorSpacing: "Non-operator spacing (of normal)"
        case .characterWidth: "Character width"
        case .minimumGap: "Minimum gap"
        case .radicalGapVertical: "Radical gap, vertical"
        case .radicalGapHorizontal: "Radical gap, horizontal"
        case .radicalWidth: "Radical width"
        case .embellishmentGap: "Embellishment gap"
        case .primeHeight: "Prime height"
        case .boxStrokeThickness: "Box stroke thickness"
        case .strikeThroughThickness: "Strike-through thickness"
        case .matrixLineThickness: "Matrix line thickness"
        case .radicalStrokeThickness: "Radical stroke thickness"
        case .horizontalFenceGap: "Horizontal fence gap"
        }
    }

    public var factoryValue: Double {
        switch self {
        case .lineSpacing, .matrixRowSpacing: 150
        case .matrixColumnSpacing, .limitDepth, .limitLineSpacing, .denominatorDepth,
             .operatorSpacing, .nonOperatorSpacing, .radicalWidth: 100
        case .superscriptHeight, .primeHeight: 45
        case .subscriptDepth, .limitHeight: 25
        case .subSupGap, .fractionBarOverhang, .fractionGap, .fenceOverhang, .minimumGap,
             .radicalGapHorizontal: 8
        case .numeratorHeight: 35
        case .fractionBarThickness, .boxStrokeThickness, .strikeThroughThickness,
             .matrixLineThickness, .radicalStrokeThickness: 5
        case .subfractionBarThickness: 2.5
        case .characterWidth: 0
        case .radicalGapVertical: 17
        case .embellishmentGap: 12.5
        case .horizontalFenceGap: 10
        }
    }
}

extension Spacing {
    /// Define Spacing row -> the layout `Spacing` field it sets. Every row the layout
    /// has a field for (#88); the other rows are only kept.
    private static var layoutFields: [(SpacingDimension, WritableKeyPath<Spacing, Double>)] { [
        (.lineSpacing, \.lineSpacing),
        (.matrixRowSpacing, \.matrixRowSpacing),
        (.matrixColumnSpacing, \.matrixColumnSpacing),
        (.fractionBarOverhang, \.fractionBarOverhang),
        (.fenceOverhang, \.fenceOverhang),
        (.minimumGap, \.minimumGap),
        (.radicalGapHorizontal, \.radicalHorizontalGap),
        (.embellishmentGap, \.embellishmentGap),
        (.boxStrokeThickness, \.boxStrokeThickness),
        (.strikeThroughThickness, \.strikeThickness),
        (.matrixLineThickness, \.matrixLineThickness),
    ] }

    /// Define Spacing rows that scale MATH table constants or a layout value tuned on its own:
    /// the layout value times (row value / factory value), so factory values keep the layout (#157).
    private static let scaleFields: [(SpacingDimension, Spacing.Scale)] = [
        (.superscriptHeight, .superscriptHeight), (.subscriptDepth, .subscriptDepth), (.subSupGap, .subSupGap),
        (.limitHeight, .limitHeight), (.limitDepth, .limitDepth), (.numeratorHeight, .numeratorHeight),
        (.denominatorDepth, .denominatorDepth), (.fractionBarThickness, .fractionBarThickness),
        (.subfractionBarThickness, .subfractionBarThickness), (.fractionGap, .fractionGap),
        (.operatorSpacing, .operatorSpacing), (.nonOperatorSpacing, .nonOperatorSpacing),
        (.radicalGapVertical, .radicalGapVertical), (.radicalStrokeThickness, .radicalStrokeThickness),
    ]

    /// Rows with no layout meaning here (shown, kept, and marked in the dialog):
    /// - Limit line spacing: a limit is one line; a pile in a limit uses Line spacing.
    /// - Radical width: the radical sign is the STIX Two Math glyph at its own width.
    public static let unusedDimensions: Set<SpacingDimension> = [.limitLineSpacing, .radicalWidth]

    /// The Define Spacing values, in the units of the dialog. What is not there has its factory value.
    public init(_ percents: [SpacingDimension: Double]) {
        self = .standard
        for (dim, field) in Self.layoutFields {
            if let v = percents[dim] { self[keyPath: field] = v }
        }
        for (dim, scale) in Self.scaleFields {
            if let v = percents[dim], v != dim.factoryValue { scales[scale] = v / dim.factoryValue }
        }
        if let v = percents[.horizontalFenceGap] {
            fenceGap = Spacing.standard.fenceGap * v / SpacingDimension.horizontalFenceGap.factoryValue
        }
        if let v = percents[.characterWidth] { characterWidth = v }
        if let v = percents[.primeHeight] { primeRaise = v - SpacingDimension.primeHeight.factoryValue }
    }
}

extension FontTable {
    /// The Mac defaults of Define Styles (Mac 5.x picture); Extra Math is STIX Two Math in place of MT Extra.
    public static let factoryStyles: [Style: StyleDefinition] = [
        .text: StyleDefinition("Times"), .function: StyleDefinition("Times"), .variable: StyleDefinition("Times", italic: true),
        .lcGreek: StyleDefinition("Symbol", italic: true), .ucGreek: StyleDefinition("Symbol"), .symbol: StyleDefinition("Symbol"),
        .vectorMatrix: StyleDefinition("Times", bold: true), .number: StyleDefinition("Times"),
        .extraMath: StyleDefinition("STIX Two Math"), .user1: StyleDefinition("Courier"), .user2: StyleDefinition("Times"),
    ]

    /// The fonts of these styles. Factory entries keep the standard PostScript names.
    public init(_ styles: [Style: StyleDefinition]) {
        self = .standard
        for (style, font) in styles where font != Self.factoryStyles[style] {
            specs[style] = Spec(family: font.family, bold: font.bold, italic: font.italic)
        }
    }
}

extension FontTable.Spec {
    /// The PostScript name for a family and face; a family with no italic face is slanted.
    public init(family: String, bold: Bool, italic: Bool) {
        var traits: NSFontTraitMask = []
        if bold { traits.insert(.boldFontMask) }
        if italic { traits.insert(.italicFontMask) }
        let fm = NSFontManager.shared
        if let f = fm.font(withFamily: family, traits: traits, weight: 5, size: 12) {
            let got = fm.traits(of: f)
            let slant = italic && !got.contains(.italicFontMask)
            self.init(f.fontName, slanted: slant)
            return
        }
        if let f = fm.font(withFamily: family, traits: [], weight: 5, size: 12) {
            self.init(f.fontName, slanted: italic)
            return
        }
        self.init("Times-Roman", slanted: italic)
    }
}

extension LinearLayout {
    /// The layout of an equation outside the editor: its own styles, sizes, spacing and function names, and the
    /// factory ones for what it does not say.
    public init(of equation: Equation) {
        self.init()
        fonts = FontTable(Dictionary(uniqueKeysWithValues: (equation.styles ?? [:]).compactMap { name, font in
            Style(rawValue: name).map { ($0, font) }
        }))
        if let own = equation.sizes {
            sizes = SizeTable(fullPoints: own.full, increment: own.increment)
            for (name, percent) in own.percent { if let role = SizeRole(rawValue: name) { sizes.percent[role] = percent } }
        }
        spacing = Spacing(Dictionary(uniqueKeysWithValues: (equation.spacing ?? [:]).compactMap { name, percent in
            SpacingDimension(rawValue: name).map { ($0, percent) }
        }))
        functionNames = equation.functions ?? AutoStyle.functionNames
    }
}
