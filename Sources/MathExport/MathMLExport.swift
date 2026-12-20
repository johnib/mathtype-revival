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
    ]

    static func fenced(_ open: String, _ body: String, _ close: String) -> String {
        "<mrow><mo fence=\"true\" stretchy=\"true\">\(open)</mo>\(body)<mo fence=\"true\" stretchy=\"true\">\(close)</mo></mrow>"
    }

    /// A whole `<math>` element.
    public static func mathML(_ equation: Equation, display: Bool = false) -> String {
        "<math xmlns=\"\(namespace)\" display=\"\(display ? "block" : "inline")\">\(row(equation.root))</math>"
    }

    /// One slot as an `<mrow>`.
    public static func row(_ slot: Slot) -> String { "<mrow>" + nodes(slot).joined() + "</mrow>" }

    static func nodes(_ slot: Slot) -> [String] {
        var out: [String] = []
        let resolved = slot.resolved()
        var i = 0
        while i < slot.items.count {
            switch slot.items[i] {
            case .template(let t):
                let slots = t.slots.map { row($0) }
                if t.kind.isScript {
                    // The script takes the element on its left as its base; a function name
                    // keeps its U+2061 after the script (sin²x).
                    let apply = out.last == applyFunction
                    if apply { out.removeLast() }
                    let base = out.popLast() ?? "<mrow/>"
                    out.append(render(t.kind, base, slots))
                    if apply { out.append(applyFunction) }
                } else {
                    out.append(render(t.kind, nil, slots))
                }
                i += 1
            case .char(let c):
                let style = resolved[i].style
                if style == .function {
                    var name = ""
                    while i < slot.items.count, let d = slot.items[i].char, resolved[i].style == .function {
                        name.unicodeScalars.append(d.scalar)
                        i += 1
                        if resolved[i - 1].endsFunction { break }
                    }
                    out.append("<mi>\(escape(name))</mi>")
                    out.append(applyFunction)
                } else if style == .number {
                    var run = ""
                    while i < slot.items.count, let d = slot.items[i].char, resolved[i].style == .number {
                        run.unicodeScalars.append(d.scalar)
                        i += 1
                    }
                    out.append("<mn>\(escape(run))</mn>")
                } else if c.style == .text {
                    var run = ""
                    while i < slot.items.count, let d = slot.items[i].char, d.style == .text {
                        run.unicodeScalars.append(d.scalar)
                        i += 1
                    }
                    out.append("<mtext>\(escape(run))</mtext>")
                } else {
                    out.append(embellished(element(for: c.scalar, style: style), c.embellishments))
                    i += 1
                }
            }
        }
        return out
    }

    static func render(_ kind: TemplateKind, _ base: String?, _ slots: [String]) -> String {
        if let m = templates[kind] { return m(base, slots) }
        return "<mrow>" + (base ?? "") + slots.joined() + "</mrow>"
    }

    /// Identifiers that are not letters.
    static let identifierSymbols: Set<Unicode.Scalar> = ["\u{221E}", "\u{2202}", "\u{2207}", "\u{210F}", "\u{2113}", "\u{2205}"]

    static func element(for s: Unicode.Scalar, style: Style) -> String {
        if s == " " { return "<mspace width=\"0.25em\"/>" }
        let text = escape(String(Character(s == "-" ? "\u{2212}" : s)))
        if s.properties.isAlphabetic || identifierSymbols.contains(s) {
            return style == .vectorMatrix ? "<mi mathvariant=\"bold\">\(text)</mi>" : "<mi>\(text)</mi>"
        }
        return "<mo>\(text)</mo>"
    }

    static func escape(_ s: String) -> String {
        var out = ""
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(ch)
            }
        }
        return out
    }
}
