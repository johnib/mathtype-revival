// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MathCore

/// LaTeX (math mode, no `$`) for an equation: Edit > Copy as LaTeX, `mtr latex` and the
/// Pages equation fallback.
///
/// Extension point: every `TemplateKind` needs an entry in `templates`. A test walks
/// `TemplateKind.allCases` and fails when one is missing, so a new kind cannot be forgotten.
/// Kinds without an entry are written as `{}` plus their slots, so the output stays valid.
public enum LaTeXWriter {
    /// Gets the LaTeX of each slot, in slot (MTEF) order, and returns the template's LaTeX.
    /// Scripts (`TemplateKind.isScript`) return only the script part (`^{2}`); the writer
    /// adds `{}` when there is no base on the left.
    public typealias TemplateMapping = @Sendable (_ slots: [String]) -> String

    /// The mapping of each template kind (M2 kinds from `simple`, M4 kinds from `m4Mapping`).
    public static let templates = TemplateTable<TemplateMapping> { simple[$0] ?? m4Mapping($0) }

    static let simple: [TemplateKind: TemplateMapping] = [
        .fraction: { "\\frac{\($0[0])}{\($0[1])}" },
        .reducedFraction: { "\\tfrac{\($0[0])}{\($0[1])}" },
        .diagonalFraction: { "{}^{\($0[0])}/_{\($0[1])}" },
        .slashFraction: { "{\($0[0])}/{\($0[1])}" },
        .superscript: { "^{\($0[0])}" },
        .subscript: { "_{\($0[0])}" },
        .subSuperscript: { "_{\($0[0])}^{\($0[1])}" },
        .squareRoot: { "\\sqrt{\($0[0])}" },
        .nthRoot: { "\\sqrt[\(optional($0[1]))]{\($0[0])}" },
        .parentheses: { "\\left(\($0[0])\\right)" },
        .brackets: { "\\left[\($0[0])\\right]" },
        .braces: { "\\left\\{\($0[0])\\right\\}" },
        .absoluteValue: { "\\left|\($0[0])\\right|" },
        .reducedDiagonalFraction: { "{}^{\\scriptscriptstyle \($0[0])}/_{\\scriptscriptstyle \($0[1])}" },
        // Left scripts: an empty base, then the scripts; the base is the next item.
        .leftSuperscript: { "{}^{\($0[0])}" },
        .leftSubscript: { "{}_{\($0[0])}" },
        .leftSubSuperscript: { "{}_{\($0[0])}^{\($0[1])}" },
        // Long division: a stretchy ")" on the left of the barred dividend; the quotient over it.
        .longDivision: { "\\left)\\overline{\($0[0])}\\right." },
        .longDivisionWithQuotient: { "\\overset{\($0[1])}{\\left)\\overline{\($0[0])}\\right.}" },
        .braKet: { "\\left\\langle \($0[0])\\middle|\($0[1])\\right\\rangle" },
    ]

    /// `functions`: Preferences > Functions Recognized (#222). A recognized name that TeX does
    /// not know is `\mathrm{...}`.
    public static func latex(_ equation: Equation, functions: [String] = AutoStyle.functionNames) -> String {
        AutoStyle.$recognized.withValue(functions) { latex(equation.root) }
    }

