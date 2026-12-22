// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// LaTeX for Pages' Insert > Equation dialog (the native-equation fallback, #130). Pages
/// takes only part of LaTeX (measured on screen, docs/archive/phase3-results.md, #130): rejected
/// constructs are rewritten to ones Pages takes where an exact rewrite exists; the rest are
/// named, so the fallback refuses with a clear message instead of failing in the dialog.
/// Copy as LaTeX keeps the full commands.
public enum PagesLaTeX {
    public struct Result: Equatable, Sendable {
        public var latex: String
        /// Control words in `latex` that Pages does not take (sorted, no duplicates).
        public var unsupported: [String]
    }

    /// Rewrites, in order, of exact text the writer produces (measured: Pages takes the right side).
    public static let substitutions: [(from: String, to: String)] = [
        // ⟦ ⟧: no \llbracket; two brackets pulled together look the same.
        ("\\left\\llbracket", "\\left[\\!\\left["), ("\\right\\rrbracket", "\\right]\\!\\right]"),
        ("\\llbracket", "[\\!["), ("\\rrbracket", "]\\!]"),
        // ≙: no \stackrel; \overset draws the same.
        ("\\stackrel{\\wedge}{=}", "\\overset{\\wedge}{=}"),
        // å: no \mathring (Apple's list of what Pages does not take, support.apple.com/102138) (#589).
        ("\\mathring{", "\\overset{\\circ}{"),
        // ƛ: no \mathchar; Pages takes the character inside \text.
        ("{\\mathchar'26\\mkern-9mu\\lambda}", "\\text{\u{019B}}"),
        // A Text-style dagger: no \textdagger; the character in \text is fine.
        ("\\textdagger{}", "\u{2020}"),
        // Spaces: no \, \; \hspace (\quad is fine): the MathType space characters in \text.
        ("\\hspace{1pt}", "\\text{\u{200A}}"), ("\\,", "\\text{\u{2006}}"), ("\\;", "\\text{\u{2004}}"),
        // A horizontal strike: Pages has \cancel only (so in Pages it looks like the up slash, #158).
        ("\\hcancel{", "\\cancel{"),
    ] + textSymbols.map { ("\\" + $0.command, "\\text{\(Character($0.scalar))}") }

    /// Symbols with a command Pages rejects (and no Unicode-free form): Pages takes the
    /// character inside \text (measured for ▭).
    static let textSymbols: [(command: String, scalar: Unicode.Scalar)] = [
        ("hrectangle", "\u{25AD}"), ("parallelogram", "\u{25B1}"), ("adots", "\u{22F0}"),
        ("nwsearrow", "\u{2921}"), ("neswarrow", "\u{2922}"), ("carriagereturn", "\u{21B5}"),
        ("rightarrowshortleftarrow", "\u{2942}"), ("shortrightarrowleftarrow", "\u{2944}"),
        ("rightharpoonupdash", "\u{296C}"), ("dashrightharpoondown", "\u{296D}"),
        ("smallni", "\u{220D}"), ("vysmblkcircle", "\u{2219}"),
    ]

    /// A pile aligned at = or . as `aligned`, split at each line's split point (#164), or nil.
    /// Pages has no array[t]: Align At Top / Bottom is lost.
    static func splitPile(_ t: Template) -> String? {
        guard case .pile = t.kind, t.alignment().splits else { return nil }
        let lines = t.slots.map { LaTeXWriter.splitCell($0, t.alignment(), pages: true).joined(separator: "&") }
        return "\\begin{aligned}" + LaTeXWriter.rowStart(LaTeXWriter.joinRows(lines)) + "\\end{aligned}"
    }

    /// Templates Pages needs in another form, or nil for the normal one.
    static func template(_ t: Template, _ s: [String]) -> String? {
        switch t.kind {
        case .pile:
            // No array: aligned (& before a line: left; after: right); a centered pile is a matrix.
            switch t.alignment() {
            case .left: return "\\begin{aligned}" + s.map { "&" + $0 }.joined(separator: "\\\\") + "\\end{aligned}"
            case .right:
                let rows = LaTeXWriter.joinRows(s.map { $0 + "&" })
                return "\\begin{aligned}" + LaTeXWriter.rowStart(rows) + "\\end{aligned}"
            case .center: return "\\begin{matrix}" + LaTeXWriter.joinRows(s) + "\\end{matrix}"
            case .equals, .decimal: return nil // splitPile
            }
        case .limit(let p): return LaTeXWriter.overUnder(p, s)
        case .box(let sides):
            // No \boxed, \fbox or array: lines from \overline, \underline and one-sided fences.
            var x = s[0]
            if sides.contains(.top) { x = "\\overline{\(x)}" }
            if sides.contains(.bottom) { x = "\\underline{\(x)}" }
            if sides.contains(.left) || sides.contains(.right) {
                x = "\\left" + (sides.contains(.left) ? "|" : ".") + x + "\\right" + (sides.contains(.right) ? "|" : ".")
            }
            return x
        case .labeledArrow(let a, let labels):
            // No \xleftrightarrow, \xrightleftharpoons or \substack: the arrow under / over its labels
            // (the long-over-short arrow forms become the plain pair).
            let arrow: String
            switch a {
            case .both: arrow = "\\longleftrightarrow"
            case .harpoons, .largeOverSmallHarpoon, .smallOverLargeHarpoon: arrow = "\\rightleftharpoons"
            case .double, .largeOverSmall, .smallOverLarge: arrow = "\\rightleftarrows"
            default: return nil
            }
            switch labels {
            case .upper: return "\\overset{\(s[0])}{\(arrow)}"
            case .lower: return "\\underset{\(s[0])}{\(arrow)}"
            case .both: return "\\overset{\(s[0])}{\\underset{\(s[1])}{\(arrow)}}"
            }
        default:
            return nil
        }
    }

    /// Control words Pages rejects with no rewrite above (measured; \fbox is rejected too).
    public static let unsupportedCommands: Set<String> = Set([
        "overbracket", "underbracket", "xcancel", "bcancel",
        // Rewritten above; listed so a missed rewrite is refused, not typed.
        "boxed", "hcancel", "substack", "hline",
        // Rewritten above; listed so a missed rewrite is refused, not typed.
        "xleftrightarrow", "xrightleftharpoons", "llbracket", "rrbracket", "stackrel", "mathchar", "mkern",
        "textdagger", "hspace", "mathring",
    ] + textSymbols.map(\.command))

    /// `unsupported`: the commands to refuse (tests pass their own).
    public static func make(_ equation: Equation, unsupported: Set<String> = unsupportedCommands) -> Result {
        var latex = LaTeXWriter.latex(equation.root, pages: true)
        for s in substitutions { latex = latex.replacingOccurrences(of: s.from, with: s.to) }
        var bad = Set(LaTeXWriter.controlWords(in: latex)).intersection(unsupported)
        // An environment name is not a control word: Pages rejects array (#130).
        if latex.contains("\\begin{array}") { bad.insert("begin{array}") }
        return Result(latex: latex, unsupported: bad.sorted())
    }
}
