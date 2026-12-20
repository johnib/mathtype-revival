import CoreText
import Foundation
import MathCore

/// The font for each style. This is the only place that names fonts.
/// Defaults from docs/spec.md: Text, Function, Number = Times; Variable = Times italic;
/// L.C. Greek = Symbol italic; U.C. Greek and Symbol = Symbol; Vector-Matrix = Times bold;
/// Extra Math = STIX Two Math (free, in place of MT Extra).
public struct FontTable: Sendable {
    public struct Spec: Equatable, Sendable {
        /// PostScript name.
        public var name: String
        /// Slant a plain font (Symbol has no italic face).
        public var slanted: Bool
        public init(_ name: String, slanted: Bool = false) { self.name = name; self.slanted = slanted }
    }

    public var specs: [Style: Spec]

    public static let standard = FontTable(specs: [
        .text: Spec("Times-Roman"),
        .function: Spec("Times-Roman"),
        .number: Spec("Times-Roman"),
        .variable: Spec("Times-Italic"),
        .lcGreek: Spec("Symbol", slanted: true),
        .ucGreek: Spec("Symbol"),
        .symbol: Spec("Symbol"),
        .vectorMatrix: Spec("Times-Bold"),
        .extraMath: Spec("STIXTwoMath-Regular"),
        .user1: Spec("Courier"),
        .user2: Spec("Times-Roman"),
    ])

    /// Slant for `slanted` fonts, as tan(angle). About 14 degrees, like Times Italic.
    public static let slant: CGFloat = 0.25

    public init(specs: [Style: Spec]) { self.specs = specs }

    public func font(for style: Style, points: Double) -> CTFont {
        let spec = specs[style] ?? Spec("Times-Roman")
        if spec.slanted {
            var m = CGAffineTransform(a: 1, b: 0, c: Self.slant, d: 1, tx: 0, ty: 0)
            return CTFontCreateWithName(spec.name as CFString, points, &m)
        }
        return CTFontCreateWithName(spec.name as CFString, points, nil)
    }

    /// The font of one character: its Style > Other font if it has one, else its style's font.
    public func font(for char: Char, style: Style, points: Double) -> CTFont {
        guard let choice = char.font else { return font(for: style, points: points) }
        return Self.font(choice, points: points)
    }

    /// A family with bold / italic traits. A family without an italic face is slanted.
    public static func font(_ choice: FontChoice, points: Double) -> CTFont {
        var traits: CTFontSymbolicTraits = []
        if choice.bold { traits.insert(.traitBold) }
        if choice.italic { traits.insert(.traitItalic) }
        let base = CTFontCreateWithName(choice.family as CFString, points, nil)
        if traits.isEmpty { return base }
        if let f = CTFontCreateCopyWithSymbolicTraits(base, points, nil, traits, traits) { return f }
        var m = CGAffineTransform(a: 1, b: 0, c: choice.italic ? slant : 0, d: 1, tx: 0, ty: 0)
        return CTFontCreateCopyWithAttributes(base, points, &m, nil)
    }
}

/// All spacing numbers of the layout, in one table, in percent of a point size.
/// Phase 4 tunes them against the reference machine (issue #6).
///
/// The vertical template metrics (shifts, gaps, rule thickness, axis) come
/// from the STIX Two Math MATH constants at the slot's size; this table holds
/// only what the MATH table does not give, plus MathType values from Define
/// Spacing (docs/reference/mathtype6-mac-ui.md section 6) where they apply.
public struct Spacing: Equatable, Sendable {
    // Between items, % of the Full size. Placeholders until the 6.7h values are known.
    /// Each side of a binary operator (+, −, ±).
    public var binary: Double
    /// Each side of a relation (=, <, ≤).
    public var relation: Double
    /// Between a function name and its argument (sin x).
    public var functionArgument: Double
    /// After a comma or semicolon.
    public var punctuation: Double

    // Templates, % of the template's slot size.
    /// Fraction bar overhang on each side (Define Spacing 12, FractBarOver 8%).
    public var fractionBarOverhang: Double = 8
    /// A Full fraction (Cmd+F) uses the MATH display-style shifts and gaps; a
    /// reduced fraction uses the text-style ones.
    public var fullFractionUsesDisplayGaps: Bool = true
    /// Space each side of the slash in a slash fraction.
    public var slashGap: Double = 4
    /// Space between the radical sign and the radicand, and after the radicand
    /// (Define Spacing 22, HorizRadGap 8%).
    public var radicalHorizontalGap: Double = 8
    /// Fence height beyond the content ink, above and below (Define Spacing 16, FenceOver 8%).
    public var fenceOverhang: Double = 8
    /// Space between a fence and its content.
    public var fenceGap: Double = 4

    // Empty slot (dotted box), % of the slot size.
    public var emptySlotWidth: Double = 55
    public var emptySlotHeight: Double = 70
    /// Space left and right of the dotted box inside the slot width.
    public var emptySlotInset: Double = 6

    public static let standard = Spacing(binary: 17, relation: 22, functionArgument: 17, punctuation: 17)

    public init(binary: Double, relation: Double, functionArgument: Double, punctuation: Double) {
        self.binary = binary
        self.relation = relation
        self.functionArgument = functionArgument
        self.punctuation = punctuation
    }
}