    /// `pages`: the variant for Pages' equation dialog (PagesLaTeX, #130): piles as `aligned`,
    /// matrices without column alignment, labeled arrows from \overset and \underset.
    public static func latex(_ original: Slot, pages: Bool = false) -> String {
        let slot = original.withPrimesOnLetters()?.slot ?? original // as in the picture (#604)
        var out = TokenString()
        // The color a colored template's group gives its slots (#443): an item with no color
        // inside it is black in the picture, so it gets an explicit black.
        let context = pages ? nil : inheritedColor
        func own(_ color: EquationColor?) -> EquationColor? { color ?? (context == nil ? nil : .black) }
        let resolved = slot.resolved()
        var i = 0
        while i < slot.items.count {
            switch slot.items[i] {
            case .template(let t):
                // Inside a template's group its slots start from its color (a script has no group).
                let inner = t.kind.isScript ? context : t.color
                // Piles and aligned matrices write their cells themselves (split at = or .), so
                // each slot is written once (#164).
                if let table = $inheritedColor.withValue(inner, operation: { pages ? PagesLaTeX.splitPile(t) : alignedArray(t) }) {
                    out.append(pages ? table : colored(table, own(t.color)))
                    i += 1
                    continue
                }
                let binomial = pages ? nil : binomial(t)
                let slots = $inheritedColor.withValue(inner) { (binomial ?? t.slots).map { latex($0, pages: pages) } }
                if t.kind.isScript {
                    // A script needs a base: none at the start or after another script.
                    let prev = i == 0 ? nil : slot.items[i - 1].template
                    if i == 0 || prev?.kind.isScript == true { out.append("{}") }
                }
                let pagesForm = pages ? PagesLaTeX.template(t, slots) : nil
                var form = pagesForm ?? (binomial == nil ? nil : "\\binom{\(slots[0])}{\(slots[1])}") ?? templates[t.kind]?(slots) ?? "{}" + slots.map { "{\($0)}" }.joined()
                if case .limit(let p) = t.kind, let next = slot.items.dropFirst(i + 1).first(where: { $0.char?.scalar != MathSpace.zero }),
                   next.template?.kind.isScript ?? next.char.map({ "^'".contains(token(for: $0.scalar).first ?? " ") }) ?? false {
                    form = overUnder(p, slots) // \lim\limits_{x} would take the script that follows
                }
                // A script attaches to its base: no group around it; its characters keep their colors.
                let whole = pages || t.kind.isScript ? form : colored(form, own(t.color))
                out.append(whole)
                out.takesLimits = !pages && limitOperator(whole) != nil
                i += 1
            case .char(let c):
                let style = resolved[i].style
                if let space = spaces[c.scalar] {
                    // MathType spaces are Text style; write them as math spaces (#90).
                    let marked = embellished(space, c.embellishments)
                    out.append(pages || c.embellishments.isEmpty ? marked : colored(marked, own(c.color)))
                    i += 1
                } else if style == .function {
                    // A run of function letters: up to the end of a known name, else to the
                    // last Function-style letter.
                    var run: [Char] = []
                    while i < slot.items.count, let d = slot.items[i].char, resolved[i].style == .function,
                          spaces[d.scalar] == nil, d.color == c.color {
                        run.append(d)
                        i += 1
                        // A prime goes after the group.
                        if resolved[i - 1].endsFunction || d.embellishments.last?.placement == .after { break }
                    }
                    let fn = functionName(run, pages: pages)
                    // \mathop keeps the function spacing around the colored group.
                    out.append(pages || own(c.color) == nil ? fn : "\\mathop{" + colored(fn, own(c.color)) + "}")
                    out.takesLimits = !pages && own(c.color) == nil && limitOperator(fn) != nil
                } else if c.style == .text || c.style == .vectorMatrix {
                    // Explicit Text or Vector-Matrix: one group for the run. A character with marks has a
                    // group of its own, inside its marks (#502).
                    let s = c.style!
                    // ȳ in Vector-Matrix is \bar{\mathbf{y}}, as a y with a mark (#589). \text{} takes the letter itself.
                    let accent = s == .text ? nil : accented(c.scalar)
                    let command = s == .text ? "\\text" : pages || isMathbf(accent?.base ?? c.scalar) ? "\\mathbf" : "\\boldsymbol"
                    // TokenString: a space after a control word before a letter (\alpha x, #105).
                    var run = TokenString()
                    let first = i
                    while i < slot.items.count, let d = slot.items[i].char, d.style == s, spaces[d.scalar] == nil,
                          d.color == c.color, i == first || (c.embellishments.isEmpty && d.embellishments.isEmpty),
                          i == first || s == .text || accent == nil && accented(d.scalar) == nil,
                          s == .text || pages || isMathbf(d.scalar) == isMathbf(c.scalar) {
                        run.append(s == .text ? escapeText(String(Character(d.scalar))) : token(for: accent?.base ?? d.scalar))
                        i += 1
                    }
                    let letters = "\(command){\(run.value)}"
                    let group = embellished(accent.map { "\\\($0.command){\(letters)}" } ?? letters, c.embellishments)
                    out.append(pages ? group : colored(group, own(c.color)))
                } else {
                    let tok = embellished(token(for: c.scalar), c.embellishments)
                    if pages || own(c.color) == nil {
                        out.append(tok)
                    } else {
                        // The group would make + and = ordinary: \mathbin / \mathrel keep their spacing.
                        let g = colored(tok, own(c.color))
                        switch resolved[i].mathClass {
                        case .binary: out.append("\\mathbin{" + g + "}")
                        case .relation: out.append("\\mathrel{" + g + "}")
                        default: out.append(g)
                        }
                    }
                    i += 1
                }
            }
        }
        return out.value
    }

