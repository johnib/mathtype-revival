// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore
import MathExport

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

    static func ce(_ ch: Unicode.Scalar, _ e: Embellishment...) -> Item { .char(Char(ch, embellishments: e)) }
    static func tpl(_ k: TemplateKind, _ slots: [Slot], in size: SizeRole = .full, align: [HAlignment] = []) -> Item {
        .template(Template(k, slots, in: size, alignments: align))
    }

    // M4
    /// Σ_{i=1}^{n} i² = n(n+1)/2: a sum with limits under and over.
    static let sum = eq(t(.bigOperator(.sum, .underOver), s(c("i"), t(.superscript, s("2"))), s("i=1"), s("n")),
                        c("="), t(.fraction, s("n(n+1)"), s("2")))
    /// ∫_0^1 x dx + ∮_C f: integrals with limits at the script positions.
    static let integrals = eq(t(.bigOperator(.integral, .subSup), s("xdx"), s("0"), s("1")), c("+"),
                              t(.bigOperator(.contourIntegral, .sub), s("f"), s("C")), c("+"),
                              t(.bigOperator(.doubleIntegral, .under), s("g"), s("D")))
    /// ∏, ∐, ⋃, ⋂ with the five limit forms.
    static let products = eq(t(.bigOperator(.product, .none), s("a")), t(.bigOperator(.coproduct, .under), s("b"), s("k")),
                             t(.bigOperator(.union, .sub), s("A"), s("i")),
                             t(.bigOperator(.intersection, .subSup), s("B"), s("j"), s("m")))
    /// A 2x2 matrix in parentheses and a 2x3 matrix with left / center / right columns.
    static let matrix = eq(t(.parentheses, s(t(.matrix(rows: 2, columns: 2), s("a"), s("b"), s("c"), s("d")))), c("+"),
                           t(.brackets, s(tpl(.matrix(rows: 2, columns: 3), [s("1"), s("2"), s("3"), s("100"), s("200"), s("300")],
                                              align: [.left, .center, .right]))))
    /// A pile of three lines, right aligned, next to x.
    static let pile = eq(c("x"), c("="), t(.braces, s(tpl(.pile, [s("1"), s("a+b"), s("\u{2212}c")], align: [.right]))))
    /// Over-bar, double under-bar, strikes.
    static let bars = eq(t(.bar(.over), s("AB")), c("+"), t(.bar(.underDouble), s("x")), c("+"),
                         t(.bar(.strikeX), s("y")), c("+"), t(.bar(.strikeHorizontal), s("z")))
    /// Accents over and under slots, and horizontal braces.
    static let accents = eq(t(.accent(.overRightArrow), s("AB")), c("+"), t(.accent(.tilde), s("xy")), c("+"),
                            t(.accent(.hat), s("w")), c("+"), t(.accent(.underBrace), s("a+b")),
                            c("+"), t(.accent(.arc), s("PQ")))
    /// Labeled arrows: right with an upper label, harpoons with both labels.
    static let arrows = eq(c("A"), t(.labeledArrow(.right, .upper), s("f")), c("B"),
                           t(.labeledArrow(.harpoons, .both), s("k1"), s("k2")), c("C"),
                           t(.labeledArrow(.left, .lower), s("g")), c("D"))
    /// Embellished characters: x′, y″, ẋ, ÿ, x̄, v⃗, â, ñ, a struck-through q.
    static let embellishments = eq(ce("x", .prime), c(","), ce("y", .doublePrime), c(","), ce("x", .dot), c(","),
                                   ce("y", .dot2), c(","), ce("x", .overBar), c(","), ce("v", .rightArrow), c(","),
                                   ce("a", .hat), c(","), ce("n", .tilde), c(","), ce("q", .not))
    /// Boxes and the new fences: ⟨a⟩, ‖v‖, ⌊x⌋, ⌈y⌉, a one-sided brace, a full box.
    static let boxesAndFences = eq(t(.fence(open: "\u{27E8}", close: "\u{27E9}"), s("a")),
                                   t(.fence(open: "\u{2016}", close: "\u{2016}"), s("v")),
                                   t(.fence(open: "\u{230A}", close: "\u{230B}"), s("x")),
                                   t(.fence(open: "\u{2308}", close: "\u{2309}"), s("y")), c("+"),
                                   t(.box(.all), s("E")), t(.box([.bottom, .left]), s("F")),
                                   c("+"), t(.fence(open: "{", close: nil), s(t(.pile, s("1"), s("0")))))
    /// Empty M4 templates, as the editor shows them right after insertion.
    static let emptyM4 = eq(t(.bigOperator(.sum, .underOver), Slot(), Slot(size: .sub), Slot(size: .sub)), c("+"),
                            t(.matrix(rows: 2, columns: 2), Slot(), Slot(), Slot(), Slot()))

    /// lim (x→∞) of 1/x = 0, with the under-script template (Cmd+T, Control+L).
    static let limit = eq(t(.limit(.under), s("lim"), s("x\u{2192}\u{221E}")), t(.fraction, s("1"), s("x")), c("="), c("0"))

    // #69: the last palette templates.
    /// ⟨ψ|φ⟩ = 3 ⟌126 with the quotient 42.
    static let braKetLongDivision = eq(t(.braKet, s("\u{3C8}"), s("\u{3C6}")), c("+"), c("3"),
                                       t(.longDivisionWithQuotient, s("126"), s("42")))
    /// ¹⁴₆C + ²³⁸U, and a reduced diagonal fraction next to a full one.
    static let leftScripts = eq(t(.leftSubSuperscript, s("6"), s("14")), c("C"), c("+"), t(.leftSuperscript, s("238")),
                                c("U"), c("+"), t(.diagonalFraction, s("1"), s("2")), t(.reducedDiagonalFraction, s("1"), s("2")))
    /// Generic big operators: ⊕ with limits over and under, ⊗ with script limits.
    static let genericOperators = eq(t(.largeOperator(.overUnder), s("\u{2295}"), s("i=1"), s("n")), c("V"),
                                     c("+"), t(.largeOperator(.subSup), s("\u{2297}"), s("k"), s("m")), c("W"))
    /// The #69 templates right after insertion (empty slots).
    static let emptyMore = eq(t(.braKet, Slot(), Slot()), t(.longDivisionWithQuotient, Slot(), Slot()),
                              t(.leftSubSuperscript, Slot(), Slot()), c("X"), t(.largeOperator(.under), Slot(), Slot()))

    /// f′(x) f″ and an f next to a root, a bar, a box, a fraction and a subscript (#562).
    static let italicGaps = eq(ce("f", .prime), c("("), c("x"), c(")"), ce("f", .doublePrime), c("+"), c("f"), t(.squareRoot, s("x")), c("+"),
                               c("f"), t(.bar(.over), s("x")), c("+"), c("f"), t(.box(.all), s("f")), c("+"),
                               t(.fraction, s("d"), s("dx")), c("f"), t(.fraction, s("dy"), s("dx")), c("+"),
                               c("x"), t(.subscript, s("j")), c("f"), c("+"), ce("\u{3B8}", .prime), t(.squareRoot, s("2")), c("j"))

    /// Each way to make a prime (#602), one line each: the ' key, the palette, TeX, and a ' of its own as in an old
    /// equation. The lines look the same: f′(x) f″(x) f‴ sin′x (a)′ g₁′ and a prime after a fence.
    static let primes: Equation = {
        func typed(_ text: String, after items: [Item] = []) -> [Item] {
            var e = EditorState(equation: Equation(root: Slot(items: items)))
            e.insert(text: text)
            return e.equation.root.items
        }
        let g = c("g"), one = t(.subscript, Slot(text: "1", size: .sub)), fence = t(.parentheses, s("x")), x = s("(x)").items
        let key = [typed("f'(x)"), typed("f''(x)"), typed("f'''"), typed("sin'x"), typed("(a)'"), typed("'", after: [g, one]), typed("''", after: [fence])]
        let palette = [[ce("f", .prime)] + x, [ce("f", .doublePrime)] + x, [ce("f", .triplePrime)], [c("s"), c("i"), ce("n", .prime), c("x")],
                       [c("("), c("a"), ce(")", .prime)], key[5], key[6]] // no mark goes on a template
        let tex = ["f'(x)", "f''(x)", "f'''", "\\sin' x", "(a)'", "g_{1}'", "\\left(x\\right)''"].map { TeXReader.items($0) ?? [] }
        let old = [s("f'(x)").items, s("f''(x)").items, s("f'''").items, s("sin'x").items, s("(a)'").items, [g, one, c("'")], [fence, c("'"), c("'")]]
        return eq(.template(Template(.matrix(rows: 4, columns: 7), [key, palette, tex, old].flatMap { $0 }.map { Slot(items: $0) })))
    }()

    // #512: right-to-left text.
    private static func words(_ s: String) -> [Item] { s.unicodeScalars.map { .char(Char($0, style: .text)) } }
    private static func cases(_ rows: [Item]...) -> Item {
        let pile = Template(kind: .pile, slots: rows.map { Slot(items: $0) }, alignments: [.left])
        return t(.fence(open: "{", close: nil), s(.template(pile)))
    }
    /// |x| = { x, אם x ≥ 0; −x, אחרת, then text with vowel points, a number, a Latin word and punctuation.
    static let hebrew = Equation(root: Slot(items: [
        t(.absoluteValue, s("x")), c("="),
        cases(s("x,").items + words(" אם ") + s("x\u{2265}0").items, s("\u{2212}x,").items + words(" אחרת")),
    ] + words("  שָׁלוֹם 12 (abc), גד.")))
    /// n = { 0, إذا x = 1; 1, غير ذلك, then text with a letter in red and a number.
    static let arabic: Equation = {
        var text = words("بيت سلام ١٢")
        text[1] = .char(Char("\u{64A}", style: .text, color: EquationColor(red: 255, green: 0, blue: 0)))
        let rows = cases(s("0,").items + words(" إذا ") + s("x=1").items, s("1,").items + words(" غير ذلك"))
        return Equation(root: Slot(items: [c("n"), c("="), rows] + words("  ") + text))
    }()

    static let all: [(String, Equation)] = [
        ("rtl-hebrew", hebrew), ("rtl-arabic", arabic),
        ("more-braket-longdiv", braKetLongDivision), ("more-left-scripts", leftScripts),
        ("more-generic-operators", genericOperators), ("more-empty", emptyMore),
        ("italic-gaps", italicGaps), ("primes", primes), ("m4-limit", limit),
        ("m4-sum", sum), ("m4-integrals", integrals), ("m4-products", products), ("m4-matrix", matrix),
        ("m4-pile", pile), ("m4-bars", bars), ("m4-accents", accents), ("m4-arrows", arrows),
        ("m4-embellishments", embellishments), ("m4-boxes-fences", boxesAndFences), ("m4-empty", emptyM4),
        ("demo", demo), ("fenced-fraction", fencedFraction), ("nested-fraction", nestedFraction),
        ("roots", roots), ("scripts", scripts), ("fences", fences), ("other-fractions", otherFractions),
        ("empty-slots", empty),
    ]
}
