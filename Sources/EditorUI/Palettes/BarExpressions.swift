import MathCore

/// The equations that tabbed-bar cells insert (#44), built from the M2 templates.
/// Cells whose expression needs a template the editor does not have yet (limits
/// under an operator, sums with limits, bars, embellishments, matrices) are not
/// here and stay `.pending`.
enum BarExpressions {
    // MARK: Builders

    /// Math-style characters.
    static func m(_ s: String) -> [Item] { s.unicodeScalars.map { .char(Char($0)) } }
    static func slot(_ items: [Item]) -> Slot { Slot(items: items) }
    static func t(_ kind: TemplateKind, _ slots: [Item]...) -> Item {
        .template(Template(kind, slots.map(slot)))
    }
    static func sup(_ s: [Item]) -> Item { t(.superscript, s) }
    static func sub(_ s: [Item]) -> Item { t(.subscript, s) }
    static func subSup(_ b: [Item], _ p: [Item]) -> Item { t(.subSuperscript, b, p) }
    static func frac(_ n: [Item], _ d: [Item]) -> Item { t(.fraction, n, d) }
    static func sqrt(_ s: [Item]) -> Item { t(.squareRoot, s) }
    static func paren(_ s: [Item]) -> Item { t(.parentheses, s) }
    /// A symbol character in its own style (Symbol for ∑ ∂ ∞, like the palettes).
    static func sym(_ c: Unicode.Scalar, _ style: Style = .symbol) -> Item { .char(Char(c, style: style)) }
    static let squared = sup(m("2"))
    static let discriminant = sqrt(m("b") + [squared] + m("−4ac"))

    // MARK: Catalog (key: the cell id after "expression.")

    static let catalog: [String: [Item]] = [
        // Algebra (Verified contents)
        "pythagoras": [sqrt(m("a") + [squared] + m("+b") + [squared])],
        "discriminant": [discriminant],
        "quadratic": [frac(m("−b±") + [discriminant], m("2a"))],
        "binomial": [frac(m("n!"), m("r!") + [paren(m("n−r"))] + m("!"))],
        "half": [frac(m("1"), m("2"))],
        "unitInterval": [t(.brackets, m("0,1"))],
        "root2": [sqrt(m("2"))],

        // Derivs
        "dydx": [frac(m("dy"), m("dx"))],
        "DeltaYX": [frac(m("Δy"), m("Δx"))],
        "deltaYX": [frac(m("δy"), m("δx"))],
        "partial2": [frac([sym("∂"), squared] + m("Ω"), [sym("∂")] + m("u") + [squared])],
        "dx": m("dx"), "dy": m("dy"),
        "partialX": [sym("∂")] + m("x"), "partialY": [sym("∂")] + m("y"),

        // Statistics
        "sumX2": [sym("∑")] + m("x") + [subSup(m("i"), m("2"))],
        "sumXY": [sym("∑")] + m("x") + [sub(m("i"))] + m("y") + [sub(m("i"))],
        "sample": m("X") + [sub(m("1"))] + m(",…,X") + [sub(m("n"))],
        "zScore": [frac(m("x−μ"), m("σ"))],
        "muX": m("μ") + [sub(m("X"))],
        "sigmaX": m("σ") + [sub(m("X"))],
        "varX": m("σ") + [subSup(m("X"), m("2"))],

        // Sets, Trig, Geometry: our placeholder contents (MathType defaults Unknown).
        "setBuilder": [t(.braces, m("x|x∈A"))],
        "unionAB": m("A∪B"),
        "intersectionAB": m("A∩B"),
        "complement": m("A") + [sup(m("c"))],
        "pythagoreanIdentity": m("sin") + [squared] + m("θ+cos") + [squared] + m("θ=1"),
        "tanIdentity": m("tanθ=") + [frac(m("sinθ"), m("cosθ"))],
        "sinSum": m("sin") + [paren(m("α+β"))],
        "sin": m("sin"), "cos": m("cos"), "tan": m("tan"), "cot": m("cot"), "sec": m("sec"), "csc": m("csc"),
        "triangleABC": [sym("△", .extraMath)] + m("ABC"),
        "angleABC": [sym("∠")] + m("ABC"),
    ]

    static func items(for id: String) -> [Item]? { catalog[id] }
}
