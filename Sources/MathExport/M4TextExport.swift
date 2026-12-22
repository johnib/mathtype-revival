// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// A template-kind lookup: a dictionary for the parameter-free kinds plus a function
/// for the M4 kinds, which carry parameters (matrix size, fence characters).
public struct TemplateTable<Mapping: Sendable>: Sendable {
    let lookup: @Sendable (TemplateKind) -> Mapping?
    public init(_ lookup: @escaping @Sendable (TemplateKind) -> Mapping?) { self.lookup = lookup }
    public subscript(kind: TemplateKind) -> Mapping? { lookup(kind) }
}

// MARK: LaTeX

extension LaTeXWriter {
    /// Control words the M4 mappings can emit (amsmath, mathtools, cancel, esint).
    static let m4Commands: Set<String> = [
        "langle", "rangle", "lfloor", "rfloor", "lceil", "rceil", "llbracket", "rrbracket",
        "sum", "prod", "coprod", "bigcup", "bigcap", "int", "iint", "iiint", "oint", "oiint", "oiiint",
        "ointclockwise", "ointctrclockwise", "limits", "nolimits",
        "overline", "underline", "cancel", "bcancel", "xcancel",
        "widetilde", "widehat", "overset", "underset", "frown", "smile", "overrightarrow", "overleftarrow",
        "overleftrightarrow", "underrightarrow", "underleftarrow", "underleftrightarrow", "rightharpoonup",
        "leftharpoonup", "overbrace", "underbrace", "overbracket", "underbracket",
        "xrightarrow", "xleftarrow", "xleftrightarrow", "xrightleftharpoons", "rightleftarrows",
        "begin", "end", "matrix", "array", "boxed", "dot", "ddot", "dddot", "ddddot", "bar", "tilde", "vec",
        "breve", "not", "prime", "backprime", "mathop", "hcancel", "hline", "substack", "mathrel", "rightharpoonup",
        "leftharpoondown", "rightarrow", "leftarrow", "scriptscriptstyle",
    ]

    static func fenceToken(_ s: Unicode.Scalar?) -> String {
        guard let s else { return "." }
        switch s {
        case "{": return "\\{"
        case "}": return "\\}"
        case "\u{27E8}": return "\\langle"
        case "\u{27E9}": return "\\rangle"
        case "\u{2016}": return "\\|"
        case "\u{230A}": return "\\lfloor"
        case "\u{230B}": return "\\rfloor"
        case "\u{2308}": return "\\lceil"
        case "\u{2309}": return "\\rceil"
        case "\u{27E6}": return "\\llbracket"
        case "\u{27E7}": return "\\rrbracket"
        default: return String(Character(s))
        }
    }

    static func operatorCommand(_ op: BigOperator) -> String {
        switch op {
        case .sum: "\\sum"
        case .product: "\\prod"
        case .coproduct: "\\coprod"
        case .union: "\\bigcup"
        case .intersection: "\\bigcap"
        case .integral: "\\int"
        case .doubleIntegral: "\\iint"
        case .tripleIntegral: "\\iiint"
        case .contourIntegral: "\\oint"
        case .areaIntegral: "\\oiint"
        case .volumeIntegral: "\\oiiint"
        case .clockwiseIntegral: "\\ointclockwise"
        case .counterClockwiseIntegral: "\\ointctrclockwise"
        }
    }

    /// Two arrows with no command of their own: a long arrow over a short one (or the other way), the short
    /// one at script size (#158).
    static func arrowPair(_ a: ArrowKind) -> String {
        switch a {
        case .largeOverSmall: "\\mathrel{\\substack{\\rightarrow\\\\\\scriptscriptstyle\\leftarrow}}"
        case .smallOverLarge: "\\mathrel{\\substack{\\scriptscriptstyle\\rightarrow\\\\\\leftarrow}}"
        case .largeOverSmallHarpoon: "\\mathrel{\\substack{\\rightharpoonup\\\\\\scriptscriptstyle\\leftharpoondown}}"
        case .smallOverLargeHarpoon: "\\mathrel{\\substack{\\scriptscriptstyle\\rightharpoonup\\\\\\leftharpoondown}}"
        default: "\\rightleftarrows"
        }
    }

