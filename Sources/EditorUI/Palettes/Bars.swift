// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// The small bar and the tabbed bar (docs/reference/mathtype6-mac-ui.md section 3).
///
/// Large-bar cells are whole expressions (√(a²+b²)…). They insert their expression
/// (BarExpressions.swift); a cell without one is `.pending`.
enum Bars {
    typealias I = PaletteIcon
    typealias S = PaletteCatalog

    /// A cell that inserts its expression when `BarExpressions` can build it (#44),
    /// else a `.pending` placeholder.
    static func expr(_ id: String, _ name: String, _ icon: I) -> PaletteItem {
        PaletteItem(name, icon, BarExpressions.items(for: id) != nil ? .expression(id) : .pending("expression." + id))
    }

    static func cmd(_ name: String, _ icon: I, _ c: EditorCommand) -> PaletteItem {
        PaletteItem(name, icon, .command(c))
    }

    static func sym(_ c: Unicode.Scalar, _ name: String, style: Style? = nil, icon: I? = nil) -> PaletteItem {
        PaletteItem(name, icon ?? .text(String(c)), .insert(c, style: style))
    }

    // MARK: Small bar (18 cells, Verified)

    static let smallBar: [PaletteItem] = [
        S.greek("π", "Pi"), S.greek("θ", "Theta"),
        sym("∞", "Infinity", style: .symbol), sym("∈", "Element of"), sym("→", "Right arrow"),
        sym("∂", "Partial differential", style: .symbol), sym("≤", "Less than or equal to"),
        sym("≠", "Not equal to"), sym("±", "Plus or minus"),
        cmd("Parentheses", .fence("(", ")", .slot), .parentheses),
        cmd("Brackets", .fence("[", "]", .slot), .brackets),
        cmd("Braces", .fence("{", "}", .slot), .braces),
        cmd("Full-size fraction", .fraction(.slot, .slot, reduced: false), .fraction),
        cmd("Summation, upper and lower limits", .limits(.text("∑"), over: .slot, under: .slot), .sumWithLimits),
        cmd("Square root", .radical(index: nil, .slot), .squareRoot),
        cmd("Superscript", .scripts(.slot, sup: .slot, sub: nil, pre: false), .superscript),
        cmd("Subscript", .scripts(.slot, sup: nil, sub: .slot, pre: false), .subscript),
        cmd("Subscript and superscript", .scripts(.slot, sup: .slot, sub: .slot, pre: false), .subSuperscript),
    ]

    // MARK: Icons for expressions

    static func v(_ s: String) -> I { .italic(s) }
    static func sq(_ base: I, _ e: String = "2") -> I { .scripts(base, sup: .text(e), sub: nil, pre: false) }
    static func sb(_ base: I, _ s: I) -> I { .scripts(base, sup: nil, sub: s, pre: false) }
    static func frac(_ n: I, _ d: I) -> I { .fraction(n, d, reduced: false) }
    static func row(_ items: I...) -> I { .row(items) }

    static let discriminant = I.radical(index: nil, row(sq(v("b")), .text("−4"), v("ac")))

    // MARK: Tabs

    static let tabs: [BarTab] = [algebra, derivs, statistics, matricesTab, sets, trig, geometry,
                                 BarTab(name: "Tab 8", confidence: .inferred, large: [], small: []),
                                 BarTab(name: "Tab 9", confidence: .inferred, large: [], small: [])]

    static let algebra = BarTab(name: "Algebra", confidence: .verified, large: [
        expr("pythagoras", "Square root of a² + b²", .radical(index: nil, row(sq(v("a")), .text("+"), sq(v("b"))))),
        expr("limit", "Limit as x approaches infinity", .limits(.text("lim"), over: nil, under: row(v("x"), .text("→∞")))),
        expr("discriminant", "Square root of b² − 4ac", discriminant),
        expr("quadratic", "Quadratic formula", frac(row(.text("−"), v("b"), .text("±"), discriminant), row(.text("2"), v("a")))),
        expr("binomial", "Binomial coefficient n!/(r!(n−r)!)", frac(row(v("n"), .text("!")),
                                                                   row(v("r"), .text("!("), v("n"), .text("−"), v("r"), .text(")!")))),
        expr("half", "One half", frac(.text("1"), .text("2"))),
    ], small: [
        sym("ℤ", "Integers", style: .extraMath), sym("𝕜", "Double-struck k", style: .extraMath),
        sym("𝔽", "Double-struck F", style: .extraMath), sym("𝕊", "Double-struck S", style: .extraMath),
        sym("𝔄", "Fraktur A", style: .extraMath), sym("𝔐", "Fraktur M", style: .extraMath),
        sym("⊸", "Multimap"), sym("⊗", "Circled times"), sym("⊕", "Circled plus"),
        sym("◁", "Left triangle"), sym("▷", "Right triangle"),
        expr("unitInterval", "Closed interval [0,1]", .text("[0,1]")),
        sym("∞", "Infinity", style: .symbol),
        expr("root2", "Square root of 2", .radical(index: nil, .text("2"))),
    ])

