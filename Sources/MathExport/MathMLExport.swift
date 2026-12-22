// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// Presentation MathML for an equation: Edit > Copy as MathML and `mtr mathml`.
///
/// Extension point: every `TemplateKind` needs an entry in `templates` (a test checks
/// `TemplateKind.allCases`). Kinds without an entry are written as an `<mrow>` of their slots.
public enum MathMLWriter {
    public static let namespace = "http://www.w3.org/1998/Math/MathML"
    /// U+2061 FUNCTION APPLICATION, after a function name like `sin`.
    static let applyFunction = "<mo>&#x2061;</mo>"

    /// Gets the base (the element on the left, for scripts; `<mrow/>` when there is none,
    /// nil for other kinds) and each slot as one `<mrow>`, in slot (MTEF) order.
    public typealias TemplateMapping = @Sendable (_ base: String?, _ slots: [String]) -> String

    /// The mapping of each template kind (M2 kinds from `simple`, M4 kinds from `m4Mapping`).
    public static let templates = TemplateTable<TemplateMapping> { simple[$0] ?? m4Mapping($0) }

    static let simple: [TemplateKind: TemplateMapping] = [
        .fraction: { _, s in "<mfrac>\(s[0])\(s[1])</mfrac>" },
        .reducedFraction: { _, s in "<mstyle scriptlevel=\"1\"><mfrac>\(s[0])\(s[1])</mfrac></mstyle>" },
        .diagonalFraction: { _, s in "<mfrac bevelled=\"true\">\(s[0])\(s[1])</mfrac>" },
        .slashFraction: { _, s in "<mrow>\(s[0])<mo>/</mo>\(s[1])</mrow>" },
        .superscript: { b, s in "<msup>\(b ?? "<mrow/>")\(s[0])</msup>" },
        .subscript: { b, s in "<msub>\(b ?? "<mrow/>")\(s[0])</msub>" },
        .subSuperscript: { b, s in "<msubsup>\(b ?? "<mrow/>")\(s[0])\(s[1])</msubsup>" },
        .squareRoot: { _, s in "<msqrt>\(s[0])</msqrt>" },
        .nthRoot: { _, s in "<mroot>\(s[0])\(s[1])</mroot>" },
        .parentheses: { _, s in fenced("(", s[0], ")") },
        .brackets: { _, s in fenced("[", s[0], "]") },
        .braces: { _, s in fenced("{", s[0], "}") },
        .absoluteValue: { _, s in fenced("|", s[0], "|") },
        .reducedDiagonalFraction: { _, s in "<mstyle scriptlevel=\"1\"><mfrac bevelled=\"true\">\(s[0])\(s[1])</mfrac></mstyle>" },
        // Left scripts: the base is the next element (see `nodes`).
        .leftSuperscript: { b, s in "<mmultiscripts>\(b ?? "<mrow/>")<mprescripts/><none/>\(s[0])</mmultiscripts>" },
        .leftSubscript: { b, s in "<mmultiscripts>\(b ?? "<mrow/>")<mprescripts/>\(s[0])<none/></mmultiscripts>" },
        .leftSubSuperscript: { b, s in "<mmultiscripts>\(b ?? "<mrow/>")<mprescripts/>\(s[0])\(s[1])</mmultiscripts>" },
        .longDivision: { _, s in "<menclose notation=\"longdiv\">\(s[0])</menclose>" },
        .longDivisionWithQuotient: { _, s in "<mover><menclose notation=\"longdiv\">\(s[0])</menclose>\(s[1])</mover>" },
        .braKet: { _, s in
            "<mrow><mo fence=\"true\" stretchy=\"true\">\u{27E8}</mo>\(s[0])<mo stretchy=\"true\">|</mo>\(s[1])<mo fence=\"true\" stretchy=\"true\">\u{27E9}</mo></mrow>"
        },
    ]

    static func fenced(_ open: String, _ body: String, _ close: String) -> String {
        "<mrow><mo fence=\"true\" stretchy=\"true\">\(open)</mo>\(body)<mo fence=\"true\" stretchy=\"true\">\(close)</mo></mrow>"
    }

