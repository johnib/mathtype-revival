import MathCore

/// LaTeX for Pages' Insert > Equation dialog (the native-equation fallback, #130). Pages
/// takes only part of LaTeX (measured on screen, docs/phase3-results.md): rejected
/// constructs are rewritten to ones Pages takes where an exact rewrite exists; the rest are
/// named, so the fallback refuses with a clear message instead of failing in the dialog.
/// Copy as LaTeX keeps the full commands.
public enum PagesLaTeX {
    public struct Result: Equatable, Sendable {
        public var latex: String
        /// Control words in `latex` that Pages does not take (sorted, no duplicates).
        public var unsupported: [String]
    }

    /// Rewrites, in order, of exact text the writer produces.
    public static let substitutions: [(from: String, to: String)] = [
        // ⟦ ⟧: Pages has no \llbracket; two brackets pulled together look the same.
        ("\\left\\llbracket", "\\left[\\!\\left["), ("\\right\\rrbracket", "\\right]\\!\\right]"),
        ("\\llbracket", "[\\!["), ("\\rrbracket", "]\\!]"),
    ]

    /// Control words Pages rejects with no rewrite above.
    public static let unsupportedCommands: Set<String> = [
        "hrectangle", "parallelogram", "adots", "nwsearrow", "neswarrow", "carriagereturn",
        "rightarrowshortleftarrow", "shortrightarrowleftarrow", "rightharpoonupdash", "dashrightharpoondown",
        "mathchar", "mkern", "overbracket", "underbracket", "boxed",
    ]

    /// `unsupported`: the commands to refuse (tests pass their own).
    public static func make(_ equation: Equation, unsupported: Set<String> = unsupportedCommands) -> Result {
        var latex = LaTeXWriter.latex(equation)
        for s in substitutions { latex = latex.replacingOccurrences(of: s.from, with: s.to) }
        let bad = Set(LaTeXWriter.controlWords(in: latex)).intersection(unsupported)
        return Result(latex: latex, unsupported: bad.sorted())
    }
}
