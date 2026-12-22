// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// Reads a common subset of TeX into equation items (#249): TeX entry from the keyboard and
/// pasted TeX. Letters, digits and operators; Greek letters and the symbols the LaTeX writer
/// knows; \frac; ^ and _ (braced or one token); \sqrt and \sqrt[n]; \sum, \prod, \int (and their
/// relatives) with limits; \left … \right fences; the spaces \, \; \quad. An unknown command
/// stays as its text. A missing argument is an empty slot. It fails only for groups and arguments
/// inside each other over `maxDepth` (#510).
public enum TeXReader {
    /// The parser calls itself for each level: 20,000 braces were too many for the stack of the main thread.
    /// 32 templates inside each other (`EquationCodec.Limits.maxDepth`) with extra braces are 130 levels.
    public static let maxDepth = 160

    /// The items of `tex`, or nil when it is too deep.
    public static func items(_ tex: String) -> [Item]? {
        var p = Parser(tokens: tokenize(tex))
        let items = p.sequence(stopAtBrace: false)
        return p.isTooDeep ? nil : items
    }

    /// Why `items` would not give back all that was typed (#499).
    public enum Problem: Equatable, Sendable {
        /// Something is missing or does not fit: an argument, a brace, \left or \right, a second ^ on one base.
        /// The reader puts in an empty slot, or drops it.
        case notComplete
        /// The reader keeps it as text (with its backslash).
        case unknownCommand(String)
    }

    /// The problem in `tex`, or nil. The parser finds it on its way, so it cannot differ from `items`.
    public static func problem(in tex: String) -> Problem? {
        var p = Parser(tokens: tokenize(tex))
        _ = p.sequence(stopAtBrace: false)
        // Too deep: `items` says so. The rest of the text was not read.
        if p.isTooDeep { return nil }
        return p.isIncomplete ? .notComplete : p.unknown.map { .unknownCommand("\\" + $0) }
    }

    /// True when `text` has TeX markup (a command, a script or a brace group), so Paste reads it
    /// as TeX when TeX entry is on.
    public static func looksLikeTeX(_ text: String) -> Bool {
        text.contains("\\") || text.contains("^") || text.contains("_") || text.contains("{")
    }

    // MARK: Tokens

    enum Token: Equatable {
        case command(String)  // without the backslash
        case char(Character)
    }