    /// A whole `<math>` element. `display` nil: the equation's Format > Inline Equation (#219). `functions`: Preferences >
    /// Functions Recognized (#222).
    public static func mathML(_ equation: Equation, display: Bool? = nil,
                              functions: [String] = AutoStyle.functionNames) -> String {
        AutoStyle.$recognized.withValue(functions) { mathMLElement(equation, display: display ?? !equation.isInline) }
    }

    static func mathMLElement(_ equation: Equation, display: Bool) -> String {
        "<math xmlns=\"\(namespace)\" display=\"\(display ? "block" : "inline")\">\(row(equation.root))</math>"
    }

    /// One slot as an `<mrow>`.
    public static func row(_ slot: Slot) -> String { "<mrow>" + nodes(slot).joined() + "</mrow>" }

    static func nodes(_ original: Slot) -> [String] {
        let slot = original.withPrimesOnLetters()?.slot ?? original // as in the picture (#602)
        var out: [String] = []
        let resolved = slot.resolved()
        // Left scripts wait for their base: the next element (a function name keeps its U+2061 after).
        var prescripts: (kind: TemplateKind, slots: [String])?
        func attachPrescripts() {
            guard let p = prescripts else { return }
            prescripts = nil
            let apply = out.last == applyFunction
            if apply { out.removeLast() }
            out.append(render(p.kind, out.popLast() ?? "<mrow/>", p.slots))
            if apply { out.append(applyFunction) }
        }
        // The color a colored template's mathcolor gives its slots (#443): an item with no color
        // inside it is black in the picture, so it gets an explicit black.
        let context = inheritedColor
        func own(_ color: EquationColor?) -> EquationColor? { color ?? (context == nil ? nil : .black) }
        var i = 0
        while i < slot.items.count {
            let waiting = prescripts != nil
            switch slot.items[i] {
            case .template(let t) where t.kind.isLeftScript:
                if waiting { out.append("<mrow/>"); attachPrescripts() }
                prescripts = (t.kind, $inheritedColor.withValue(context) { t.slots.map { row($0) } })
                i += 1
                continue
            case .template(let t):
                // Piles and aligned matrices write their cells themselves, once each (#164).
                let inner = t.kind.isScript ? context : t.color
                if let table = $inheritedColor.withValue(inner, operation: { alignedTable(t) }) {
                    out.append(colored(table, own(t.color)))
                    i += 1
                    continue
                }
                let slots = $inheritedColor.withValue(inner) { t.slots.map { row($0) } }
                if t.kind.isScript {
                    // The script takes the element on its left as its base; a function name
                    // keeps its U+2061 after the script (sin²x).
                    let apply = out.last == applyFunction
                    if apply { out.removeLast() }
                    let base = out.popLast() ?? "<mrow/>"
                    out.append(render(t.kind, base, slots))
                    if apply { out.append(applyFunction) }
                } else {
                    out.append(colored(render(t.kind, nil, slots), own(t.color)))
                }
                i += 1
            case .char(let c) where c.primeCount > 0 && c.embellishments.isEmpty && !waiting && i > 0 && slot.items[i - 1].template != nil:
                // After a template the prime is on it: x₁′ (#602).
                let apply = out.last == applyFunction
                if apply { out.removeLast() }
                let base = out.popLast() ?? "<mrow/>"
                out.append("<msup>\(base)" + colored("<mo>\(String(Character(c.scalar)))</mo>", own(c.color)) + "</msup>")
                if apply { out.append(applyFunction) }
                i += 1
            case .char(let c):
                let style = resolved[i].style
                if style == .function {
                    var run: [Char] = []
                    while i < slot.items.count, let d = slot.items[i].char, resolved[i].style == .function, d.color == c.color {
                        run.append(d)
                        i += 1
                        if resolved[i - 1].endsFunction { break }
                    }
                    out.append(colored(functionName(run), own(c.color)))
                    out.append(applyFunction)
                } else if style != .number, let width = spaceWidths[c.scalar] {
                    // MathType spaces are Text style; write them as mspace (#90).
                    let space = "<mspace width=\"\(width)\"/>"
                    out.append(c.embellishments.isEmpty ? space : colored(embellished(space, c.embellishments), own(c.color)))
                    i += 1
                } else if style == .number || c.style == .text || isDigit(c.scalar) {
                    // One element for the run. A character with marks is an element of its own, inside its
                    // marks (#502).
                    var run = ""
                    let first = i
                    while i < slot.items.count, let d = slot.items[i].char, resolved[i].style == style, d.color == c.color,
                          i == first || (c.embellishments.isEmpty && d.embellishments.isEmpty),
                          style == .number
                              || d.style == c.style && (style == .text ? spaceWidths[d.scalar] == nil : isDigit(d.scalar)) {
                        run.unicodeScalars.append(d.scalar)
                        i += 1
                    }
                    let element = style == .text ? "<mtext>\(escape(run))</mtext>"
                        : style == .vectorMatrix ? "<mn mathvariant=\"bold\">\(escape(run))</mn>" : "<mn>\(escape(run))</mn>"
                    out.append(colored(embellished(element, c.embellishments), own(c.color)))
                } else {
                    out.append(colored(embellished(element(for: c.scalar, style: style), c.embellishments), own(c.color)))
                    i += 1
                }
            }
            if waiting { attachPrescripts() }
        }
        if prescripts != nil { out.append("<mrow/>"); attachPrescripts() }
        return out
    }

