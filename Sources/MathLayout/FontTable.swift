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
}

/// Space between items, in percent of the full size. Placeholder values until the
/// MathType 6.7h Define Spacing values are known (issue #6).
public struct Spacing: Equatable, Sendable {
    /// Each side of a binary operator (+, −, ±).
    public var binary: Double
    /// Each side of a relation (=, <, ≤).
    public var relation: Double
    /// Between a function name and its argument (sin x).
    public var functionArgument: Double
    /// After a comma or semicolon.
    public var punctuation: Double

    public static let standard = Spacing(binary: 17, relation: 22, functionArgument: 17, punctuation: 17)

    public init(binary: Double, relation: Double, functionArgument: Double, punctuation: Double) {
        self.binary = binary
        self.relation = relation
        self.functionArgument = functionArgument
        self.punctuation = punctuation
    }
}