    static func d(_ top: I, _ bottom: I) -> I { frac(top, bottom) }

    static let derivs = BarTab(name: "Derivs", confidence: .inferred, large: [
        expr("dydx", "dy/dx", d(row(v("dy")), row(v("dx")))),
        expr("DeltaYX", "Δy/Δx", d(row(.text("Δ"), v("y")), row(.text("Δ"), v("x")))),
        expr("deltaYX", "δy/δx", d(row(.italic("δ"), v("y")), row(.italic("δ"), v("x")))),
        expr("partial2", "Second partial derivative ∂²Ω/∂u²", d(row(sq(.text("∂")), .text("Ω")), row(.text("∂"), sq(v("u"))))),
    ], small: [
        expr("dx", "dx", v("dx")), expr("dy", "dy", v("dy")),
        expr("partialX", "∂x", row(.text("∂"), v("x"))), expr("partialY", "∂y", row(.text("∂"), v("y"))),
        sym("ℝ", "Real numbers", style: .extraMath),
        expr("xDoubleDot", "x with double dot", .accent(v("x"), "¨", below: false, stretch: false)),
        expr("xTripleDot", "x with triple dot", .accent(v("x"), "⃛", below: false, stretch: false)),
    ])

    static func sumI(_ body: I) -> I {
        row(.limits(.text("∑"), over: v("n"), under: row(v("i"), .text("=1"))), body)
    }

    static let statistics = BarTab(name: "Statistics", confidence: .inferred, large: [
        expr("sumX", "Sum of xᵢ, i = 1 to n", sumI(sb(v("x"), v("i")))),
        expr("sumX2", "Sum of xᵢ²", row(.text("∑"), .scripts(v("x"), sup: .text("2"), sub: v("i"), pre: false))),
        expr("sumXY", "Sum of xᵢyᵢ", row(.text("∑"), sb(v("x"), v("i")), sb(v("y"), v("i")))),
        expr("sumDev", "Sum of squared deviations", row(.text("∑"), sq(.fence("(", ")", row(sb(v("x"), v("i")), .text("−"), .lines(v("x"), .over)))))),
        expr("sample", "Sample X₁,…,Xₙ", row(sb(v("X"), .text("1")), .text(",…,"), sb(v("X"), v("n")))),
        expr("zScore", "Standard score (x−μ)/σ", frac(row(v("x"), .text("−"), .italic("μ")), .italic("σ"))),
    ], small: [
        expr("muX", "μ sub X", sb(.italic("μ"), v("X"))), expr("sigmaX", "σ sub X", sb(.italic("σ"), v("X"))),
        expr("varX", "σ² sub X", .scripts(.italic("σ"), sup: .text("2"), sub: v("X"), pre: false)),
        expr("xBarUpper", "X bar", .lines(v("X"), .over)), expr("yBarUpper", "Y bar", .lines(v("Y"), .over)),
        expr("xBar", "x bar", .lines(v("x"), .over)),
    ])

    /// a with a subscript: digits upright, letters italic (a₁₁, a₁ₙ, aₘ₁).
    static func a(_ i: String) -> I {
        var runs: [(letters: Bool, text: String)] = []
        for ch in i {
            if let last = runs.last, last.letters == ch.isLetter { runs[runs.count - 1].text.append(ch) }
            else { runs.append((ch.isLetter, String(ch))) }
        }
        let parts: [I] = runs.map { $0.letters ? v($0.text) : .text($0.text) }
        return sb(v("a"), parts.count == 1 ? parts[0] : .row(parts))
    }
    static func pm(_ rows: [[I]]) -> I { .fence("(", ")", .matrix(rows)) }

    static let matricesTab = BarTab(name: "Matrices", confidence: .inferred, large: [
        expr("matrix2", "2 by 2 matrix aᵢⱼ", pm([[a("11"), a("12")], [a("21"), a("22")]])),
        expr("matrix3", "3 by 3 matrix aᵢⱼ", pm([[a("11"), a("12"), a("13")], [a("21"), a("22"), a("23")],
                                                  [a("31"), a("32"), a("33")]])),
        expr("matrixMN", "m by n matrix", pm([[a("11"), .text("⋯"), a("1n")], [.text("⋮"), .text("⋱"), .text("⋮")],
                                              [a("m1"), .text("⋯"), a("mn")]])),
        expr("identity2", "2 by 2 identity matrix", pm([[.text("1"), .text("0")], [.text("0"), .text("1")]])),
    ], small: [
        sym("…", "Horizontal ellipsis"), sym("⋯", "Math-axis ellipsis"), sym("⋮", "Vertical ellipsis"),
        sym("⋰", "Up-right diagonal ellipsis"), sym("⋱", "Down-right diagonal ellipsis"),
    ])