    /// A pile, or a matrix with a column that is not centered or another alignment, as an
    /// `<mtable>` with `columnalign`, so Format > Align survives (#128). Align At = / . is a
    /// right / left column pair with no space between, split at the line's split point; Align
    /// At Top / Bottom is `align="baseline 1"` / `"baseline -1"`; row alignment is `rowalign`
    /// (#164). Nil: use the table.
    static func alignedTable(_ t: Template) -> String? {
        let columns: Int, align: [HAlignment]
        switch t.kind {
        case .pile: columns = 1; align = [t.alignment()]
        case .matrix(let r, let c):
            columns = c
            align = (0..<c).map { t.alignment(column: $0) }
            guard align.contains(where: { $0 != .center }) || t.verticalAlignment != .center
                    || (0..<r).contains(where: { t.rowAlignment($0) != .baseline })
                    || !t.columnLines.isEmpty || !t.rowLines.isEmpty || t.equalColumnWidths || t.equalRowHeights
            else { return nil }
        default: return nil
        }
        // MathML has no dotted line: dotted is dashed.
        func mathMLLine(_ l: MatrixLine) -> String { l == .solid ? "solid" : l == .none ? "none" : "dashed" }
        var names: [String] = [], gaps: [String] = [], lines: [String] = []
        for (c, a) in align.enumerated() {
            if !names.isEmpty { gaps.append("0.8em"); lines.append(mathMLLine(t.columnLine(c - 1))) }
            if a.splits { names += ["right", "left"]; gaps.append("0em"); lines.append("none") } else { names.append(a.rawValue) }
        }
        var attrs = ""
        switch t.verticalAlignment {
        case .top: attrs += " align=\"baseline 1\""
        case .bottom: attrs += " align=\"baseline -1\""
        case .center: break
        }
        if align.contains(where: \.splits) { attrs += " columnspacing=\"\(gaps.joined(separator: " "))\"" }
        if case .matrix(let r, _) = t.kind {
            if !t.rowAlignments.isEmpty {
                attrs += " rowalign=\"\((0..<r).map { t.rowAlignment($0).rawValue }.joined(separator: " "))\""
            }
            if !t.columnLines.isEmpty { attrs += " columnlines=\"\(lines.joined(separator: " "))\"" }
            if !t.rowLines.isEmpty {
                attrs += " rowlines=\"\((0..<(r - 1)).map { mathMLLine(t.rowLine($0)) }.joined(separator: " "))\""
            }
            if t.equalRowHeights { attrs += " equalrows=\"true\"" }
            if t.equalColumnWidths { attrs += " equalcolumns=\"true\"" }
        }
        let cells = t.slots.indices.map { i -> String in
            let a = align[i % columns], slot = t.slots[i]
            guard let parts = slot.alignmentParts(for: a) else { return "<mtd>\(row(slot))</mtd>" }
            return "<mtd>\(row(parts.before))</mtd><mtd>\(row(parts.after))</mtd>"
        }
        let rows = stride(from: 0, to: cells.count, by: columns).map { "<mtr>" + cells[$0..<min($0 + columns, cells.count)].joined() + "</mtr>" }
        return "<mtable columnalign=\"\(names.joined(separator: " "))\"\(attrs)>" + rows.joined() + "</mtable>"
    }

