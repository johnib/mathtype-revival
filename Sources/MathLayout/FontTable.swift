// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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
        return FontCache.shared.font("s|\(spec.name)|\(spec.slanted)|\(points)") {
            if spec.slanted {
                var m = CGAffineTransform(a: 1, b: 0, c: Self.slant, d: 1, tx: 0, ty: 0)
                return CTFontCreateWithName(spec.name as CFString, points, &m)
            }
            return CTFontCreateWithName(spec.name as CFString, points, nil)
        }
    }

    /// The font of one character: its Style > Other font if it has one, else its style's font.
    /// A character that font has no glyph for comes from STIX Two Math when it has one, so a
    /// math symbol never falls back to a system font of another size and weight (#162).
    public func font(for char: Char, style: Style, points: Double) -> CTFont {
        let primary = char.font.map { Self.font($0, points: points) } ?? font(for: style, points: points)
        let scalar = AutoStyle.displayScalar(char)
        guard !Self.hasGlyph(primary, scalar) else { return primary }
        let math = font(for: .extraMath, points: points)
        return Self.hasGlyph(math, scalar) ? math : primary
    }

    /// True when `font` itself (not a fallback) has a glyph for `s`.
    static func hasGlyph(_ font: CTFont, _ s: Unicode.Scalar) -> Bool {
        var chars = Array(String(Character(s)).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        return CTFontGetGlyphsForCharacters(font, &chars, &glyphs, chars.count)
    }

    /// A family with bold / italic traits. A family without an italic face is slanted.
    public static func font(_ choice: FontChoice, points: Double) -> CTFont {
        FontCache.shared.font("o|\(choice.family)|\(choice.bold)|\(choice.italic)|\(points)") {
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

    /// The launch warm-up, on a background thread (#386): a font server call that does not
    /// come back (#381) then holds up only this thread, not the menu bar icon and Cmd+E. A
    /// layout that starts before it is done makes the fonts it needs itself; the font caches
    /// hold no lock while a font is made (#381), so it never waits for the warm-up.
    /// `warm` is the work (tests block it).
    public static func warmUpAtLaunch(_ warm: @escaping @Sendable () -> Void = { warmUp() }) {
        DispatchQueue.global(qos: .utility).async(execute: warm)
    }

    /// Looks up every standard font, the math font and the fallback fonts of common
    /// scripts once, on the calling thread (#108). Each lookup asks the font server
    /// (fontd) over a synchronous XPC call; the app calls it at launch, off the main thread
    /// (`warmUpAtLaunch`), so the first equation does not pay for it, and tests call it
    /// before laying out in parallel.
    public static func warmUp(sizes: SizeTable = SizeTable()) {
        let table = FontTable.standard
        // Letters, Greek, operators, CJK, Hebrew, Arabic, non-BMP math letters, emoji: each pulls in its fallback.
        let sample = "xX0+\u{3B1}\u{3A9}\u{2211}\u{222B}\u{2192}\u{4E2D}\u{05D0}\u{0628}\u{1D538}\u{1F600}\u{2006}"
        for role in SizeRole.allCases {
            let points = sizes.points(role)
            for style in Style.allCases {
                _ = CTLineGetBoundsWithOptions(LinearLayout.line(sample, table.font(for: style, points: points)), .useGlyphPathBounds)
            }
            let mf = MathFontCache.font(size: points)
            _ = CTLineGetBoundsWithOptions(LinearLayout.line(sample, mf.ctFont), .useGlyphPathBounds)
        }
    }
}

/// CTFonts by name, traits and size, made once per process (#108): the layout asks for the
/// same few fonts for every character, and each new CTFont costs font-server lookups.
final class FontCache: @unchecked Sendable {
    static let shared = FontCache()
    /// Other sizes (Size > Other) can make many keys; start over past this many.
    static let limit = 1024
    private let lock = NSLock()
    private var fonts: [String: CTFont] = [:]

    func font(_ key: String, make: () -> CTFont) -> CTFont {
        lock.lock()
        if let f = fonts[key] { lock.unlock(); return f }
        lock.unlock()
        // Made outside the lock: two threads may both make it; the first one stored wins.
        let f = make()
        lock.lock()
        defer { lock.unlock() }
        if let existing = fonts[key] { return existing }
        if fonts.count >= Self.limit { fonts.removeAll() }
        fonts[key] = f
        return f
    }

    var count: Int { lock.lock(); defer { lock.unlock() }; return fonts.count }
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
    // Binary and relation spaces are not used in Subscript / Sub-subscript slots (#55).
    /// Each side of a binary operator (+, −, ±).
    public var binary: Double
    /// Each side of a relation (=, <, ≤, ∈). ∈ gets the same space as = (#87); see
    /// docs/reference/mathtype6-mac-ui.md section 6 for the evidence behind the value.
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
    /// Least space between the ink of an italic letter that leaves its box (f, j, V, θ) and a prime or a template next to it.
    public var inkGap: Double = 4

    // M4 templates, % of the template's slot size unless noted.
    /// Smallest big operator glyph height. The glyph is the smallest MATH variant of at
    /// least this height at the Symbol size (Sub-symbol in a script slot), so 100 keeps the
    /// nominal glyph of the 150% Symbol size.
    public var bigOperatorMinHeight: Double = 100
    /// Space before a big operator after an operand (1/2 ∫), % of the Full size: a thin space,
    /// as TeX puts between an ordinary atom and a big operator (#120).
    public var beforeBigOperator: Double = 17
    /// Space of a fraction to a name with a limit before it (lim), % of the slot size, with the thin space: TeX has 1.2 pt
    /// at each side of a fraction (\nulldelimiterspace), else a wide bar seems to touch the name (#623).
    public var fractionSide: Double = 10
    /// Space between a big operator (with its limits) and its operand.
    public var bigOperatorGap: Double = 8
    /// Baseline to baseline of pile lines (Define Spacing 1, Line spacing 150%).
    public var lineSpacing: Double = 150
    /// Baseline to baseline of matrix rows (Define Spacing 2, Matrix row spacing 150%).
    public var matrixRowSpacing: Double = 150
    /// Gap between matrix columns (Define Spacing 3, Matrix column spacing 100%).
    public var matrixColumnSpacing: Double = 100
    /// Least ink gap between pile lines and matrix rows (Define Spacing 20, 8%).
    public var minimumGap: Double = 8
    /// Gap between a character and its marks, and between a slot and its accent
    /// (Define Spacing 24, 12.5%).
    public var embellishmentGap: Double = 12.5
    /// Shortest bar over or under a character; for a narrower one the bar is as wide as its ink.
    public var shortestBar: Double = 25
    /// Box lines (Define Spacing 26, BoxStrokeThick 5%).
    public var boxStrokeThickness: Double = 5
    /// Space between the content and the box lines.
    public var boxGap: Double = 10
    /// Strike lines (Define Spacing 27, StrikeThruThick 5%).
    public var strikeThickness: Double = 5
    /// Matrix partition lines (Define Spacing 28, MatrixLineThick 5%) (#164).
    public var matrixLineThickness: Double = 5
    /// Labeled arrow length beyond the widest label, each side.
    public var labeledArrowPadding: Double = 15
    /// Shortest labeled arrow.
    public var labeledArrowMinLength: Double = 150
    /// Gap between the two arrows of a double labeled arrow.
    public var arrowStackGap: Double = 10
    /// Gap between a labeled arrow and its labels.
    public var arrowLabelGap: Double = 8
    /// Space left and right of a labeled arrow.
    public var arrowSideSpace: Double = 10

    // Define Spacing rows whose value the MATH table gives (#157). Each one scales its MATH
    // constants by (row value / factory value), so the factory values keep the MATH layout.
    /// A Define Spacing row that scales MATH table constants.
    public enum Scale: Hashable, Sendable {
        /// 4 Superscript height: superscript shift up.
        case superscriptHeight
        /// 5 Subscript depth: subscript shift down.
        case subscriptDepth
        /// 6 Sub/superscript gap: least gap between a subscript and a superscript.
        case subSupGap
        /// 7 Limit height: gap and rise of an upper limit.
        case limitHeight
        /// 8 Limit depth: gap and drop of a lower limit.
        case limitDepth
        /// 10 Numerator height: numerator shift up.
        case numeratorHeight
        /// 11 Denominator depth: denominator shift down.
        case denominatorDepth
        /// 13 Fraction bar thickness (fractions in Full and Symbol size slots).
        case fractionBarThickness
        /// 14 Subfraction bar thickness (fractions in Subscript and Sub-subscript slots).
        case subfractionBarThickness
        /// 15 Fraction gap: least gap between the bar and the numerator / denominator.
        case fractionGap
        /// 17 Operator spacing: the spaces around binary operators, relations and big operators.
        case operatorSpacing
        /// 18 Non-operator spacing: the function and punctuation spaces.
        case nonOperatorSpacing
        /// 21 Radical gap, vertical: gap between the radicand and the overbar.
        case radicalGapVertical
        /// 29 Radical stroke thickness: the overbar.
        case radicalStrokeThickness
    }
    /// Scale per row; a missing row is 1 (the factory value).
    public var scales: [Scale: Double] = [:]
    public func scale(_ s: Scale) -> Double { scales[s] ?? 1 }
    /// Define Spacing 19, Character width: space added after each character, % of the slot size
    /// (factory 0).
    public var characterWidth: Double = 0
    /// Define Spacing 25, Prime height, as a change from its factory 45%: primes move up by this
    /// % of the slot size (0 keeps the STIX prime glyph where it is).
    public var primeRaise: Double = 0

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
