import MathCore

/// Equations for the export and snapshot tests.
enum Samples {
    static func t(_ k: TemplateKind, _ slots: Slot..., in size: SizeRole = .full) -> Item {
        .template(Template(k, slots, in: size))
    }
    static func s(_ text: String) -> Slot { Slot(text: text) }
    static func s(_ items: Item...) -> Slot { Slot(items: items) }
    static func c(_ ch: Unicode.Scalar) -> Item { .char(Char(ch)) }
    static func eq(_ items: Item...) -> Equation { Equation(root: Slot(items: items)) }

    /// x² + 1/2 + √y: the on-screen check.
    static let demo = eq(c("x"), t(.superscript, s("2")), c("+"), t(.fraction, s("1"), s("2")), c("+"),
                         t(.squareRoot, s("y")))
    /// (a/b)² with a stretched fence.
    static let fencedFraction = eq(t(.parentheses, s(t(.fraction, s("a"), s("b")))), t(.superscript, s("2")))
    /// A fraction in a fraction: (1 + 1/x) / (y − 1).
    static let nestedFraction = eq(t(.fraction, s(c("1"), c("+"), t(.fraction, s("1"), s("x"))),
                                     s("y\u{2212}1")), c("="), c("z"))
    /// ∛x + √(a/b).
    static let roots = eq(t(.nthRoot, s("x"), s("3")), c("+"), t(.squareRoot, s(t(.fraction, s("a"), s("b")))))
    /// a_i² + x_j + e^{x²}: scripts and a script in a script.
    static let scripts = eq(c("a"), t(.subSuperscript, s("i"), s("2")), c("+"), c("x"), t(.subscript, s("j")),
                            c("+"), c("e"), t(.superscript, s(c("x"), t(.superscript, s("2"), in: .sub))))
    /// |z| + [m] + {k}.
    static let fences = eq(t(.absoluteValue, s("z")), c("+"), t(.brackets, s("m")), c("+"), t(.braces, s("k")))
    /// Diagonal, slash and reduced fractions.
    static let otherFractions = eq(t(.diagonalFraction, s("1"), s("4")), c("+"), t(.slashFraction, s("p"), s("q")),
                                   c("+"), t(.reducedFraction, s("1"), s("2")))
    /// Empty slots: a fraction and a superscript with nothing typed.
    static let empty = eq(c("x"), t(.superscript, Slot()), c("+"), t(.fraction, Slot(), Slot()))

    static let all: [(String, Equation)] = [
        ("demo", demo), ("fenced-fraction", fencedFraction), ("nested-fraction", nestedFraction),
        ("roots", roots), ("scripts", scripts), ("fences", fences), ("other-fractions", otherFractions),
        ("empty-slots", empty),
    ]
}