    /// The color of the colored template being written, for its slots (#443).
    @TaskLocal static var inheritedColor: EquationColor?

    /// Format > Color (#164): `mathcolor` on the element's first tag. No color: as it is.
    static func colored(_ node: String, _ color: EquationColor?) -> String {
        // Scalars: a ">" and a combining mark after it are one Character (#502).
        guard let color, node.hasPrefix("<"), let end = node.unicodeScalars.firstIndex(where: { $0 == ">" || $0 == "/" })
        else { return node }
        return String(node[..<end]) + " mathcolor=\"\(color.hex)\"" + String(node[end...])
    }

    static func render(_ kind: TemplateKind, _ base: String?, _ slots: [String]) -> String {
        if let m = templates[kind] { return m(base, slots) }
        return "<mrow>" + (base ?? "") + slots.joined() + "</mrow>"
    }

    /// MathType spaces (MathSpace): zero, 1 pt, thin, thick, em.
    static let spaceWidths: [Unicode.Scalar: String] = [
        MathSpace.zero: "0em", MathSpace.onePoint: "1pt", MathSpace.thin: "0.1667em",
        MathSpace.thick: "0.3333em", MathSpace.em: "1em", Slot.alignmentMark: "0em",
    ]

    /// Identifiers that are not letters.
    static let identifierSymbols: Set<Unicode.Scalar> = ["\u{221E}", "\u{2202}", "\u{2207}", "\u{210F}", "\u{2113}", "\u{2205}"]

    static func isDigit(_ s: Unicode.Scalar) -> Bool { ("0"..."9").contains(s) }

    /// A run of Function-style characters: one `<mi>`, with primes at the end around it; with another
    /// mark, an `<mrow>` of the parts (#502).
    static func functionName(_ run: [Char]) -> String {
        func identifier(_ text: [Char]) -> String {
            let t = escape(String(String.UnicodeScalarView(text.map(\.scalar))))
            return text.count == 1 ? "<mi mathvariant=\"normal\">\(t)</mi>" : "<mi>\(t)</mi>"
        }
        var parts: [String] = []
        var plain: [Char] = []
        let marks = run.last?.embellishments ?? []
        let primed = marks.allSatisfy { $0.placement == .after } && run.dropLast().allSatisfy(\.embellishments.isEmpty)
        if primed { return embellished(identifier(run), marks) }
        for c in run {
            if c.embellishments.isEmpty { plain.append(c); continue }
            if !plain.isEmpty { parts.append(identifier(plain)); plain = [] }
            parts.append(embellished(identifier([c]), c.embellishments))
        }
        if !plain.isEmpty { parts.append(identifier(plain)) }
        return parts.count == 1 ? parts[0] : "<mrow>" + parts.joined() + "</mrow>"
    }

    static func element(for s: Unicode.Scalar, style: Style) -> String {
        if s == " " { return "<mspace width=\"0.25em\"/>" }
        let text = escape(String(Character(s == "-" ? "\u{2212}" : s)))
        if s.properties.isAlphabetic || identifierSymbols.contains(s) {
            return style == .vectorMatrix ? "<mi mathvariant=\"bold\">\(text)</mi>" : "<mi>\(text)</mi>"
        }
        return style == .vectorMatrix ? "<mo mathvariant=\"bold\">\(text)</mo>" : "<mo>\(text)</mo>"
    }

    static func escape(_ s: String) -> String {
        var out = ""
        // Scalars: "<" and a combining mark after it are one Character (#502).
        for ch in s.unicodeScalars {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\u{0}"..."\u{8}", "\u{B}"..."\u{1F}", "\u{FFFE}", "\u{FFFF}": break // not allowed in XML 1.0
            default: out.unicodeScalars.append(ch)
            }
        }
        return out
    }
}