    static func m4Mapping(_ kind: TemplateKind) -> TemplateMapping? {
        switch kind {
        case .fence(let o, let c):
            let l = fenceToken(o), r = fenceToken(c)
            // A space after \langle so a following letter does not join the control word.
            let sep = l.unicodeScalars.last.map { TokenString.isLetter($0) } == true ? " " : ""
            return { "\\left\(l)\(sep)\($0[0])\\right\(r)" }
        case .bigOperator(let op, let limits):
            let cmd = operatorCommand(op)
            // An operand that starts with a script would give it to the operator (#503).
            let operand: @Sendable (String) -> String = { $0.hasPrefix("'") || $0.hasPrefix("^") ? "{}" + $0 : $0 }
            switch limits {
            case .none: return { "\(cmd) \(operand($0[0]))" }
            case .under: return { "\(cmd)\\limits_{\($0[1])} \(operand($0[0]))" }
            case .underOver: return { "\(cmd)\\limits_{\($0[1])}^{\($0[2])} \(operand($0[0]))" }
            case .sub: return { "\(cmd)\\nolimits_{\($0[1])} \(operand($0[0]))" }
            case .subSup: return { "\(cmd)\\nolimits_{\($0[1])}^{\($0[2])} \(operand($0[0]))" }
            }
        case .bar(let b):
            switch b {
            case .over: return { "\\overline{\($0[0])}" }
            case .overDouble: return { "\\overline{\\overline{\($0[0])}}" }
            case .under: return { "\\underline{\($0[0])}" }
            case .underDouble: return { "\\underline{\\underline{\($0[0])}}" }
            case .strikeUp: return { "\\cancel{\($0[0])}" }
            // A horizontal strike is not the diagonal \cancel (hcancel package, #158).
            case .strikeHorizontal: return { "\\hcancel{\($0[0])}" }
            case .strikeDown: return { "\\bcancel{\($0[0])}" }
            case .strikeX: return { "\\xcancel{\($0[0])}" }
            }
        case .accent(let a):
            let cmd: String = switch a {
            case .tilde: "\\widetilde"
            case .hat: "\\widehat"
            case .arc: "\\overset{\\frown}"
            case .overRightArrow: "\\overrightarrow"
            case .overLeftArrow: "\\overleftarrow"
            case .overRightHarpoon: "\\overset{\\rightharpoonup}"
            case .overDoubleArrow: "\\overleftrightarrow"
            case .underRightArrow: "\\underrightarrow"
            case .underLeftArrow: "\\underleftarrow"
            case .underRightHarpoon: "\\underset{\\rightharpoonup}"
            case .underDoubleArrow: "\\underleftrightarrow"
            case .overBrace: "\\overbrace"
            case .underBrace: "\\underbrace"
            case .overBracket: "\\overbracket"
            case .underBracket: "\\underbracket"
            }
            return { "\(cmd){\($0[0])}" }
        case .labeledArrow(let a, let labels):
            let x: String? = switch a {
            case .right: "\\xrightarrow"
            case .left: "\\xleftarrow"
            case .both: "\\xleftrightarrow"
            case .harpoons: "\\xrightleftharpoons"
            default: nil
            }
            if let x {
                switch labels {
                case .upper: return { "\(x){\($0[0])}" }
                case .lower: return { "\(x)[\(optional($0[0]))]{}" }
                case .both: return { "\(x)[\(optional($0[1]))]{\($0[0])}" }
                }
            }
            let arrows = arrowPair(a)
            switch labels {
            case .upper: return { "\\overset{\($0[0])}{\(arrows)}" }
            case .lower: return { "\\underset{\($0[0])}{\(arrows)}" }
            case .both: return { "\\overset{\($0[0])}{\\underset{\($0[1])}{\(arrows)}}" }
            }
        case .matrix(let rows, let columns):
            return { s in
                let body = (0..<rows).map { r in (0..<columns).map { s[r * columns + $0] }.joined(separator: "&") }
                return "\\begin{matrix}" + joinRows(body) + "\\end{matrix}"
            }
        case .pile:
            return { "\\begin{array}{l}" + joinRows($0) + "\\end{array}" }
        case .box(let sides):
            // A full box is \boxed; other sides are an array's rules (#158).
            if sides == .all { return { "\\boxed{\($0[0])}" } }
            let spec = (sides.contains(.left) ? "|" : "") + "c" + (sides.contains(.right) ? "|" : "")
            let top = sides.contains(.top) ? "\\hline " : "", bottom = sides.contains(.bottom) ? "\\\\\\hline" : ""
            return { "\\begin{array}{\(spec)}\(top)\($0[0])\(bottom)\\end{array}" }
        case .limit(let p):
            switch p {
            case .under: return { "\\underset{\($0[1])}{\($0[0])}" }
            case .over: return { "\\overset{\($0[1])}{\($0[0])}" }
            case .overUnder: return { "\\overset{\($0[2])}{\\underset{\($0[1])}{\($0[0])}}" }
            }
        case .largeOperator(let l):
            let mode = l.isOverUnder ? "\\limits" : "\\nolimits"
            return { s in
                let lower = l.hasLower ? "_{\(s[1])}" : ""
                let upper = l.hasUpper ? "^{\(s[l.hasLower ? 2 : 1])}" : ""
                return "\\mathop{\(s[0])}\(mode)\(lower)\(upper)"
            }
        default:
            return nil
        }
    }

