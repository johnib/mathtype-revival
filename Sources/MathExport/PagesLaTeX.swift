import MathCore

/// LaTeX for Pages' Insert > Equation dialog (the native-equation fallback, #130). Pages
/// takes only a subset of LaTeX: a symbol whose command it does not take is written as the
/// Unicode character; anything else it does not take is named, so the fallback can refuse
/// with a clear message instead of failing in the dialog. Copy as LaTeX keeps the full commands.
public enum PagesLaTeX {
    public struct Result: Equatable, Sendable {
        public var latex: String
        /// Control words in `latex` that Pages does not take (sorted, no duplicates).
        public var unsupported: [String]
    }

    /// Commands Pages' equation dialog rejects. Measured on screen (docs/phase3-results.md, #130).
    public static let unsupportedCommands: Set<String> = [
        // unicode-math / stix2 names (PR #129)
        "hrectangle", "parallelogram", "adots", "nwsearrow", "neswarrow", "carriagereturn",
        "rightarrowshortleftarrow", "shortrightarrowleftarrow", "rightharpoonupdash", "dashrightharpoondown",
        // ƛ, built from primitives
        "mathchar", "mkern",
    ]

    /// `unsupported`: the commands to avoid (tests pass their own).
    public static func make(_ equation: Equation, unsupported: Set<String> = unsupportedCommands) -> Result {
        let latex = LaTeXWriter.latex(equation.root, avoiding: unsupported)
        let bad = Set(LaTeXWriter.controlWords(in: latex)).intersection(unsupported)
        return Result(latex: latex, unsupported: bad.sorted())
    }

    /// Symbols that fall back to their character (for tests).
    static var unicodeFallbackSamples: [Unicode.Scalar] {
        LaTeXWriter.symbols.filter { !unsupportedCommands.isDisjoint(with: LaTeXWriter.controlWords(in: $0.value)) }
            .map(\.key).sorted { $0.value < $1.value }
    }

    /// A template whose LaTeX uses an unsupported command (for tests), if any.
    static var unsupportedTemplateSample: (kind: TemplateKind, command: String)? {
        for k in TemplateKind.allCases {
            let r = make(Equation(root: Slot(items: [.template(Template(k))])))
            if let c = r.unsupported.first { return (k, c) }
        }
        return nil
    }
}