    /// The two lines of a binomial, or nil: parentheses with only two centered lines in them (#622).
    private static func binomial(_ t: Template) -> [Slot]? {
        guard t.kind == .parentheses, t.slots[0].items.count == 1, let lines = t.slots[0].items[0].template, lines.kind == .pile,
              lines.slots.count == 2, lines.alignment() == .center, lines.verticalAlignment == .center, lines.color == t.color else { return nil }
        return lines.slots
    }

    /// A run of Function-style characters: `\sin`, or `\mathrm{...}` for a name TeX does not know or a
    /// name with a mark inside. Primes at the end go after the name (`\sin'`) (#502).
    static func functionName(_ run: [Char], pages: Bool = false) -> String {
        var run = run
        var after: [Embellishment] = []
        if let last = run.last, last.embellishments.allSatisfy({ $0.placement == .after }) {
            after = last.embellishments
            run[run.count - 1].embellishments = []
        }
        if run.count == 1, !run[0].embellishments.isEmpty { // as for \mathbf: \vec{\mathrm{v}}
            after = run[0].embellishments + after
            run[0].embellishments = []
        }
        if run.count == 1, let a = accented(run[0].scalar) { // the same: \bar{\mathrm{y}} (#589)
            return embellished("\\\(a.command){\\mathrm{\(token(for: a.base))}}", after)
        }
        let name = String(String.UnicodeScalarView(run.map(\.scalar)))
        let marked = run.contains { !$0.embellishments.isEmpty }
        var inside = TokenString()
        for c in run {
            // \mathrm drops a space. A symbol is its command, as in math (#546).
            let command = c.scalar.isASCII ? "" : token(for: c.scalar)
            let t = c.scalar == " " ? "\\ " : command.hasPrefix("\\") || command.hasPrefix("^") ? command : escapeText(String(Character(c.scalar)))
            inside.append(embellished(t, c.embellishments))
        }
        guard !marked, AutoStyle.functionNames.contains(name) else { return embellished("\\mathrm{\(inside.value)}", after) }
        // A prime is a superscript too: \max' has it over the name in display style (#543).
        let isOver = !pages && limitNames.contains(name) && after.first?.placement == .after
        return embellished("\\" + name + (isOver ? "\\nolimits" : ""), after)
    }

    /// The function names that LaTeX writes with the next ^ and _ over and under them in display style (#543).
    static let limitNames = ["lim", "max", "min", "sup", "inf", "det", "gcd"]
    /// The braces that do so in each style (LaTeX, and mathtools for the brackets).
    static let limitAccents = ["underbrace", "overbrace", "underbracket", "overbracket"]

    /// `latex` with what puts the next ^ and _ over and under it, or nil when it is not an operator with limits.
    static func limitOperator(_ latex: String) -> String? {
        guard latex.hasPrefix("\\") else { return nil }
        if limitNames.contains(String(latex.dropFirst())) { return latex + "\\limits" }
        guard limitAccents.contains(where: { latex.hasPrefix("\\\($0){") }) else { return nil }
        let a = Array(latex.unicodeScalars)
        return a.last == "}" && TokenString.groupStart(a) == a.firstIndex(of: "{") ? latex : nil
    }

    /// Scripts under and over `s[0]`. On an operator they are its limits: \underset would take away the space around it.
    static func limit(_ p: ScriptPlacement, _ s: [String]) -> String {
        guard let base = limitOperator(s[0]) ?? otherName(s[0]) else { return overUnder(p, s) }
        switch p {
        case .under: return base + "_{\(s[1])}"
        case .over: return base + "^{\(s[1])}"
        case .overUnder: return base + "_{\(s[1])}^{\(s[2])}"
        }
    }

    /// A function name that TeX does not know, with limits (#544).
    private static func otherName(_ latex: String) -> String? {
        guard latex.hasPrefix("\\mathrm{"), latex.hasSuffix("}") else { return nil }
        let name = latex.dropFirst("\\mathrm{".count).dropLast()
        return name.count > 1 && name.unicodeScalars.allSatisfy(TokenString.isLetter) ? "\\operatorname*{\(name)}\\limits" : nil
    }

    static func overUnder(_ p: ScriptPlacement, _ s: [String]) -> String {
        switch p {
        case .under: "\\underset{\(s[1])}{\(s[0])}"
        case .over: "\\overset{\(s[1])}{\(s[0])}"
        case .overUnder: "\\overset{\(s[2])}{\\underset{\(s[1])}{\(s[0])}}"
        }
    }