    /// A character token with its embellishments (innermost first).
    static func embellished(_ token: String, _ marks: [Embellishment]) -> String {
        // The degree sign is a superscript already: a group, so that a prime can follow it (#503).
        var t = token.hasPrefix("^") && !marks.isEmpty ? "{\(token)}" : token
        for e in marks {
            switch e {
            case .prime: t += "'"
            case .doublePrime: t += "''"
            case .triplePrime: t += "'''"
            case .backPrime: t = "{\\backprime}" + t
            case .dot: t = "\\dot{\(t)}"
            case .dot2: t = "\\ddot{\(t)}"
            case .dot3: t = "\\dddot{\(t)}"
            case .dot4: t = "\\ddddot{\(t)}"
            case .overBar: t = "\\bar{\(t)}"
            case .tilde: t = "\\tilde{\(t)}"
            case .hat: t = "\\hat{\(t)}"
            case .arcFrown: t = "\\overset{\\frown}{\(t)}"
            case .arcSmile: t = "\\breve{\(t)}"
            case .rightArrow: t = "\\vec{\(t)}"
            case .leftArrow: t = "\\overleftarrow{\(t)}"
            case .doubleArrow: t = "\\overleftrightarrow{\(t)}"
            case .rightHarpoon: t = "\\overset{\\rightharpoonup}{\(t)}"
            case .leftHarpoon: t = "\\overset{\\leftharpoonup}{\(t)}"
            case .underBar: t = "\\underline{\(t)}"
            case .underTilde: t = "\\underset{\\sim}{\(t)}"
            case .underArcFrown: t = "\\underset{\\frown}{\(t)}"
            case .underArcSmile: t = "\\underset{\\smile}{\(t)}"
            case .underRightArrow: t = "\\underrightarrow{\(t)}"
            case .underLeftArrow: t = "\\underleftarrow{\(t)}"
            case .underDoubleArrow: t = "\\underleftrightarrow{\(t)}"
            case .underRightHarpoon: t = "\\underset{\\rightharpoonup}{\(t)}"
            case .underLeftHarpoon: t = "\\underset{\\leftharpoonup}{\(t)}"
            case .underDot: t = "\\underset{.}{\(t)}"
            case .underDot2: t = "\\underset{..}{\(t)}"
            case .underDot3: t = "\\underset{...}{\(t)}"
            case .underDot4: t = "\\underset{....}{\(t)}"
            case .not: t = "\\not{\(t)}"
            case .slashUp: t = "\\cancel{\(t)}"
            case .strikeThrough: t = "\\hcancel{\(t)}"
            case .slashDown: t = "\\bcancel{\(t)}"
            case .crossOut: t = "\\xcancel{\(t)}"
            }
        }
        return t
    }
}