    static func tokenize(_ s: String) -> [Token] {
        var out: [Token] = []
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c == "\\" {
                var j = s.index(after: i)
                if j < s.endIndex, s[j].isASCII, s[j].isLetter {
                    while j < s.endIndex, s[j].isASCII, s[j].isLetter { j = s.index(after: j) }
                    out.append(.command(String(s[s.index(after: i)..<j])))
                    i = j
                } else if j < s.endIndex {
                    out.append(.command(String(s[j])))
                    i = s.index(after: j)
                } else {
                    out.append(.char("\\"))
                    i = j
                }
                continue
            }
            if !c.isWhitespace { out.append(.char(c)) }
            i = s.index(after: i)
        }
        return out
    }

    // MARK: Tables

    /// Control word -> character, from the LaTeX writer's tables, plus the usual aliases.
    static let commands: [String: Unicode.Scalar] = {
        var m: [String: Unicode.Scalar] = [:]
        // Greek first: \Delta is the letter, not the increment sign the symbol table also writes so.
        for table in [LaTeXWriter.greek, LaTeXWriter.symbols] {
            for (s, t) in table.sorted(by: { $0.key.value < $1.key.value })
            where t.hasPrefix("\\") && t.dropFirst().allSatisfy({ $0.isASCII && $0.isLetter }) {
                if m[String(t.dropFirst())] == nil { m[String(t.dropFirst())] = s }
            }
        }
        m["cdot"] = "\u{22C5}"
        for (a, s) in [("leq", "\u{2264}"), ("geq", "\u{2265}"), ("neq", "\u{2260}"), ("rightarrow", "\u{2192}"),
                       ("lbrace", "{"), ("rbrace", "}"), ("lvert", "|"), ("rvert", "|"),
                       ("epsilon", "\u{03F5}"), ("dots", "\u{2026}")] as [(String, Unicode.Scalar)] {
            m[a] = s
        }
        return m
    }()

    static let bigOperators: [String: BigOperator] = [
        "sum": .sum, "prod": .product, "coprod": .coproduct, "bigcup": .union, "bigcap": .intersection,
        "int": .integral, "iint": .doubleIntegral, "iiint": .tripleIntegral, "oint": .contourIntegral,
    ]

    static let spaces: [String: Unicode.Scalar] = [",": MathSpace.thin, ";": MathSpace.thick, "quad": MathSpace.em]

    // MARK: Parser

    struct Parser {
        var tokens: [Token]
        var i = 0
        /// `sequence` and `atom` inside each other: each way that the parser calls itself goes through one.
        private var depth = 0
        private(set) var isTooDeep = false

        init(tokens: [Token]) { self.tokens = tokens }
        /// See `Problem`. `unknown`: the first unknown command, with no backslash.
        var isIncomplete = false
        var unknown: String?

        var next: Token? { i < tokens.count ? tokens[i] : nil }

        /// One level down. False: too deep, and the text ends here for all callers.
        private mutating func enter() -> Bool {
            guard depth < TeXReader.maxDepth else {
                isTooDeep = true
                tokens = []
                return false
            }
            depth += 1
            return true
        }

        /// Items up to the end, or to the closing brace of the group (consumed).
        mutating func sequence(stopAtBrace: Bool, stopAtRight: Bool = false) -> [Item] {
            guard enter() else { return [] }
            defer { depth -= 1 }
            var out: [Item] = []
            while let t = next {
                if t == .char("}") {
                    if stopAtBrace { i += 1; return out }
                    isIncomplete = true // a brace with no opening one: dropped
                    i += 1
                    continue
                }
                if stopAtRight, t == .command("right") { return out }
                if t == .char("^") || t == .char("_") {
                    out.append(scripts())
                    continue
                }
                out += atom()
            }
            if stopAtBrace || stopAtRight { isIncomplete = true }
            return out
        }

        /// One argument: a brace group, or one token (a command with its own arguments).
        mutating func argument() -> [Item] {
            guard let t = next else { isIncomplete = true; return [] }
            if t == .char("{") {
                i += 1
                return sequence(stopAtBrace: true)
            }
            if t == .char("}") { isIncomplete = true; return [] }
            return atom()
        }

        /// ^ and _ after a base: a superscript, a subscript or both (sub first, MTEF order).
        mutating func scripts() -> Item {
            var sub: [Item]?, sup: [Item]?
            while let t = next, t == .char("^") || t == .char("_") {
                i += 1
                if (t == .char("^") ? sup : sub) != nil { isIncomplete = true }
                let a = argument()
                if t == .char("^") { sup = a } else { sub = a }
            }
            switch (sub, sup) {
            case let (b?, p?): return .template(Template(.subSuperscript, [Slot(items: b), Slot(items: p)]))
            case let (b?, nil): return .template(Template(.subscript, [Slot(items: b)]))
            default: return .template(Template(.superscript, [Slot(items: sup ?? [])]))
            }
        }

        /// The items of one token and its arguments.
        mutating func atom() -> [Item] {
            guard let t = next, enter() else { return [] }
            defer { depth -= 1 }
            i += 1
            switch t {
            case .char("{"): return sequence(stopAtBrace: true)
            case .char(let c):
                if c == "\\" { isIncomplete = true } // the last character, with no command after it
                return c.unicodeScalars.map { s in .char(Char(s == "-" ? AutoStyle.minus : s)) }
            case .command(let name):
                return command(name)
            }
        }

        mutating func command(_ name: String) -> [Item] {
            switch name {
            case "frac", "dfrac", "tfrac":
                let a = argument(), b = argument()
                return [.template(Template(name == "tfrac" ? .reducedFraction : .fraction, [Slot(items: a), Slot(items: b)]))]
            case "sqrt":
                var index: [Item]?
                if next == .char("[") {
                    i += 1
                    var idx: [Item] = []
                    while let t = next, t != .char("]") { idx += atom() }
                    if next == .char("]") { i += 1 } else { isIncomplete = true }
                    index = idx
                }
                let radicand = argument()
                if let index { return [.template(Template(.nthRoot, [Slot(items: radicand), Slot(items: index)]))] }
                return [.template(Template(.squareRoot, [Slot(items: radicand)]))]
            case "left":
                let open = delimiter()
                let content = sequence(stopAtBrace: false, stopAtRight: true)
                var close: Unicode.Scalar?? = .none
                if next == .command("right") {
                    i += 1
                    close = .some(delimiter())
                }
                return [.template(Template(fenceKind(open, close ?? nil), [Slot(items: content)]))]
            case "right":
                isIncomplete = true
                _ = delimiter() // a \right without \left: dropped
                return []
            default:
                if let op = TeXReader.bigOperators[name] { return [bigOperator(op)] }
                if let s = TeXReader.spaces[name] { return [.char(Char(s, style: .text))] }
                if let s = TeXReader.commands[name] {
                    let greek = (0x370...0x3FF).contains(s.value)
                    return [.char(Char(s, style: greek ? GreekLetters.style(for: s) : nil))]
                }
                // Unknown: its text, in the Text style.
                if unknown == nil { unknown = name }
                return ("\\" + name).unicodeScalars.map { .char(Char($0, style: .text)) }
            }
        }

        /// A big operator with the limits that follow it, and the next atom with its scripts as
        /// its operand (best guess: TeX has no operand; the operator takes one atom). \sum and \prod put
        /// limits over and under, integrals at the script places, as TeX does in display style.
        mutating func bigOperator(_ op: BigOperator) -> Item {
            var lower: [Item]?, upper: [Item]?
            // \limits / \nolimits, as the LaTeX writer puts them: the limit places come from the operator.
            while next == .command("limits") || next == .command("nolimits") { i += 1 }
            while let t = next, t == .char("^") || t == .char("_") {
                i += 1
                if (t == .char("^") ? upper : lower) != nil { isIncomplete = true }
                let a = argument()
                if t == .char("^") { upper = a } else { lower = a }
            }
            var operand = next == nil || next == .char("}") || next == .command("right") ? [] : atom()
            // The operand's own scripts belong to it: \sum x^2 is ∑ over x², not (∑x)² (#305).
            if !operand.isEmpty, let t = next, t == .char("^") || t == .char("_") { operand.append(scripts()) }
            let limits: Limits
            switch (lower != nil || upper != nil, upper != nil, op.isIntegral) {
            case (false, _, _): limits = .none
            case (true, true, false): limits = .underOver
            case (true, false, false): limits = .under
            case (true, true, true): limits = .subSup
            case (true, false, true): limits = .sub
            }
            var slots = [Slot(items: operand)]
            if limits.limitCount >= 1 { slots.append(Slot(items: lower ?? [])) }
            if limits.limitCount == 2 { slots.append(Slot(items: upper ?? [])) }
            return .template(Template(.bigOperator(op, limits), slots))
        }

        /// A \left / \right delimiter: nil for ".".
        mutating func delimiter() -> Unicode.Scalar? {
            guard let t = next else { isIncomplete = true; return nil }
            i += 1
            switch t {
            case .char("."): return nil
            case .char(let c): return c.unicodeScalars.first
            case .command(let n):
                let named: [String: Unicode.Scalar] = [
                    "{": "{", "}": "}", "|": "\u{2016}", "langle": "\u{27E8}", "rangle": "\u{27E9}",
                    "lfloor": "\u{230A}", "rfloor": "\u{230B}", "lceil": "\u{2308}", "rceil": "\u{2309}",
                    "lbrace": "{", "rbrace": "}", "lvert": "|", "rvert": "|", "Vert": "\u{2016}",
                ]
                if named[n] == nil, unknown == nil { unknown = n }
                return named[n]
            }
        }

        func fenceKind(_ open: Unicode.Scalar?, _ close: Unicode.Scalar?) -> TemplateKind {
            switch (open, close) {
            case ("(", ")"): .parentheses
            case ("[", "]"): .brackets
            case ("{", "}"): .braces
            case ("|", "|"): .absoluteValue
            default: .fence(open: open, close: close)
            }
        }
    }
}