    /// \mathbf makes only letters, digits and the Greek capitals bold; \boldsymbol (amsmath) also the
    /// small Greek letters and symbols (#502).
    static func isMathbf(_ s: Unicode.Scalar) -> Bool {
        if s.isASCII { return s.properties.isAlphabetic || s.properties.numericType != nil || s == " " }
        if (0x391...0x3A9).contains(s.value) { return true }
        return !token(for: s).hasPrefix("\\") && s.properties.isAlphabetic
    }

    /// The color of the colored template group being written, for its slots (#443).
    @TaskLocal static var inheritedColor: EquationColor?

    /// Format > Color (#164): `{\color[RGB]{r,g,b}...}` (xcolor). Pages' equation dialog gets
    /// no color. No color: the LaTeX as it is.
    static func colored(_ latex: String, _ color: EquationColor?) -> String {
        guard let c = color else { return latex }
        return "{\\color[RGB]{\(c.red),\(c.green),\(c.blue)}" + latex + "}"
    }

    /// A pile, or a matrix with a column that is not centered or a vertical alignment, as an
    /// `array` with one l / c / r per column, so Format > Align survives (#121). Align At = / .
    /// is an `r@{}l` column pair split at the line's split point; Align At Top / Bottom is
    /// `array[t]` / `array[b]`; partition lines are `|` and `\hline` (dashed and dotted too:
    /// plain LaTeX has no dashed rule) (#164). Matrix row alignment and equal widths / heights
    /// have no LaTeX form and are lost. Nil: use the table.
    static func alignedArray(_ t: Template) -> String? {
        let columns: Int, align: [HAlignment]
        switch t.kind {
        case .pile: columns = 1; align = [t.alignment()]
        case .matrix(_, let c):
            columns = c
            align = (0..<c).map { t.alignment(column: $0) }
            guard align.contains(where: { $0 != .center }) || t.verticalAlignment != .center
                    || !t.columnLines.isEmpty || !t.rowLines.isEmpty else { return nil }
        default: return nil
        }
        let spec = align.indices.map { c -> String in
            let column = switch align[c] {
            case .left: "l"
            case .center: "c"
            case .right: "r"
            case .equals, .decimal: "r@{}l"
            }
            return column + (c < columns - 1 && t.columnLine(c) != .none ? "|" : "")
        }.joined()
        let cells = t.slots.indices.map { i in splitCell(t.slots[i], align[i % columns]).joined(separator: "&") }
        let rows = stride(from: 0, to: cells.count, by: columns).map { cells[$0..<min($0 + columns, cells.count)].joined(separator: "&") }
        let body = rows.indices.map { r in
            r == 0 ? rows[r] : "\\\\" + (t.rowLine(r - 1) != .none ? "\\hline " : "") + rowStart(rows[r])
        }.joined()
        let position = t.verticalAlignment == .top ? "[t]" : t.verticalAlignment == .bottom ? "[b]" : ""
        return "\\begin{array}\(position){\(spec)}" + body + "\\end{array}"
    }

    /// Rows with `\\` between them.
    static func joinRows(_ rows: [String]) -> String {
        rows.prefix(1).joined() + rows.dropFirst().map { "\\\\" + rowStart($0) }.joined()
    }

    /// A row after `\\` (or `\begin{aligned}`), which reads a `[` after it as an optional argument and
    /// takes a `*`: `{}` before them (#503). An empty row at the end would not count as one (#514).
    static func rowStart(_ row: String) -> String {
        let first = row.unicodeScalars.first { $0 != " " }
        return first == nil || first == "[" || first == "*" ? "{}" + row : row
    }

    /// An optional argument ends at the first `]`: braces around one that has a `]` (#503).
    static func optional(_ latex: String) -> String {
        latex.unicodeScalars.contains("]") ? "{\(latex)}" : latex
    }

    /// A cell's LaTeX: one part, or for Align At = / . the parts before and after the split
    /// point. The second part of an equals split starts with `{}`, so the relation keeps its
    /// space on the left. Not before a degree sign: {}^{\circ} is a script with no base.
    static func splitCell(_ slot: Slot, _ a: HAlignment, pages: Bool = false) -> [String] {
        guard let parts = slot.alignmentParts(for: a) else { return [latex(slot, pages: pages)] }
        let rest = latex(parts.after, pages: pages)
        return [latex(parts.before, pages: pages), a == .equals && !rest.isEmpty && !rest.hasPrefix("^") ? "{}" + rest : rest]
    }

