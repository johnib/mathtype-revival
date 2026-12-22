// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// The equations that tabbed-bar cells insert (#44), built from the editor's
/// templates (M2 and M4). A cell without an entry here stays `.pending`.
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
    /// A Math-style character with marks (x̄, ẍ).
    static func e(_ c: Unicode.Scalar, _ marks: Embellishment...) -> Item { .char(Char(c, embellishments: marks)) }
    /// a with a subscript (a₁₁, aₘₙ).
    static func a(_ i: String) -> [Item] { m("a") + [sub(m(i))] }
    /// A matrix in parentheses, cells row by row.
    static func pmatrix(_ rows: [[[Item]]]) -> Item {
        let t = Template(.matrix(rows: rows.count, columns: rows[0].count), rows.flatMap { $0 }.map(slot))
        return paren([.template(t)])
    }
    static func sumIToN(_ body: [Item]) -> Item { t(.bigOperator(.sum, .underOver), body, m("i=1"), m("n")) }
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
        "limit": [t(.limit(.under), m("lim"), m("x→∞"))],

        // Derivs
        "dydx": [frac(m("dy"), m("dx"))],
        "DeltaYX": [frac(m("Δy"), m("Δx"))],
        "deltaYX": [frac(m("δy"), m("δx"))],
        "partial2": [frac([sym("∂"), squared] + m("Ω"), [sym("∂")] + m("u") + [squared])],
        "dx": m("dx"), "dy": m("dy"),
        "partialX": [sym("∂")] + m("x"), "partialY": [sym("∂")] + m("y"),
        "xDoubleDot": [e("x", .dot2)], "xTripleDot": [e("x", .dot3)],

        // Statistics
        "sumX": [sumIToN(m("x") + [sub(m("i"))])],
        "sumDev": [sym("∑"), paren(m("x") + [sub(m("i"))] + m("−") + [e("x", .overBar)]), squared],
        "xBarUpper": [e("X", .overBar)], "yBarUpper": [e("Y", .overBar)], "xBar": [e("x", .overBar)],
        "sumX2": [sym("∑")] + m("x") + [subSup(m("i"), m("2"))],
        "sumXY": [sym("∑")] + m("x") + [sub(m("i"))] + m("y") + [sub(m("i"))],
        "sample": m("X") + [sub(m("1"))] + m(",…,X") + [sub(m("n"))],
        // Matrices
        "matrix2": [pmatrix([[a("11"), a("12")], [a("21"), a("22")]])],
        "matrix3": [pmatrix([[a("11"), a("12"), a("13")], [a("21"), a("22"), a("23")], [a("31"), a("32"), a("33")]])],
        "matrixMN": [pmatrix([[a("11"), m("⋯"), a("1n")], [m("⋮"), m("⋱"), m("⋮")], [a("m1"), m("⋯"), a("mn")]])],
        "identity2": [pmatrix([[m("1"), m("0")], [m("0"), m("1")]])],

        "zScore": [frac(m("x−μ"), m("σ"))],
        "muX": m("μ") + [sub(m("X"))],
        "sigmaX": m("σ") + [sub(m("X"))],
        "varX": m("σ") + [subSup(m("X"), m("2"))],

        // Sets, Trig, Geometry: best guess, not verified on 6.7h (MathType defaults not
        // found in any public source; see docs/reference/mathtype6-mac-ui.md).
        "setBuilder": [t(.braces, m("x|x∈A"))],
        "unionAB": m("A∪B"),
        "intersectionAB": m("A∩B"),
        "complement": m("A") + [sup(m("c"))],
        "unionFamily": [t(.bigOperator(.union, .underOver), m("A") + [sub(m("i"))], m("i=1"), m("n"))],
        "intersectionFamily": [t(.bigOperator(.intersection, .underOver), m("A") + [sub(m("i"))], m("i=1"), m("n"))],
        "pythagoreanIdentity": m("sin") + [squared] + m("θ+cos") + [squared] + m("θ=1"),
        "tanIdentity": m("tanθ=") + [frac(m("sinθ"), m("cosθ"))],
        "sinSum": m("sin") + [paren(m("α+β"))],
        "arcsin": m("sin") + [sup(m("−1"))] + m("x"),
        "lawOfCosines": m("c") + [squared] + m("=a") + [squared] + m("+b") + [squared] + m("−2abcosC"),
        "doubleAngle": m("sin2θ=2sinθcosθ"),
        "sin": m("sin"), "cos": m("cos"), "tan": m("tan"), "cot": m("cot"), "sec": m("sec"), "csc": m("csc"),
        "segmentAB": [t(.bar(.over), m("AB"))],
        "rayAB": [t(.accent(.overRightArrow), m("AB"))],
        "lineAB": [t(.accent(.overDoubleArrow), m("AB"))],
        "arcAB": [t(.accent(.arc), m("AB"))],
        "triangleABC": [sym("△", .extraMath)] + m("ABC"),
        "angleABC": [sym("∠")] + m("ABC"),
    ]

    static func items(for id: String) -> [Item]? { catalog[id] }
}