    // Sets, Trig and Geometry: best guess, not verified on 6.7h. No public 6.x, 5.x or
    // 7.x picture or list shows these tabs (docs/reference/mathtype6-mac-ui.md section 3
    // and "Best-guess values"). Built like the Verified Algebra tab: 6 expressions in the
    // large bar, the subject's symbols (from the symbol palettes, same styles) in the small bar.

    static let sets = BarTab(name: "Sets", confidence: .bestGuess, large: [
        expr("setBuilder", "Set builder {x | x ∈ A}", .fence("{", "}", row(v("x"), .text("|"), v("x"), .text("∈"), v("A")))),
        expr("unionAB", "A ∪ B", row(v("A"), .text("∪"), v("B"))),
        expr("intersectionAB", "A ∩ B", row(v("A"), .text("∩"), v("B"))),
        expr("complement", "A complement", .scripts(v("A"), sup: .text("c"), sub: nil, pre: false)),
        expr("unionFamily", "Union of Aᵢ, i = 1 to n",
             row(.limits(.text("⋃"), over: v("n"), under: row(v("i"), .text("=1"))), sb(v("A"), v("i")))),
        expr("intersectionFamily", "Intersection of Aᵢ, i = 1 to n",
             row(.limits(.text("⋂"), over: v("n"), under: row(v("i"), .text("=1"))), sb(v("A"), v("i")))),
    ], small: [
        sym("∅", "Empty set"), sym("∈", "Element of"), sym("∉", "Not an element of"),
        sym("⊂", "Subset of"), sym("⊃", "Superset of"),
        sym("⊆", "Subset of or equal to"), sym("⊇", "Superset of or equal to"),
        sym("∪", "Union"), sym("∩", "Intersection"),
        sym("ℕ", "Natural numbers", style: .extraMath), sym("ℤ", "Integers", style: .extraMath),
        sym("ℚ", "Rational numbers", style: .extraMath), sym("ℝ", "Real numbers", style: .extraMath),
        sym("ℂ", "Complex numbers", style: .extraMath),
    ])

    static let trig = BarTab(name: "Trig", confidence: .bestGuess, large: [
        expr("pythagoreanIdentity", "sin²θ + cos²θ = 1",
             row(sq(.text("sin")), .italic("θ"), .text("+"), sq(.text("cos")), .italic("θ"), .text("=1"))),
        expr("tanIdentity", "tan θ = sin θ / cos θ", row(.text("tan"), .italic("θ"), .text("="),
                                                         frac(row(.text("sin"), .italic("θ")), row(.text("cos"), .italic("θ"))))),
        expr("sinSum", "sin(α + β)", row(.text("sin"), .fence("(", ")", row(.italic("α"), .text("+"), .italic("β"))))),
        expr("arcsin", "Inverse sine sin⁻¹x", row(sq(.text("sin"), "−1"), v("x"))),
        expr("lawOfCosines", "Law of cosines c² = a² + b² − 2ab cos C",
             row(sq(v("c")), .text("="), sq(v("a")), .text("+"), sq(v("b")), .text("−2"), v("ab"), .text("cos"), v("C"))),
        expr("doubleAngle", "sin 2θ = 2 sin θ cos θ",
             row(.text("sin2"), .italic("θ"), .text("=2sin"), .italic("θ"), .text("cos"), .italic("θ"))),
    ], small: [
        expr("sin", "sin", .text("sin")), expr("cos", "cos", .text("cos")), expr("tan", "tan", .text("tan")),
        expr("cot", "cot", .text("cot")), expr("sec", "sec", .text("sec")), expr("csc", "csc", .text("csc")),
        S.greek("θ", "Theta"), S.greek("φ", "Phi"), S.greek("α", "Alpha"), S.greek("β", "Beta"),
        sym("°", "Degree", style: .symbol),
    ])

    static let geometry = BarTab(name: "Geometry", confidence: .bestGuess, large: [
        expr("segmentAB", "Segment AB", .lines(v("AB"), .over)),
        expr("rayAB", "Ray AB", .accent(v("AB"), "→", below: false, stretch: true)),
        expr("lineAB", "Line AB", .accent(v("AB"), "↔", below: false, stretch: true)),
        expr("arcAB", "Arc AB", .accent(v("AB"), "⌢", below: false, stretch: true)),
        expr("triangleABC", "Triangle ABC", row(.text("△"), v("ABC"))),
        expr("angleABC", "Angle ABC", row(.text("∠"), v("ABC"))),
    ], small: [
        sym("∠", "Angle", style: .symbol), sym("∡", "Measured angle", style: .extraMath),
        sym("△", "Triangle", style: .extraMath), sym("⊥", "Perpendicular", style: .symbol),
        sym("∥", "Parallel to", style: .extraMath), sym("≅", "Approximately equal to"), sym("∼", "Similar to"),
        sym("°", "Degree", style: .symbol), sym("○", "Circle", style: .extraMath),
        sym("□", "Square", style: .extraMath), sym("▱", "Parallelogram", style: .extraMath),
    ])
}