    /// LaTeX for one math-mode character.
    public static func token(for s: Unicode.Scalar) -> String {
        if let t = symbols[s] ?? greek[s] { return t }
        if let a = accented(s) { return "\\\(a.command){\(token(for: a.base))}" }
        return String(Character(s))
    }

    /// The math accents of LaTeX, by their combining character.
    static let accents: [Unicode.Scalar: String] = [
        "\u{0304}": "bar", "\u{0302}": "hat", "\u{0303}": "tilde", "\u{0307}": "dot", "\u{0308}": "ddot", "\u{0306}": "breve",
        "\u{0301}": "acute", "\u{0300}": "grave", "\u{030C}": "check", "\u{030A}": "mathring",
    ]

    /// A letter that has its accent in it, as its command and the letter: ȳ is \bar and y (#589). In math, LaTeX does not
    /// take the letter itself. Nil: a letter with no accent, with more than one (ǖ), or with one that has no command.
    static func accented(_ s: Unicode.Scalar) -> (command: String, base: Unicode.Scalar)? {
        guard !s.isASCII, symbols[s] == nil, greek[s] == nil else { return nil }
        let parts = Array(String(Character(s)).decomposedStringWithCanonicalMapping.unicodeScalars)
        guard parts.count == 2, let command = accents[parts[1]],
              TokenString.isLetter(parts[0]) || greek[parts[0]]?.hasPrefix("\\") == true else { return nil }
        // The accent is in the place of the dot.
        return (command, parts[0] == "i" ? "\u{0131}" : parts[0] == "j" ? "\u{0237}" : parts[0])
    }

    /// Text-mode escapes for `\text{}`.
    static func escapeText(_ s: String) -> String {
        var out = ""
        for ch in s.unicodeScalars {
            switch ch {
            case "\\": out += "\\textbackslash{}"
            case "{", "}", "#", "$", "%", "&", "_": out += "\\" + String(Character(ch))
            case "^": out += "\\textasciicircum{}"
            case "~": out += "\\textasciitilde{}"
            case "\u{2020}": out += "\\textdagger{}"
            default: out.unicodeScalars.append(ch)
            }
        }
        return out
    }

    /// MathType spaces (MathSpace): zero, 1 pt, thin, thick, em.
    static let spaces: [Unicode.Scalar: String] = [
        MathSpace.zero: "", MathSpace.onePoint: "\\hspace{1pt}", MathSpace.thin: "\\,",
        MathSpace.thick: "\\;", MathSpace.em: "\\quad", Slot.alignmentMark: "",
    ]

    /// The letters of `\mathbb` (amssymb): capitals only. Seven of them are older than the others in Unicode.
    static func doubleStruck(_ letter: Unicode.Scalar) -> Unicode.Scalar? {
        let old: [Unicode.Scalar: Unicode.Scalar] = ["C": "\u{2102}", "H": "\u{210D}", "N": "\u{2115}", "P": "\u{2119}",
                                                     "Q": "\u{211A}", "R": "\u{211D}", "Z": "\u{2124}"]
        return ("A"..."Z").contains(letter) ? old[letter] ?? Unicode.Scalar(0x1D538 + letter.value - 0x41) : nil
    }

    /// The letters of `\mathcal`: capitals only. Eight of them are older than the others in Unicode.
    static func script(_ letter: Unicode.Scalar) -> Unicode.Scalar? {
        let old: [Unicode.Scalar: Unicode.Scalar] = ["B": "\u{212C}", "E": "\u{2130}", "F": "\u{2131}", "H": "\u{210B}",
                                                     "I": "\u{2110}", "L": "\u{2112}", "M": "\u{2133}", "R": "\u{211B}"]
        return ("A"..."Z").contains(letter) ? old[letter] ?? Unicode.Scalar(0x1D49C + letter.value - 0x41) : nil
    }