// MARK: MathML

extension MathMLWriter {
    static func mo(_ s: String, stretchy: Bool = true) -> String {
        "<mo stretchy=\"\(stretchy)\">\(escape(s))</mo>"
    }

    static func m4Mapping(_ kind: TemplateKind) -> TemplateMapping? {
        switch kind {
        case .fence(let o, let c):
            let l = o.map { String(Character($0)) } ?? "", r = c.map { String(Character($0)) } ?? ""
            return { _, s in fenced(l, s[0], r) }
        case .bigOperator(let op, let limits):
            let o = "<mo largeop=\"true\" movablelimits=\"false\">\(String(Character(op.scalar)))</mo>"
            switch limits {
            case .none: return { _, s in "<mrow>\(o)\(s[0])</mrow>" }
            case .under: return { _, s in "<mrow><munder>\(o)\(s[1])</munder>\(s[0])</mrow>" }
            case .underOver: return { _, s in "<mrow><munderover>\(o)\(s[1])\(s[2])</munderover>\(s[0])</mrow>" }
            case .sub: return { _, s in "<mrow><msub>\(o)\(s[1])</msub>\(s[0])</mrow>" }
            case .subSup: return { _, s in "<mrow><msubsup>\(o)\(s[1])\(s[2])</msubsup>\(s[0])</mrow>" }
            }
        case .bar(let b):
            let over = mo("\u{00AF}"), under = mo("_")
            switch b {
            case .over: return { _, s in "<mover accent=\"true\">\(s[0])\(over)</mover>" }
            case .overDouble: return { _, s in "<mover accent=\"true\"><mover accent=\"true\">\(s[0])\(over)</mover>\(over)</mover>" }
            case .under: return { _, s in "<munder accentunder=\"true\">\(s[0])\(under)</munder>" }
            case .underDouble: return { _, s in "<munder accentunder=\"true\"><munder accentunder=\"true\">\(s[0])\(under)</munder>\(under)</munder>" }
            case .strikeHorizontal: return { _, s in "<menclose notation=\"horizontalstrike\">\(s[0])</menclose>" }
            case .strikeUp: return { _, s in "<menclose notation=\"updiagonalstrike\">\(s[0])</menclose>" }
            case .strikeDown: return { _, s in "<menclose notation=\"downdiagonalstrike\">\(s[0])</menclose>" }
            case .strikeX: return { _, s in "<menclose notation=\"updiagonalstrike downdiagonalstrike\">\(s[0])</menclose>" }
            }
        case .accent(let a):
            let glyph: String = switch a {
            case .tilde: "\u{02DC}"
            case .hat: "\u{02C6}"
            case .arc: "\u{23DC}"
            case .overRightArrow, .underRightArrow: "\u{2192}"
            case .overLeftArrow, .underLeftArrow: "\u{2190}"
            case .overRightHarpoon, .underRightHarpoon: "\u{21C0}"
            case .overDoubleArrow, .underDoubleArrow: "\u{2194}"
            case .overBrace: "\u{23DE}"
            case .underBrace: "\u{23DF}"
            case .overBracket: "\u{23B4}"
            case .underBracket: "\u{23B5}"
            }
            let m = mo(glyph)
            if a.isBelow { return { _, s in "<munder accentunder=\"true\">\(s[0])\(m)</munder>" } }
            return { _, s in "<mover accent=\"true\">\(s[0])\(m)</mover>" }
        case .labeledArrow(let a, let labels):
            let glyph: String = switch a {
            case .right: "\u{2192}"
            case .left: "\u{2190}"
            case .both: "\u{2194}"
            case .double, .largeOverSmall, .smallOverLarge: "\u{21C4}"
            case .harpoons, .largeOverSmallHarpoon, .smallOverLargeHarpoon: "\u{21CC}"
            }
            let m = mo(glyph)
            switch labels {
            case .upper: return { _, s in "<mover>\(m)\(s[0])</mover>" }
            case .lower: return { _, s in "<munder>\(m)\(s[0])</munder>" }
            case .both: return { _, s in "<munderover>\(m)\(s[1])\(s[0])</munderover>" }
            }
        case .matrix(let rows, let columns):
            return { _, s in
                "<mtable>" + (0..<rows).map { r in
                    "<mtr>" + (0..<columns).map { "<mtd>\(s[r * columns + $0])</mtd>" }.joined() + "</mtr>"
                }.joined() + "</mtable>"
            }
        case .pile:
            return { _, s in "<mtable columnalign=\"left\">" + s.map { "<mtr><mtd>\($0)</mtd></mtr>" }.joined() + "</mtable>" }
        case .box(let sides):
            var n: [String] = []
            if sides == .all { n = ["box"] } else {
                if sides.contains(.top) { n.append("top") }
                if sides.contains(.bottom) { n.append("bottom") }
                if sides.contains(.left) { n.append("left") }
                if sides.contains(.right) { n.append("right") }
            }
            let notation = n.joined(separator: " ")
            return { _, s in "<menclose notation=\"\(notation)\">\(s[0])</menclose>" }
        case .limit(let p):
            switch p {
            case .under: return { _, s in "<munder>\(s[0])\(s[1])</munder>" }
            case .over: return { _, s in "<mover>\(s[0])\(s[1])</mover>" }
            case .overUnder: return { _, s in "<munderover>\(s[0])\(s[1])\(s[2])</munderover>" }
            }
        case .largeOperator(let l):
            let op: @Sendable ([String]) -> String = { s in "<mstyle displaystyle=\"true\">\(s[0])</mstyle>" }
            switch l {
            case .sup: return { _, s in "<msup>\(op(s))\(s[1])</msup>" }
            case .sub: return { _, s in "<msub>\(op(s))\(s[1])</msub>" }
            case .subSup: return { _, s in "<msubsup>\(op(s))\(s[1])\(s[2])</msubsup>" }
            case .over: return { _, s in "<mover>\(op(s))\(s[1])</mover>" }
            case .under: return { _, s in "<munder>\(op(s))\(s[1])</munder>" }
            case .overUnder: return { _, s in "<munderover>\(op(s))\(s[1])\(s[2])</munderover>" }
            }
        default:
            return nil
        }
    }