    static let symbols: [Unicode.Scalar: String] = {
        var m = otherSymbols
        for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".unicodeScalars {
            m[doubleStruck(letter)!] = "\\mathbb{\(letter)}"
            m[script(letter)!] = "\\mathcal{\(letter)}"
        }
        return m
    }()

    private static let otherSymbols: [Unicode.Scalar: String] = [
        "\u{2212}": "-", "\u{00B1}": "\\pm", "\u{2213}": "\\mp", "\u{00D7}": "\\times", "\u{00F7}": "\\div",
        "\u{22C5}": "\\cdot", "\u{00B7}": "\\cdot", "\u{2022}": "\\bullet", "\u{2217}": "\\ast",
        "\u{2295}": "\\oplus", "\u{2297}": "\\otimes", "\u{2218}": "\\circ",
        "\u{2264}": "\\le", "\u{2265}": "\\ge", "\u{2260}": "\\ne", "\u{2248}": "\\approx", "\u{2261}": "\\equiv",
        "\u{223C}": "\\sim", "\u{2245}": "\\cong", "\u{221D}": "\\propto", "\u{226A}": "\\ll", "\u{226B}": "\\gg",
        "\u{2192}": "\\to", "\u{2190}": "\\leftarrow", "\u{2194}": "\\leftrightarrow",
        "\u{21D2}": "\\Rightarrow", "\u{21D0}": "\\Leftarrow", "\u{21D4}": "\\Leftrightarrow",
        "\u{2191}": "\\uparrow", "\u{2193}": "\\downarrow",
        "\u{2208}": "\\in", "\u{2209}": "\\notin", "\u{220B}": "\\ni", "\u{2282}": "\\subset", "\u{2283}": "\\supset",
        "\u{2286}": "\\subseteq", "\u{2287}": "\\supseteq", "\u{222A}": "\\cup", "\u{2229}": "\\cap",
        "\u{2227}": "\\wedge", "\u{2228}": "\\vee", "\u{00AC}": "\\neg", "\u{22A5}": "\\perp", "\u{2225}": "\\parallel",
        "\u{2200}": "\\forall", "\u{2203}": "\\exists", "\u{2205}": "\\emptyset", "\u{2220}": "\\angle",
        "\u{221E}": "\\infty", "\u{2202}": "\\partial", "\u{2207}": "\\nabla", "\u{210F}": "\\hbar", "\u{2113}": "\\ell",
        "\u{2211}": "\\sum", "\u{220F}": "\\prod", "\u{222B}": "\\int", "\u{221A}": "\\surd",
        "\u{2026}": "\\ldots", "\u{22EF}": "\\cdots", "\u{2032}": "'", "\u{2033}": "''", "\u{2034}": "'''", "\u{00B0}": "^{\\circ}",
        "{": "\\{", "}": "\\}", "#": "\\#", "$": "\\$", "%": "\\%", "&": "\\&", "_": "\\_",
        "\\": "\\backslash", "~": "\\sim", "^": "\\hat{}", " ": "\\ ",
        "\u{0131}": "\\imath", "\u{0237}": "\\jmath",
        // The symbol palettes (#118): ASCII LaTeX (amssymb) in place of raw Unicode.
        "\u{2118}": "\\wp", "\u{2111}": "\\Im", "\u{211C}": "\\Re", "\u{2135}": "\\aleph",
        "\u{2020}": "\\dagger", "\u{2206}": "\\Delta", "\u{2127}": "\\mho", "\u{25CA}": "\\lozenge",
        "\u{2210}": "\\coprod", "\u{2221}": "\\measuredangle", "\u{2222}": "\\sphericalangle",
        "\u{25B3}": "\\triangle", "\u{25A1}": "\\square", "\u{25CB}": "\\bigcirc",
        "\u{2234}": "\\therefore", "\u{2235}": "\\because", "\u{2284}": "\\not\\subset",
        "\u{227A}": "\\prec", "\u{227B}": "\\succ", "\u{2243}": "\\simeq", "\u{2250}": "\\doteq",
        "\u{2195}": "\\updownarrow", "\u{21D5}": "\\Updownarrow", "\u{21D1}": "\\Uparrow",
        "\u{21D3}": "\\Downarrow", "\u{21A6}": "\\mapsto", "\u{2197}": "\\nearrow", "\u{2199}": "\\swarrow",
        "\u{2198}": "\\searrow", "\u{2196}": "\\nwarrow", "\u{21C4}": "\\rightleftarrows",
        "\u{21CC}": "\\rightleftharpoons", "\u{2299}": "\\odot", "\u{27E8}": "\\langle", "\u{27E9}": "\\rangle",
        "\u{22EE}": "\\vdots", "\u{22F1}": "\\ddots",
        // What TeX entry reads (#546): all in LaTeX, and \backprime in amssymb.
        "\u{2016}": "\\|", "\u{230A}": "\\lfloor", "\u{230B}": "\\rfloor", "\u{2308}": "\\lceil", "\u{2309}": "\\rceil",
        "\u{21C0}": "\\rightharpoonup", "\u{21BC}": "\\leftharpoonup", "\u{21C1}": "\\rightharpoondown",
        "\u{21BD}": "\\leftharpoondown", "\u{2322}": "\\frown", "\u{2323}": "\\smile", "\u{2035}": "\\backprime",
        // The rest of the toolbar (#128). amssymb / LaTeX where it has the symbol; else the
        // unicode-math name, which the stix2 package (pdfLaTeX) defines too.
        "\u{1D504}": "\\mathfrak{A}", "\u{1D510}": "\\mathfrak{M}", "\u{1D55C}": "\\Bbbk",
        "\u{220D}": "\\smallni", "\u{2219}": "\\vysmblkcircle", "\u{2259}": "\\stackrel{\\wedge}{=}", "\u{225C}": "\\triangleq",
        "\u{22B2}": "\\vartriangleleft", "\u{22B3}": "\\vartriangleright", "\u{22B8}": "\\multimap",
        "\u{25B7}": "\\triangleright", "\u{25C1}": "\\triangleleft",
        "\u{27E6}": "\\llbracket", "\u{27E7}": "\\rrbracket", "\u{03D2}": "\\Upsilon",
        // ƛ: a barred lambda, built like plain TeX's \hbar.
        "\u{019B}": "{\\mathchar'26\\mkern-9mu\\lambda}",
        "\u{22F0}": "\\adots", "\u{25AD}": "\\hrectangle", "\u{25B1}": "\\parallelogram",
        "\u{2921}": "\\nwsearrow", "\u{2922}": "\\neswarrow", "\u{21B5}": "\\carriagereturn",
        "\u{2942}": "\\rightarrowshortleftarrow", "\u{2944}": "\\shortrightarrowleftarrow",
        "\u{296C}": "\\rightharpoonupdash", "\u{296D}": "\\dashrightharpoondown",
    ]

    static let greek: [Unicode.Scalar: String] = {
        var m: [Unicode.Scalar: String] = [:]
        let lower: [(UInt32, String)] = [
            (0x3B1, "alpha"), (0x3B2, "beta"), (0x3B3, "gamma"), (0x3B4, "delta"), (0x3B5, "varepsilon"),
            (0x3B6, "zeta"), (0x3B7, "eta"), (0x3B8, "theta"), (0x3B9, "iota"), (0x3BA, "kappa"),
            (0x3BB, "lambda"), (0x3BC, "mu"), (0x3BD, "nu"), (0x3BE, "xi"), (0x3C0, "pi"), (0x3C1, "rho"),
            (0x3C2, "varsigma"), (0x3C3, "sigma"), (0x3C4, "tau"), (0x3C5, "upsilon"), (0x3C6, "varphi"),
            (0x3C7, "chi"), (0x3C8, "psi"), (0x3C9, "omega"), (0x3D1, "vartheta"), (0x3D5, "phi"),
            (0x3D6, "varpi"), (0x3F5, "epsilon"),
            (0x393, "Gamma"), (0x394, "Delta"), (0x398, "Theta"), (0x39B, "Lambda"), (0x39E, "Xi"),
            (0x3A0, "Pi"), (0x3A3, "Sigma"), (0x3A5, "Upsilon"), (0x3A6, "Phi"), (0x3A8, "Psi"), (0x3A9, "Omega"),
        ]
        for (v, n) in lower { m[Unicode.Scalar(v)!] = "\\" + n }
        // Greek letters with no command look like Latin ones.
        m["\u{3BF}"] = "o"
        let latin: [(UInt32, String)] = [
            (0x391, "A"), (0x392, "B"), (0x395, "E"), (0x396, "Z"), (0x397, "H"), (0x399, "I"), (0x39A, "K"),
            (0x39C, "M"), (0x39D, "N"), (0x39F, "O"), (0x3A1, "P"), (0x3A4, "T"), (0x3A7, "X"),
        ]
        for (v, n) in latin { m[Unicode.Scalar(v)!] = n }
        return m
    }()

    /// Every control word the writer can emit (for the tests' "known commands only" check).
    public static var knownCommands: Set<String> {
        var s: Set<String> = ["frac", "tfrac", "binom", "sqrt", "left", "right", "text", "mathbf", "boldsymbol", "mathrm", "circ",
                              "textbackslash", "textasciicircum", "textasciitilde", "textdagger", "hat",
                              "scriptscriptstyle", "overline", "overset", "langle", "rangle", "middle",
                              "color", "mathbin", "mathrel", "mathop", "operatorname"]
        s.formUnion(m4Commands)
        s.formUnion(AutoStyle.functionNames)
        s.formUnion(accents.values)
        for t in Array(symbols.values) + Array(greek.values) + Array(spaces.values) {
            for w in controlWords(in: t) { s.insert(w) }
        }
        return s
    }

    /// The control words (`\name`) in a LaTeX string; `\{` style control symbols are skipped.
    public static func controlWords(in s: String) -> [String] {
        var out: [String] = []
        let a = Array(s.unicodeScalars)
        var i = 0
        while i < a.count {
            guard a[i] == "\\" else { i += 1; continue }
            var j = i + 1
            while j < a.count, (0x41...0x5A).contains(a[j].value) || (0x61...0x7A).contains(a[j].value) { j += 1 }
            if j > i + 1 { out.append(String(String.UnicodeScalarView(a[(i + 1)..<j]))) }
            i = max(j, i + 2)
        }
        return out
    }
}

/// Joins LaTeX tokens and puts a space after a control word when a letter follows (`\sin x`), and an empty
/// base `{}` before a script that the base on the left cannot take (`x^{2}{}'`, #503).
struct TokenString {
    private(set) var value = ""
    /// TeX puts the next ^ and _ over and under what is at the end. A script that is appended has its place at the side:
    /// \nolimits goes before it (#543).
    var takesLimits = false

    mutating func append(_ token: String) {
        if let first = token.unicodeScalars.first {
            if Self.joinsControlWord(first), endsWithControlWord { value += " " }
            if takesLimits, "'^_".unicodeScalars.contains(first) { value += "\\nolimits" }
            takesLimits = false
            if "'^_".unicodeScalars.contains(first), needsNewBase(for: token) { value += "{}" }
        }
        value += token
    }

    /// TeX allows one superscript and one subscript on a base. A `'` is a superscript too; it joins only
    /// with the `'` or `^` directly after it.
    private func needsNewBase(for token: String) -> Bool {
        var a = Array(value.unicodeScalars)
        while a.last == " ", a.dropLast().last != "\\" { a.removeLast() } // a space ends no base
        let afterPrime = a.last == "'"
        var sub = false, sup = false
        // Backward over the scripts at the end: ' and _{...} and ^{...}.
        while let c = a.last {
            if c == "'" { sup = true; a.removeLast(); continue }
            guard c == "}", let open = Self.groupStart(a), open > 0, a[open - 1] == "^" || a[open - 1] == "_",
                  open < 2 || a[open - 2] != "\\" else { break }
            if a[open - 1] == "^" { sup = true } else { sub = true }
            a.removeSubrange((open - 1)...)
        }
        if token.hasPrefix("_") {
            // _{i}^{2}: the ^ is not directly after a '. Only a subscript with a superscript ends in a group
            // after ^.
            let t = Array(token.unicodeScalars)
            let last = Self.groupStart(t) ?? 0
            return sub || sup && last > 0 && t[last - 1] == "^"
        }
        return sup && !afterPrime
    }