    /// Spacing (non-combining) forms of the marks, for `<mo>`.
    static let spacingMarks: [Unicode.Scalar: String] = [
        "\u{0307}": "\u{02D9}", "\u{0308}": "\u{00A8}", "\u{0305}": "\u{00AF}", "\u{0303}": "\u{02DC}",
        "\u{0302}": "\u{02C6}", "\u{0306}": "\u{02D8}", "\u{0311}": "\u{2322}", "\u{20D7}": "\u{2192}",
        "\u{20D6}": "\u{2190}", "\u{20E1}": "\u{2194}", "\u{20D1}": "\u{21C0}", "\u{20D0}": "\u{21BC}",
    ]

    /// A character element with its embellishments: primes as superscripts, marks over / under.
    static func embellished(_ element: String, _ marks: [Embellishment]) -> String {
        var e = element
        for m in marks {
            let g = m.scalar.map { spacingMarks[$0] ?? String(Character($0)) } ?? ""
            switch m.placement {
            case .after: e = "<msup>\(e)<mo>\(g)</mo></msup>"
            case .before: e = "<mrow><mo>\(g)</mo>\(e)</mrow>"
            case .over: e = "<mover accent=\"true\">\(e)<mo>\(g)</mo></mover>"
            case .under: e = "<munder accentunder=\"true\">\(e)<mo>\(g)</mo></munder>"
            case .strike:
                let n = switch m {
                case .strikeThrough: "horizontalstrike"
                case .slashDown: "downdiagonalstrike"
                case .crossOut: "updiagonalstrike downdiagonalstrike"
                default: "updiagonalstrike"
                }
                e = "<menclose notation=\"\(n)\">\(e)</menclose>"
            }
        }
        return e
    }
}