    /// The `{` of the group that ends `a`, or nil.
    static func groupStart(_ a: [Unicode.Scalar]) -> Int? {
        var depth = 0
        for i in a.indices.reversed() where a[i] == "{" || a[i] == "}" {
            if a[..<i].reversed().prefix(while: { $0 == "\\" }).count % 2 == 1 { continue } // \{ or \}
            depth += a[i] == "}" ? 1 : -1
            if depth == 0 { return i }
        }
        return nil
    }

    private var endsWithControlWord: Bool {
        var letters = 0
        for s in value.unicodeScalars.reversed() {
            if Self.isLetter(s) { letters += 1; continue }
            // An odd run of backslashes before the letters starts a control word.
            return s == "\\" && letters > 0 && Self.trailingBackslashes(value, before: letters) % 2 == 1
        }
        return false
    }

    private static func trailingBackslashes(_ s: String, before letters: Int) -> Int {
        s.unicodeScalars.dropLast(letters).reversed().prefix { $0 == "\\" }.count
    }

    static func isLetter(_ s: Unicode.Scalar) -> Bool {
        (0x41...0x5A).contains(s.value) || (0x61...0x7A).contains(s.value)
    }

    /// Letters that would join a control word: ASCII, and Unicode letters (XeLaTeX and
    /// LuaLaTeX read them as letters, so `\in𝔸` is one undefined command, #118).
    static func joinsControlWord(_ s: Unicode.Scalar) -> Bool {
        isLetter(s) || (!s.isASCII && s.properties.isAlphabetic)
    }
}
