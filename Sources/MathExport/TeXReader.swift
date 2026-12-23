// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MathCore

/// Reads TeX into equation items (#249): TeX entry from the keyboard and pasted TeX. It reads all that
/// `LaTeXWriter` writes for Copy as LaTeX (#514; a property test compares the LaTeX of random equations
/// with the LaTeX of what was read), and the usual other names for the same things. The user guide lists
/// the commands. An unknown command stays as its text. A missing argument is an empty slot. It fails only for
/// things inside each other over `maxDepth` (#510).
///
/// LaTeX has less than the equation: sizes, fonts, nudges and row alignments are not in it, and some
/// different things have the same LaTeX (`\overleftarrow{x}` is a mark on x or a template with x in it).
/// The reader then takes the simple one: a mark on one character, a template around more.
public enum TeXReader {
    /// The parser calls itself for each level: 20,000 braces were too many for the stack of the main thread.
    /// 32 templates inside each other (`EquationCodec.Limits.maxDepth`) are up to 230 levels, as the LaTeX writer
    /// writes a colored long division.
    public static let maxDepth = 300

    /// The items of `tex`, or nil when it is too deep.
    public static func items(_ tex: String) -> [Item]? {
        var p = Parser(tokens: tokenize(tex))
        let list = p.list(until: [])
        return p.isTooDeep ? nil : p.items(list)
    }

    /// Why `items` would not give back all that was typed (#499).
    public enum Problem: Equatable, Sendable {
        /// Something is missing or does not fit: an argument, a brace, \left or \right, a second ^ on one base.
        /// The reader puts in an empty slot, or drops it.
        case notComplete
        /// The reader keeps it as text (with its backslash).
        case unknownCommand(String)
        /// The reader drops it: what comes after it keeps the color from before (#540).
        case unknownColor(String)
    }

    /// The problem in `tex`, or nil. The parser finds it on its way, so it cannot differ from `items`. Nil too
    /// when `items` gives nothing: that is a matter of room, not of the TeX.
    public static func problem(in tex: String) -> Problem? {
        var p = Parser(tokens: tokenize(tex))
        _ = p.list(until: [])
        if p.isTooDeep { return nil }
        // First: the reader drops it, and an unknown command shows as text.
        if let c = p.unknownColor { return .unknownColor(c) }
        return p.isIncomplete || !p.openEquations.isEmpty ? .notComplete : p.unknown.map { .unknownCommand("\\" + $0) }
    }

    /// True when `text` has TeX markup (a command, a script or a brace group), so Paste reads it
    /// as TeX when TeX entry is on.
    public static func looksLikeTeX(_ text: String) -> Bool {
        text.contains("\\") || text.contains("^") || text.contains("_") || text.contains("{")
    }

    // MARK: Tokens

    enum Token: Hashable {
        case command(String)  // without the backslash
        case char(Unicode.Scalar)
        case rowSpace // between `\\` or `\\*` and a `[` or `*`: only there a space can change the equation (#541)
    }

    /// True when `text` has more than one line; spaces and new lines around it do not count. Only then a % starts a
    /// comment, as in a TeX file. In one line, as a person types it, it is a percent sign: `50% of x` is not 50 (#545).
    public static func hasLines(_ text: String) -> Bool {
        let a = text.unicodeScalars
        guard let newline = a.firstIndex(where: isNewline) else { return false }
        guard let first = a.firstIndex(where: { !$0.properties.isWhitespace }),
              let last = a.lastIndex(where: { !$0.properties.isWhitespace }) else { return false }
        return newline > first ? newline < last : a[first...last].contains(where: isNewline)
    }

    /// `entry` with `pasted` after it: one line, or with the new lines when one of the two has more lines. The other one
    /// can have a percent sign, which must not start a comment then: it becomes `\%`.
    public static func joined(_ entry: String, _ pasted: String) -> String {
        func percentSigns(_ s: String) -> String {
            var out = "", isEscaped = false
            for c in s {
                out += c == "%" && !isEscaped ? "\\%" : String(c)
                isEscaped = c == "\\" && !isEscaped
            }
            return out
        }
        let entryHasLines = hasLines(entry), pastedHasLines = hasLines(pasted), hasLines = entryHasLines || pastedHasLines
        let text = String(pasted.map { hasLines && $0.isNewline ? "\n" : $0.isWhitespace ? " " : $0 })
        guard hasLines else { return entry + text }
        return (entryHasLines ? entry : percentSigns(entry)) + (pastedHasLines ? text : percentSigns(text))
    }

    /// Spaces are dropped, but not in the group of a text command. There $...$ and \(...\) are math again. A comment
    /// (from a % to the end of the line, and the spaces that start the next one) is no token (`hasLines`), and ~ is a
    /// space (#545).
    static func tokenize(_ s: String) -> [Token] {
        var out: [Token] = []
        // Scalars: a letter and a combining mark after it are one Character.
        let a = Array(s.unicodeScalars), hasComments = hasLines(s)
        var i = 0
        var spaceAt = -1 // the place in `out` of the last space that was dropped
        // The \text groups that are open and the math in them, each with its open braces. `isText`: the last one is text.
        var outer: [(isText: Bool, braces: Int)] = []
        var isText = false, braces = 0
        func open(text: Bool) {
            outer.append((isText, braces))
            (isText, braces) = (text, 0)
        }
        func close() { if let o = outer.popLast() { (isText, braces) = o } }
        while i < a.count {
            let c = a[i]
            i += 1
            switch c {
            case "\\":
                let start = i
                while i < a.count, TokenString.isLetter(a[i]) { i += 1 }
                if i > start {
                    out.append(.command(String(String.UnicodeScalarView(a[start..<i]))))
                } else if i < a.count {
                    out.append(.command(String(a[i])))
                    if a[i] == "(", isText { open(text: false) }
                    if a[i] == ")", !isText, braces == 0 { close() }
                    i += 1
                } else {
                    out.append(.char("\\"))
                }
                continue
            case "%" where hasComments:
                while i < a.count, !isNewline(a[i]) { i += 1 }
                while i < a.count, a[i].properties.isWhitespace { i += 1 }
                continue
            case "~":
                out.append(isText ? .char(" ") : .command(" "))
                continue
            case "$":
                if isText { open(text: false) } else if braces == 0 { close() }
            case "{":
                if !isText, case .command(let name)? = out.last, textCommands.contains(name) { open(text: true) }
                braces += 1
            case "}":
                if !isText, braces == 0, !outer.isEmpty { close() } // the math in the text has no end: an error
                braces = max(0, braces - 1)
                if isText, braces == 0 { close() }
            default: break
            }
            if !isText, c.properties.isWhitespace {
                spaceAt = out.count
                continue
            }
            if spaceAt == out.count, c == "[" || c == "*",
               out.last == .command("\\") || out.suffix(2) == [.command("\\"), .char("*")] { out.append(.rowSpace) }
            out.append(.char(c))
        }
        return out
    }

    private static func isNewline(_ c: Unicode.Scalar) -> Bool {
        (0x0A...0x0D).contains(c.value) || c == "\u{85}" || c == "\u{2028}" || c == "\u{2029}"
    }

    // MARK: Tables

    static let textCommands: Set<String> = ["text", "textrm", "textnormal", "mbox"]

    /// Command of one token -> character: control words and symbols (`\{`), from the LaTeX writer's
    /// tables, plus the usual other names.
    static let commands: [String: Unicode.Scalar] = {
        var m: [String: Unicode.Scalar] = [:]
        // Greek first: \Delta is the letter, not the increment sign the symbol table also writes so.
        for table in [LaTeXWriter.greek, LaTeXWriter.symbols] {
            for (s, t) in table.sorted(by: { $0.key.value < $1.key.value }) {
                if case .command(let name)? = tokenize(t).first, tokenize(t).count == 1, m[name] == nil { m[name] = s }
            }
        }
        m["cdot"] = "\u{22C5}"
        m["sim"] = "\u{223C}"
        for (a, s) in [("leq", "\u{2264}"), ("geq", "\u{2265}"), ("neq", "\u{2260}"), ("rightarrow", "\u{2192}"),
                       ("gets", "\u{2190}"), ("iff", "\u{21D4}"), ("implies", "\u{21D2}"), ("land", "\u{2227}"),
                       ("lor", "\u{2228}"), ("lnot", "\u{00AC}"), ("setminus", "\\"), ("varnothing", "\u{2205}"),
                       ("prime", "\u{2032}"), ("backprime", "\u{2035}"), ("degree", "\u{00B0}"),
                       ("lbrace", "{"), ("rbrace", "}"), ("lvert", "|"), ("rvert", "|"), ("mid", "|"), ("vert", "|"),
                       ("lbrack", "["), ("rbrack", "]"), ("|", "\u{2016}"), ("Vert", "\u{2016}"),
                       ("lfloor", "\u{230A}"), ("rfloor", "\u{230B}"), ("lceil", "\u{2308}"), ("rceil", "\u{2309}"),
                       ("epsilon", "\u{03F5}"), ("dots", "\u{2026}"), ("rightharpoonup", "\u{21C0}"),
                       ("leftharpoonup", "\u{21BC}"), ("rightharpoondown", "\u{21C1}"), ("leftharpoondown", "\u{21BD}"),
                       ("frown", "\u{2322}"), ("smile", "\u{2323}")] as [(String, Unicode.Scalar)] {
            m[a] = s
        }
        return m
    }()

    /// Characters that the writer makes from more tokens (`\mathbb{R}`, `\not\subset`), by the first one,
    /// longest first.
    static let literals: [Token: [(tokens: [Token], scalar: Unicode.Scalar)]] = {
        var m: [Token: [(tokens: [Token], scalar: Unicode.Scalar)]] = [:]
        let more: [Unicode.Scalar: String] = ["\u{2260}": "\\not=", "\u{2209}": "\\not\\in"]
        for table in [LaTeXWriter.symbols, more] {
            for (s, t) in table where s != "\u{00B0}" && s != "^" && !t.hasPrefix("'") { // a script; marks
                let tokens = tokenize(t)
                if tokens.count > 1 { m[tokens[0], default: []].append((tokens, s)) }
            }
        }
        return m.mapValues { $0.sorted { $0.tokens.count > $1.tokens.count } }
    }()

    static let bigOperators: [String: BigOperator] = Dictionary(uniqueKeysWithValues: BigOperator.allCases.map {
        (String(LaTeXWriter.operatorCommand($0).dropFirst()), $0)
    })

    static let spaces: [String: [Unicode.Scalar]] = [
        ",": [MathSpace.thin], "thinspace": [MathSpace.thin], ":": [MathSpace.thick], ";": [MathSpace.thick],
        "quad": [MathSpace.em], "qquad": [MathSpace.em, MathSpace.em], "!": [], " ": [" "],
    ]

    /// Commands with no part in the equation: they are dropped.
    static let ignored: Set<String> = ["displaystyle", "textstyle", "scriptstyle", "scriptscriptstyle",
                                       "(", ")", "[", "]", "nonumber", "notag"]

    /// The colors that LaTeX knows with no package option.
    static let colors: [String: EquationColor] = [
        "black": .black, "white": EquationColor(red: 255, green: 255, blue: 255),
        "red": EquationColor(red: 255, green: 0, blue: 0), "green": EquationColor(red: 0, green: 255, blue: 0),
        "blue": EquationColor(red: 0, green: 0, blue: 255), "cyan": EquationColor(red: 0, green: 255, blue: 255),
        "magenta": EquationColor(red: 255, green: 0, blue: 255), "yellow": EquationColor(red: 255, green: 255, blue: 0),
    ]

    /// Text symbols, with the `{}` after them.
    static let textSymbols: [String: Unicode.Scalar] = [
        "textbackslash": "\\", "textasciicircum": "^", "textasciitilde": "~", "textdagger": "\u{2020}",
    ]

    /// Function names that the Math style does not make itself.
    static let moreFunctions: Set<String> = ["limsup", "liminf", "hom", "Pr", "arccot", "arcsec", "arccsc", "sech", "csch"]

    /// Operators that have the next ^ and _ over and under them in display style (LaTeX, amsopn; the braces of mathtools
    /// too), and `\mathop{}` and `\operatorname*{}`. The other function names have them at the side (#543).
    static let limitOperators: Set<String> = Set(LaTeXWriter.limitNames).union(LaTeXWriter.limitAccents)
        .union(["limsup", "liminf", "Pr"])

    static func isFunction(_ name: String) -> Bool {
        AutoStyle.functionNames.contains(name) || moreFunctions.contains(name)
    }

    /// Commands with one argument: a mark for one character, a template for more.
    static let around: [String: (mark: Embellishment?, template: TemplateKind?)] = [
        "dot": (.dot, nil), "ddot": (.dot2, nil), "dddot": (.dot3, nil), "ddddot": (.dot4, nil),
        "bar": (.overBar, .bar(.over)), "tilde": (.tilde, .accent(.tilde)), "hat": (.hat, .accent(.hat)),
        "breve": (.arcSmile, nil), "vec": (.rightArrow, .accent(.overRightArrow)),
        "overleftarrow": (.leftArrow, .accent(.overLeftArrow)), "overrightarrow": (nil, .accent(.overRightArrow)),
        "overleftrightarrow": (.doubleArrow, .accent(.overDoubleArrow)),
        "underleftarrow": (.underLeftArrow, .accent(.underLeftArrow)),
        "underrightarrow": (.underRightArrow, .accent(.underRightArrow)),
        "underleftrightarrow": (.underDoubleArrow, .accent(.underDoubleArrow)),
        "overline": (nil, .bar(.over)), "underline": (.underBar, .bar(.under)),
        "not": (.not, .bar(.strikeUp)), "cancel": (.slashUp, .bar(.strikeUp)), "bcancel": (.slashDown, .bar(.strikeDown)),
        "hcancel": (.strikeThrough, .bar(.strikeHorizontal)), "xcancel": (.crossOut, .bar(.strikeX)),
        "widetilde": (nil, .accent(.tilde)), "widehat": (nil, .accent(.hat)),
        "overbrace": (nil, .accent(.overBrace)), "underbrace": (nil, .accent(.underBrace)),
        "overbracket": (nil, .accent(.overBracket)), "underbracket": (nil, .accent(.underBracket)),
        "boxed": (nil, .box(.all)),
    ]

    /// The accents that are no mark of the palette, with their combining character.
    static let accents: [String: Unicode.Scalar] = Dictionary(uniqueKeysWithValues: LaTeXWriter.accents.map { ($1, $0) })
        .filter { around[$0.key] == nil }
    /// The combining character of a mark, for the letters that have it in them.
    static let combining: [Embellishment: Unicode.Scalar] = Dictionary(uniqueKeysWithValues: LaTeXWriter.accents.compactMap { s, name in
        around[name]?.mark.map { ($0, s) }
    })

    /// `\overset{first}{...}` and `\underset{first}{...}` that are a mark or an accent.
    static let set: [String: [[Token]: (mark: Embellishment, template: TemplateKind?)]] = [
        "overset": [tokenize("\\frown"): (.arcFrown, .accent(.arc)),
                    tokenize("\\rightharpoonup"): (.rightHarpoon, .accent(.overRightHarpoon)),
                    tokenize("\\leftharpoonup"): (.leftHarpoon, nil)],
        "underset": [tokenize("\\sim"): (.underTilde, nil), tokenize("\\frown"): (.underArcFrown, nil),
                     tokenize("\\smile"): (.underArcSmile, nil),
                     tokenize("\\rightharpoonup"): (.underRightHarpoon, .accent(.underRightHarpoon)),
                     tokenize("\\leftharpoonup"): (.underLeftHarpoon, nil), tokenize("."): (.underDot, nil),
                     tokenize(".."): (.underDot2, nil), tokenize("..."): (.underDot3, nil),
                     tokenize("...."): (.underDot4, nil)],
    ]

    /// Labeled arrows: `\xrightarrow[lower]{upper}`, and the arrows that are the base of \overset and \underset.
    static let arrows: [String: ArrowKind] = ["xrightarrow": .right, "xleftarrow": .left, "xleftrightarrow": .both,
                                              "xrightleftharpoons": .harpoons]
    static let arrowBases: [[Token]: ArrowKind] = Dictionary(uniqueKeysWithValues:
        [ArrowKind.double, .largeOverSmall, .smallOverLarge, .largeOverSmallHarpoon, .smallOverLargeHarpoon].map {
            (tokenize(LaTeXWriter.arrowPair($0)), $0)
        })

    /// Environments with cells: the fence around them.
    static let environments: [String: TemplateKind?] = [
        "array": nil, "matrix": nil, "smallmatrix": nil, "aligned": nil, "align": nil, "align*": nil, "split": nil,
        "gathered": nil, "gather": nil, "gather*": nil, "cases": .fence(open: "{", close: nil), "pmatrix": .parentheses,
        "bmatrix": .brackets, "Bmatrix": .braces, "vmatrix": .absoluteValue, "Vmatrix": .fence(open: "\u{2016}", close: "\u{2016}"),
    ]

    /// Environments around a whole equation: only what is in them counts (#649).
    static let wholeEquations: Set<String> = ["equation", "equation*", "displaymath", "math"]

    // MARK: Parser

    /// What was read, before the function names are known: `\sin` is the letters s, i, n of the Math
    /// style, which makes them a function name.
    enum Part {
        case item(Item)
        case name([Char])

        /// The one character, or the last letter of a function name: a prime goes on it.
        var last: Char? {
            switch self {
            case .item(let i): i.char
            case .name(let n): n.last
            }
        }
    }

    /// A list of parts. `single`: the last thing read gave one part, so a prime after it is its mark. `endsInScript`: it
    /// was a script of this list, so its base cannot take the same one again; braces around both close them (#550).
    struct List {
        var parts: [Part] = []
        var single = false
        private(set) var endsInScript = false

        var template: Template? {
            guard parts.count == 1, case .item(.template(let t)) = parts[0] else { return nil }
            return t
        }
        /// The only part, when it is a character (a `\sum` with nothing after it too).
        var char: Char? {
            if let t = template, case .bigOperator(let op, .none) = t.kind, t.slots[0].isEmpty,
               LaTeXWriter.symbols[op.scalar] != nil {
                return Char(op.scalar, color: t.color)
            }
            guard parts.count == 1, case .item(.char(let c)) = parts[0] else { return nil }
            return c
        }
        mutating func add(_ new: [Part]) {
            guard !new.isEmpty else { return }
            parts += new
            single = new.count == 1
            endsInScript = false
        }
        mutating func add(script: Item) {
            add([.item(script)])
            endsInScript = true
        }
    }

    struct Parser {
        let tokens: [Token]
        var i = 0
        /// The tokens that end the list being read.
        private var stops: Set<Token> = []
        /// What a style or color command before it, in the same or an outer group, sets.
        private var style: Style?
        private var color: EquationColor?
        /// `unit` and `atom` inside each other: each way that the parser calls itself goes through one.
        private var depth = 0
        private(set) var isTooDeep = false
        /// Where the last `\color[...]{...}` ends. The writer puts one thing into each color group, so what
        /// starts here is that thing, up to the end of the group.
        private var colorEnd = -1
        /// See `Problem`. `unknown`: the first unknown command, with no backslash.
        private(set) var isIncomplete = false
        /// `\begin{equation}` with no `\end` yet (#649).
        var openEquations: [String] = []
        private(set) var unknown: String?
        private(set) var unknownColor: String?

        /// For each `{`, the index after its `}`; with no `}`, one more than all tokens. Else 0.
        private let groupEnds: [Int]

        init(tokens: [Token]) {
            self.tokens = tokens
            var ends = Array(repeating: 0, count: tokens.count), open: [Int] = []
            for (k, t) in tokens.enumerated() {
                if t == .char("{") { open.append(k); ends[k] = tokens.count + 1 }
                if t == .char("}"), let start = open.popLast() { ends[start] = k + 1 }
            }
            groupEnds = ends
        }

        private var next: Token? { i < tokens.count ? tokens[i] : nil }
        /// The next token ends this list.
        private var atEnd: Bool { next.map(stops.contains) ?? true }

        private func has(_ t: [Token], at k: Int? = nil) -> Bool {
            let k = k ?? i
            return k + t.count <= tokens.count && tokens[k..<(k + t.count)].elementsEqual(t)
        }
        private func has(_ tex: String, at k: Int? = nil) -> Bool { has(TeXReader.tokenize(tex), at: k) }

        /// A `{` with its `}` is next.
        private var isGroup: Bool { i < tokens.count && (1...tokens.count).contains(groupEnds[i]) }

        /// The index after the group that starts at `k` (`k` + 1 when there is none).
        private func end(ofGroupAt k: Int) -> Int {
            min(k < tokens.count && groupEnds[k] > 0 ? groupEnds[k] : k + 1, tokens.count)
        }

        /// Consumes `t`, which must be here.
        private mutating func close(_ t: Token) {
            if next == t { i += 1 } else { isIncomplete = true }
        }

        /// Skips the group that must be here, and gives its tokens without the braces.
        private mutating func rawGroup() -> ArraySlice<Token> {
            let start = i, closed = isGroup
            i = end(ofGroupAt: i)
            guard closed else { isIncomplete = true; return [] }
            return tokens[(start + 1)..<(i - 1)]
        }

        /// One level down. False: too deep, and the text ends here for all callers.
        private mutating func enter() -> Bool {
            guard depth < TeXReader.maxDepth else {
                isTooDeep = true
                i = tokens.count
                return false
            }
            depth += 1
            return true
        }

        // MARK: Lists

        /// Everything up to one of `stops` (not consumed) or the end. A color set in it ends with it.
        mutating func list(until stops: Set<Token>) -> List {
            let outer = (self.stops, color)
            self.stops = stops
            defer { (self.stops, color) = outer }
            var out = List()
            while !atEnd {
                if next == .char("}") { isIncomplete = true; i += 1; continue } // a } without {
                unit(&out)
            }
            return out
        }

        /// `{...}`: its content.
        private mutating func group() -> List {
            i += 1
            let out = list(until: [.char("}")])
            close(.char("}"))
            return out
        }

        /// One argument: a brace group, or one token (a command with its own arguments).
        private mutating func argument() -> List {
            if next == .char("{") { return group() }
            var out = List()
            if !atEnd, next != .char("}") { out.add(atom()) } else { isIncomplete = true }
            return out
        }

        private mutating func argument(style s: Style?) -> List {
            let old = style
            style = s
            defer { style = old }
            return argument()
        }

        /// `[...]`, or nil when there is none.
        private mutating func optional() -> List? {
            guard next == .char("[") else { return nil }
            i += 1
            let out = list(until: [.char("]"), .char("}")])
            close(.char("]"))
            return out
        }

        /// The items of a list: each function name in the Math style, if the letters around it leave it that
        /// name (`\sin h` is not sinh), else in the Function style.
        func items(_ list: List) -> [Item] {
            var out: [Item] = []
            var names: [Range<Int>] = []
            for p in list.parts {
                switch p {
                case .item(let i): out.append(i)
                case .name(let n):
                    names.append(out.count..<(out.count + n.count))
                    out += n.map(Item.char)
                }
            }
            guard !names.isEmpty else { return out }
            let r = Slot(items: out).resolved()
            for n in names where !n.allSatisfy({ r[$0].style == .function && r[$0].endsFunction == ($0 == n.upperBound - 1) })
                || (n.lowerBound > 0 && r[n.lowerBound - 1].style == .function && !r[n.lowerBound - 1].endsFunction) {
                for k in n { if case .char(var c) = out[k] { c.style = .function; out[k] = .char(c) } }
            }
            return out
        }

        private func slot(_ l: List) -> Slot { Slot(items: items(l)) }

        private func template(_ kind: TemplateKind, _ slots: [Slot]) -> Part {
            var t = Template(kind, slots)
            t.color = color
            return .item(.template(t))
        }

        private func character(_ s: Unicode.Scalar, _ own: Style? = nil) -> Part {
            .item(.char(Char(s, style: style ?? own, color: color)))
        }

        // MARK: Units

        /// One thing with what belongs to it, at the end of `out`: an atom, a script on what is before it, a
        /// prime, or a group with a meaning (an empty base, `{a}/{b}`, a mark on the left).
        private mutating func unit(_ out: inout List) {
            guard enter() else { return }
            defer { depth -= 1 }
            switch next {
            case .char("^"), .char("_"):
                // A second ^ or _ on one base.
                if out.endsInScript, case .item(.template(let t))? = out.parts.last,
                   t.kind == .subSuperscript || t.kind == (next == .char("^") ? .superscript : .subscript) { isIncomplete = true }
                scripts(&out)
            case .char("'"): prime(&out)
            // Curly ones, as in a formula from a web page (#604).
            case .char("\u{2019}") where !out.parts.isEmpty, .char("\u{2B9}") where !out.parts.isEmpty, .char("\u{2BC}") where !out.parts.isEmpty:
                prime(&out)
            case .char("\u{201D}") where !out.parts.isEmpty: prime(&out); addPrime(&out)
            case .char("{"): braces(&out)
            default:
                let start = i
                let parts = atom()
                out.add(withLimits(parts, readFrom: start))
            }
        }

        /// `parts`, an atom that starts at `start`, with the ^ and _ over and under it that TeX puts there: after
        /// \lim, \max or a brace, as in display style, or as \limits and \nolimits say (#543). Else `parts`, and the
        /// scripts follow at the side.
        private mutating func withLimits(_ parts: [Part], readFrom start: Int) -> [Part] {
            guard start < tokens.count, case .command(let name) = tokens[start], let last = parts.last else { return parts }
            if case .item(.template(let t)) = last {
                // These two have read what belongs to them.
                if case .largeOperator = t.kind { return parts }
                if case .bigOperator = t.kind, name != "mathop" { return parts }
            }
            var over = switch name {
            case "operatorname": has("*", at: start + 1)
            case "mathop": !has("{{\\color", at: start + 1) // else the writer's colored function name
            default: TeXReader.limitOperators.contains(name)
            }
            guard over || name == "operatorname" || TeXReader.isFunction(name) || TeXReader.bigOperators[name] != nil else { return parts }
            while next == .command("limits") || next == .command("nolimits") {
                over = next == .command("limits")
                i += 1
            }
            guard over, next == .char("^") || next == .char("_"), case .template(let t) = script() else { return parts }
            if next == .char("^") || next == .char("_") { isIncomplete = true }
            let kind: ScriptPlacement = t.kind == .superscript ? .over : t.kind == .subscript ? .under : .overUnder
            return [template(.limit(kind), [slot(List(parts: parts))] + t.slots)]
        }

        private mutating func braces(_ out: inout List) {
            if let s = literal() { return out.add([character(s)]) }
            if has("{\\backprime}") {
                i += 3
                var marked = List()
                if next == .char("'") {
                    i += 1
                    marked.add([character("\u{2032}")])
                } else if case .command(let n)? = next, let op = TeXReader.bigOperators[n] {
                    i += 1
                    marked.add([character(op.scalar)])
                } else if !atEnd, next != .char("^"), next != .char("_") {
                    unit(&marked)
                }
                if marked.char != nil { return out.add([mark(marked, .backPrime)]) }
                out.add([.item(.char(Char(MathSpace.zero, style: .text, embellishments: [.backPrime], color: color)))])
                return out.add(marked.parts)
            }
            let after = end(ofGroupAt: i)
            if has([.char("/"), .char("{")], at: after), !has("{\\color"), !has("{\\color", at: after + 1) {
                let a = argument()
                i += 1
                let b = argument()
                return out.add([template(.slashFraction, [slot(a), slot(b)])])
            }
            guard after == i + 2, has("{}") else { return out.add(group().parts) }
            // An empty base.
            let colored = i == colorEnd
            i += 2
            let numeratorEnd = end(ofGroupAt: i + 1)
            if next == .char("^"), has([.char("/"), .char("_")], at: numeratorEnd) {
                i += 1
                let reduced = has("{\\scriptscriptstyle") && has("{\\scriptscriptstyle", at: numeratorEnd + 2)
                let a = argument()
                i += 2
                let b = argument()
                return out.add([template(reduced ? .reducedDiagonalFraction : .diagonalFraction, [slot(a), slot(b)])])
            }
            if next == .char("'") { out.single = false; return } // the prime is a character of its own
            guard next == .char("^") || next == .char("_") else { return }
            // After a script, a prime or a degree sign, which cannot have one more: x^{2}{}_{i}, f'{}_{i}^{2}.
            if case .item(.template(let t))? = out.parts.last, t.kind.isScript { return scripts(&out) }
            let last = out.parts.last?.last, first = next
            guard case .template(var t) = script() else { return }
            if let last, last.color == color {
                // In a group (\boldsymbol{'}) it is not a script of the base.
                let plain = last.embellishments.isEmpty && ![.text, .vectorMatrix, .function].contains(last.style)
                let primed = last.embellishments.last?.placement == .after || plain && last.scalar == "\u{2032}"
                if plain && last.scalar == "\u{00B0}" && t.kind != .subscript
                    || primed && t.kind == .subSuperscript && first == .char("_") {
                    return out.add(script: .template(t))
                }
            }
            // Else {}^{14}C: before the next thing. At the start with no next thing: a script with no base.
            // The writer gives a left script its color, so one in a colored template with no color is not one.
            if colored || color == nil && (!out.parts.isEmpty || startsOperand) {
                t.kind = t.kind == .superscript ? .leftSuperscript : t.kind == .subscript ? .leftSubscript : .leftSubSuperscript
                t.color = color
            }
            out.add(script: .template(t))
        }

        /// The next thing can have scripts on its left: not the end, a script, an operator or a relation.
        private var startsOperand: Bool {
            guard !atEnd, let t = next else { return false }
            let s: Unicode.Scalar?
            switch t {
            case .char("^"), .char("_"), .char("'"), .rowSpace: return false
            case .char(let c): s = c
            case .command(let n): s = TeXReader.commands[n]
            }
            guard let s else { return true }
            switch AutoStyle.mathClass(for: s) {
            case .ordinary, .open: return true
            default: return false
            }
        }

        /// ^ and _ (one of each): sub first, MTEF order.
        private mutating func script() -> Item {
            var sub: List?, sup: List?
            while let t = next, t == .char("^") && sup == nil || t == .char("_") && sub == nil {
                i += 1
                if t == .char("^") { sup = argument() } else { sub = argument() }
            }
            switch (sub, sup) {
            case let (b?, p?): return .template(Template(.subSuperscript, [slot(b), slot(p)]))
            case let (b?, nil): return .template(Template(.subscript, [slot(b)]))
            default: return .template(Template(.superscript, [sup.map(slot) ?? Slot()]))
            }
        }

        /// The scripts after what is in `out`. `^\circ` is a degree sign and `^\prime` a prime.
        private mutating func scripts(_ out: inout List) {
            func symbol(_ name: String, at k: Int) -> Int? {
                has([.char("^"), .command(name)], at: k) ? 2
                    : has([.char("^"), .char("{"), .command(name), .char("}")], at: k) ? 4 : nil
            }
            if let n = symbol("circ", at: i) {
                i += n
                return out.add([character("\u{00B0}")])
            }
            if let n = symbol("prime", at: i) {
                i += n
                return addPrime(&out)
            }
            if next == .char("_"), symbol("circ", at: end(ofGroupAt: i + 1)) != nil {
                i += 1
                return out.add(script: .template(Template(.subscript, [slot(argument())])))
            }
            out.add(script: script())
        }

        private mutating func prime(_ out: inout List) {
            i += 1
            addPrime(&out)
        }

        /// A prime: a mark on the character before it, if that was read alone; else the character ′.
        private func addPrime(_ out: inout List) {
            guard style != .vectorMatrix, out.single, let c = out.parts.last?.last, c.color == color else {
                return out.add([character("\u{2032}")])
            }
            var marks = c.embellishments
            Embellishment.addPrime(to: &marks)
            let k = out.parts.count - 1
            switch out.parts[k] {
            case .item(.char(var c)):
                c.embellishments = marks
                out.parts[k] = .item(.char(c))
            case .name(var n):
                n[n.count - 1].embellishments = marks
                out.parts[k] = .name(n)
            default: break
            }
        }

        // MARK: Atoms

        /// One token and its arguments.
        private mutating func atom() -> [Part] {
            guard enter() else { return [] }
            defer { depth -= 1 }
            if let s = literal() { return [character(s)] }
            guard let t = next else { return [] }
            i += 1
            switch t {
            case .char("{"): i -= 1; return group().parts
            case .char("$"): // the math of $x^2$; in \mathrm{if $x$} an error of TeX
                if style != nil { isIncomplete = true }
                return []
            case .rowSpace: return []
            case .char("\\"): // the last character, with no command after it
                isIncomplete = true
                return [character("\\")]
            // The minus sign; a function name can have a hyphen.
            case .char("-") where style != .function: return [character(AutoStyle.minus)]
            case .char(let c): return [character(c)]
            case .command(let name): return command(name)
            }
        }

        /// A character of more than one token (`\mathbb{R}`).
        private mutating func literal() -> Unicode.Scalar? {
            guard let t = next, let l = TeXReader.literals[t]?.first(where: { has($0.tokens) }) else { return nil }
            i += l.tokens.count
            return l.scalar
        }

        /// The writer puts a degree sign with a mark into a group of its own, and a color outside the marks.
        private var argumentIsInTemplate: Bool {
            has("{^") || ["", "\\mathop{", "\\mathbin{", "\\mathrel{"].contains { has("{" + $0 + "{\\color") }
        }

        /// A mark is on a character of the same color; a template can have another color than its content.
        private func canMark(_ l: List) -> Bool { l.char.map { $0.color == color } ?? false }

        private func mark(_ l: List, _ m: Embellishment) -> Part {
            guard var c = l.char else { return l.parts[0] }
            // The writer's ī (#589). In \text{} it writes the letter itself.
            if c.style != .text, c.scalar == "\u{0131}" || c.scalar == "\u{0237}", let s = TeXReader.combining[m], let whole = Self.composed(c, s) {
                return .item(.char(whole))
            }
            c.embellishments.append(m)
            return .item(.char(c))
        }

        /// `c` as one letter with the accent `s`, or nil when Unicode has none.
        private static func composed(_ c: Char, _ s: Unicode.Scalar) -> Char? {
            guard c.embellishments.isEmpty else { return nil }
            var text = String(Character(c.scalar == "\u{0131}" ? "i" : c.scalar == "\u{0237}" ? "j" : c.scalar))
            text.unicodeScalars.append(s)
            let whole = Array(text.precomposedStringWithCanonicalMapping.unicodeScalars)
            guard whole.count == 1 else { return nil }
            var c = c
            c.scalar = whole[0]
            return c
        }

        // `command` calls itself for each level of the TeX: a part with values of its own is a function of its own, or
        // deep TeX runs out of stack.

        /// `\bmod`: mod. `\pmod{n}`: a space and (mod n).
        private mutating func modulo(_ name: String) -> [Part] {
            let mod = "mod".unicodeScalars.map { character($0, .function) }
            if name == "bmod" { return mod }
            let n = argument().parts
            return [character(MathSpace.em, .text), character("(")] + mod + [character(MathSpace.thin, .text)] + n + [character(")")]
        }

        private mutating func capitals(_ name: String) -> [Part] {
            let parts = argument().parts
            let capital = name == "mathbb" ? LaTeXWriter.doubleStruck : LaTeXWriter.script
            let letters = parts.compactMap { Self.capital($0, capital) }
            return letters.count < parts.count ? unknownCommand(name) + parts : letters
        }

        private mutating func fraction(_ name: String) -> Part {
            if name == "cfrac" { _ = optional() } // [l] or [r]: the place of the numerator
            let a = argument(), b = argument()
            return template(name == "tfrac" ? .reducedFraction : .fraction, [slot(a), slot(b)])
        }

        /// `\binom`, `\dbinom` and `\tbinom`: all of one size (#622).
        private mutating func binomial() -> Part {
            let a = argument(), b = argument()
            var lines = Template(kind: .pile, slots: [slot(a), slot(b)], alignments: [.center])
            lines.color = color
            return template(.parentheses, [Slot(items: [.template(lines)])])
        }

        private mutating func root() -> Part {
            let index = optional(), radicand = argument()
            if let index { return template(.nthRoot, [slot(radicand), slot(index)]) }
            return template(.squareRoot, [slot(radicand)])
        }

        /// `\hspace{1pt}` is the 1 pt space, any other one an em space.
        private mutating func ownSpace() -> Part {
            let point = Self.string(rawGroup()) == "1pt"
            return character(point ? MathSpace.onePoint : MathSpace.em, .text)
        }

        private mutating func label() -> [Part] {
            _ = rawGroup()
            return []
        }

        /// `\end` of an environment that is not one of cells.
        private mutating func endWithoutBegin() {
            let name = Self.string(rawGroup())
            if name == openEquations.last {
                openEquations.removeLast()
            } else if unknown != "begin" { // else the end of an unknown environment
                isIncomplete = true // without \begin: dropped
            }
        }

        private mutating func command(_ name: String) -> [Part] {
            switch name {
            case "frac", "dfrac", "tfrac", "cfrac": return [fraction(name)]
            case "binom", "dbinom", "tbinom": return [binomial()]
            case "sqrt": return [root()]
            case "left": return [fence()]
            case "right", "middle":
                isIncomplete = true
                _ = delimiter() // without \left: dropped
                return []
            case "mathbf", "boldsymbol", "bm": return argument(style: .vectorMatrix).parts
            case "operatorname" where next == .char("*"): // the name takes limits: `withLimits`
                i += 1
                return argument(style: .function).parts
            case "mathrm", "operatorname": return argument(style: .function).parts
            case "mathit", "mathbin", "mathrel", "mathord", "mathopen", "mathclose", "mathpunct": return argument().parts
            case "bmod", "pmod": return modulo(name)
            case "label": return label()
            case "mathbb", "mathcal": return capitals(name)
            case "mathop": return largeOperator()
            case "overset", "underset", "stackrel": return [set(name)]
            case "color":
                setColor()
                return []
            case "hspace": return [ownSpace()]
            case "begin": return environment()
            case "end":
                endWithoutBegin()
                return []
            case _ where TeXReader.textCommands.contains(name): return text()
            default: break
            }
            if let a = TeXReader.around[name] { return [around(a, name)] }
            if let accent = TeXReader.accents[name] {
                // The palette has no such mark: only a letter that has the accent in it.
                let before = self
                if let c = argument().char, let whole = Self.composed(c, accent) { return [.item(.char(whole))] }
                self = before
            }
            if let a = TeXReader.arrows[name] {
                let lower = optional(), upper = argument()
                guard let lower else { return [template(.labeledArrow(a, .upper), [slot(upper)])] }
                if upper.parts.isEmpty { return [template(.labeledArrow(a, .lower), [slot(lower)])] }
                return [template(.labeledArrow(a, .both), [slot(upper), slot(lower)])]
            }
            if TeXReader.isFunction(name) {
                return [.name(name.unicodeScalars.map { Char($0, color: color) })]
            }
            if let op = TeXReader.bigOperators[name] {
                // A bold ∑, or one with a prime: the character, if the writer has a command for it.
                let isCharacter = (style != nil || next == .char("'")) && LaTeXWriter.symbols[op.scalar] != nil
                return [isCharacter ? character(op.scalar) : bigOperator(op)]
            }
            if let s = TeXReader.spaces[name] { return s.map { character($0, $0 == " " ? nil : .text) } }
            if TeXReader.ignored.contains(name) { return [] }
            if name == "limits" || name == "nolimits" { // not after an operator: an error of TeX
                if unknown == nil { isIncomplete = true }
                return []
            }
            if let s = TeXReader.textSymbols[name] {
                if has("{}") { i += 2 }
                return [character(s)]
            }
            if let s = TeXReader.commands[name] {
                let greek = (0x370...0x3FF).contains(s.value)
                return [character(s, greek ? GreekLetters.style(for: s) : nil)]
            }
            return unknownCommand(name)
        }

        /// Its text, in the Text style.
        private mutating func unknownCommand(_ name: String) -> [Part] {
            if unknown == nil { unknown = name }
            return ("\\" + name).unicodeScalars.map { .item(.char(Char($0, style: .text, color: color))) }
        }

        /// `\text{...}`: its characters, spaces too, and the math in it.
        private mutating func text() -> [Part] {
            let old = style
            func math(_ p: inout Parser, to end: Token) -> [Part] {
                p.style = nil
                let l = p.list(until: [end, .char("}")])
                p.close(end)
                p.style = .text
                return l.parts
            }
            style = .text
            defer { style = old }
            guard next == .char("{") else { return argument().parts }
            let after = end(ofGroupAt: i)
            if !isGroup { isIncomplete = true }
            i += 1
            var out: [Part] = []
            while i < after {
                let t = tokens[i]
                i += 1
                switch t {
                case .char("{"), .char("}"), .rowSpace: break
                case .char("$"): out += math(&self, to: .char("$"))
                case .command("("): out += math(&self, to: .command(")"))
                case .char(let c): out.append(character(c))
                case .command(let n):
                    if let s = TeXReader.textSymbols[n] {
                        if has("{}") { i += 2 }
                        out.append(character(s))
                    } else if n.count == 1, let s = n.unicodeScalars.first {
                        out.append(character(s))
                    } else {
                        if unknown == nil { unknown = n }
                        out += ("\\" + n).unicodeScalars.map { character($0) }
                    }
                }
            }
            return out
        }

        /// 𝔸 for A, and a space or a template as it is. Nil: amssymb has no such letter.
        private static func capital(_ p: Part, _ letter: (Unicode.Scalar) -> Unicode.Scalar?) -> Part? {
            guard case .item(let item) = p else { return nil }
            guard case .char(var c) = item, !MathSpace.isSpace(c.scalar), c.scalar != " " else { return p }
            guard let s = letter(c.scalar) else { return nil }
            c.scalar = s
            return .item(.char(c))
        }

        /// `\color[RGB]{r,g,b}` or `\color{red}`: the color up to the end of the group.
        private mutating func setColor() {
            var model = ""
            if next == .char("["), let close = tokens[i...].firstIndex(of: .char("]")) {
                model = Self.string(tokens[(i + 1)..<close])
                i = close + 1
            }
            let name = Self.string(rawGroup())
            let parts = name.split(separator: ",").compactMap { UInt8($0) }
            colorEnd = i
            let rgb = model == "RGB" && parts.count == 3 ? EquationColor(red: parts[0], green: parts[1], blue: parts[2]) : nil
            guard let new = rgb ?? (model.isEmpty ? TeXReader.colors[name] : nil) else {
                if name.isEmpty { isIncomplete = true } else if unknownColor == nil { unknownColor = name }
                return
            }
            // Black inside a color is how the writer says "no color".
            color = new == .black && color != nil ? nil : new
        }

        private static func string(_ t: ArraySlice<Token>) -> String {
            var s = ""
            for case .char(let c) in t { s.unicodeScalars.append(c) }
            return s
        }

        private mutating func around(_ a: (mark: Embellishment?, template: TemplateKind?), _ name: String) -> Part {
            // \overline{\overline{x}} is one template.
            let double = has("{\\\(name)"), isTemplate = argumentIsInTemplate
            let l = argument()
            if double, let t = l.template {
                switch (name, t.kind) {
                case ("overline", .bar(.over)): return template(.bar(.overDouble), t.slots)
                case ("underline", .bar(.under)): return template(.bar(.underDouble), t.slots)
                default: break
                }
            }
            if let m = a.mark, canMark(l) && !isTemplate || l.char != nil && a.template == nil { return mark(l, m) }
            if name == "hat", l.parts.isEmpty { return character("^") } // the writer's ^
            if let k = a.template { return template(k, [slot(l)]) }
            return marked(l, a.mark!)
        }

        /// A mark that has no template, on nothing or on more than one character: a zero space with the mark, or
        /// the mark over the middle.
        private func marked(_ l: List, _ m: Embellishment) -> Part {
            if l.parts.isEmpty { return .item(.char(Char(MathSpace.zero, style: .text, embellishments: [m], color: color))) }
            let sign = Slot(items: (m.scalar.map { [$0] } ?? []).map { .char(Char(MathMLWriter.spacingMarks[$0]?.unicodeScalars.first ?? $0)) })
            return template(.limit(m.placement == .under ? .under : .over), [slot(l), sign])
        }

        /// `\overset{over}{base}`, `\underset{under}{base}`.
        private mutating func set(_ name: String) -> Part {
            let under = name == "underset"
            let labelEnd = end(ofGroupAt: i)
            let sign = next == .char("{") ? TeXReader.set[name]?[Array(tokens[(i + 1)..<max(i + 1, labelEnd - 1)])] : nil
            let label = slot(argument())
            let baseEnd = end(ofGroupAt: i)
            if next == .char("{"), let a = TeXReader.arrowBases[Array(tokens[(i + 1)..<max(i + 1, baseEnd - 1)])] {
                i = baseEnd
                return template(.labeledArrow(a, under ? .lower : .upper), [label])
            }
            let isTemplate = argumentIsInTemplate
            let quotient = has("{\\left)\\overline{"), nested = has("{\\underset")
            let base = argument()
            if let sign {
                if canMark(base), !isTemplate { return mark(base, sign.mark) }
                if let k = sign.template { return template(k, [slot(base)]) }
                if base.parts.isEmpty { return marked(base, sign.mark) }
            }
            if !under, let t = base.template {
                switch t.kind {
                case .longDivision where quotient: return template(.longDivisionWithQuotient, [t.slots[0], label])
                case .limit(.under) where nested: return template(.limit(.overUnder), t.slots + [label])
                case .labeledArrow(let a, .lower) where nested && TeXReader.arrowBases.values.contains(a):
                    return template(.labeledArrow(a, .both), [label, t.slots[0]])
                default: break
                }
            }
            return template(.limit(under ? .under : .over), [slot(base), label])
        }

        /// `\mathop{X}` with `\limits` or `\nolimits` and limits; without them, X.
        private mutating func largeOperator() -> [Part] {
            let op = argument()
            guard next == .command("limits") || next == .command("nolimits") else { return op.parts }
            let over = next == .command("limits")
            i += 1
            guard case .template(let t) = next == .char("^") || next == .char("_") ? script() : nil else { return op.parts }
            let kind: OperatorLimits = switch t.kind {
            case .superscript: over ? .over : .sup
            case .subscript: over ? .under : .sub
            default: over ? .overUnder : .subSup
            }
            return [template(.largeOperator(kind), [slot(op)] + t.slots)]
        }

        /// A big operator with the limits that follow it, and the next atom with its scripts as
        /// its operand (best guess: TeX has no operand; the operator takes one atom). \sum and \prod put
        /// limits over and under, integrals at the script places, as TeX does in display style, or as
        /// \limits and \nolimits say.
        private mutating func bigOperator(_ op: BigOperator) -> Part {
            let whole = i - 1 == colorEnd // {\color[RGB]{...}\sum ...}: all of the group is the operand
            var over = !op.isIntegral
            while next == .command("limits") || next == .command("nolimits") {
                over = next == .command("limits")
                i += 1
            }
            var limits: [Slot] = []
            if next == .char("^") || next == .char("_"), case .template(let t) = script() {
                limits = t.kind == .superscript ? [Slot()] + t.slots : t.slots
            }
            if !limits.isEmpty, next == .char("^") || next == .char("_") { isIncomplete = true }
            // The operand's own scripts and primes belong to it: \sum x^2 is ∑ over x², not (∑x)² (#305).
            func isScript(_ t: Token?) -> Bool { t == .char("^") || t == .char("_") || t == .char("'") }
            var operand = List()
            if !isScript(next) {
                while operand.parts.isEmpty, !atEnd, next != .char("}") { unit(&operand) }
                if case .item(.template(let t))? = operand.parts.last, t.kind.isLeftScript, !atEnd { unit(&operand) }
                while !operand.parts.isEmpty, !atEnd, whole || isScript(next) { unit(&operand) }
            }
            let kind: Limits = switch limits.count {
            case 0: .none
            case 1: over ? .under : .sub
            default: over ? .underOver : .subSup
            }
            return template(.bigOperator(op, kind), [slot(operand)] + limits)
        }

        // MARK: Fences

        private mutating func fence() -> Part {
            let open = delimiter()
            let divides = has("\\overline{")
            let ends: Set<Token> = [.command("right"), .command("middle"), .char("}")]
            var content = list(until: stops.union(ends))
            var middle: [(Unicode.Scalar?, List)] = []
            while next == .command("middle") {
                i += 1
                middle.append((delimiter(), list(until: stops.union(ends))))
            }
            var close: Unicode.Scalar?
            if next == .command("right") {
                i += 1
                close = delimiter()
            } else {
                isIncomplete = true
            }
            if open == "\u{27E8}", close == "\u{27E9}", middle.count == 1, middle[0].0 == "|" {
                return template(.braKet, [slot(content), slot(middle[0].1)])
            }
            for (d, l) in middle { content.add((d.map { [character($0)] } ?? []) + l.parts) }
            if divides, open == ")", close == nil, let t = content.template, t.kind == .bar(.over) {
                return template(.longDivision, t.slots)
            }
            return template(fenceKind(open, close), [slot(content)])
        }

        /// A \left / \right delimiter: nil for ".".
        private mutating func delimiter() -> Unicode.Scalar? {
            guard let t = next else { isIncomplete = true; return nil }
            i += 1
            switch t {
            case .char("."), .rowSpace: return nil
            case .char(let c): return c
            case .command(let n):
                if TeXReader.commands[n] == nil, unknown == nil { unknown = n }
                return TeXReader.commands[n]
            }
        }

        private func fenceKind(_ open: Unicode.Scalar?, _ close: Unicode.Scalar?) -> TemplateKind {
            switch (open, close) {
            case ("(", ")"): .parentheses
            case ("[", "]"): .brackets
            case ("{", "}"): .braces
            case ("|", "|"): .absoluteValue
            default: .fence(open: open, close: close)
            }
        }

        // MARK: Environments

        /// `\begin{name}...\end{name}`: a pile, a matrix, or a box with some of its sides.
        private mutating func environment() -> [Part] {
            let start = i
            let name = Self.string(rawGroup())
            if TeXReader.wholeEquations.contains(name) {
                openEquations.append(name)
                return []
            }
            guard let around = TeXReader.environments[name] else {
                i = start
                if unknown == nil { unknown = "begin" }
                return "\\begin".unicodeScalars.map { .item(.char(Char($0, style: .text, color: color))) } // unknown: its text
            }
            var vertical = VAlignment.center
            if ["array", "aligned"].contains(name), has("[t]") || has("[b]") {
                vertical = has("[t]") ? .top : .bottom
                i += 3
            }
            var columns: [HAlignment] = [], bars: Set<Int> = [] // a bar before column n
            if name == "array" {
                (columns, bars) = Self.columns(Array(rawGroup()))
            }
            var (rows, rules) = cells(of: name)
            let bottom = rows.count > 1 && rows.last!.count == 1 && rows.last![0].list.parts.isEmpty && !rows.last![0].braced
            if bottom { rows.removeLast() } // \\ at the end, or \\ \hline
            let isAlign = name.hasPrefix("align") || name == "split" // amsmath: pairs of a right and a left column
            if isAlign { columns = Array(repeating: .equals, count: max(1, (rows.map(\.count).max() ?? 1) + 1) / 2) }
            let widest = rows.map(\.count).max() ?? 1
            if name == "cases" { columns = Array(repeating: .left, count: widest > 1 ? 2 : 1) } // one column: lines (#595)

            // One l, c or r per column of the equation: r@{}l is one column that is split.
            func width(_ c: Int) -> Int { c < columns.count && columns[c].splits ? 2 : 1 }
            var logical = max(columns.count, 1)
            while (0..<logical).reduce(0, { $0 + width($1) }) < widest { logical += 1 }
            // A larger matrix is refused at the insert.
            logical = min(logical, EquationCodec.Limits.maxMatrixSide + 1)
            var slots: [Slot] = []
            var lines: [(list: List, second: Int)] = [] // for each slot: its parts, and where those of the second cell start
            var splits: [[Int]] = Array(repeating: [], count: logical) // where the second part starts
            var braced: Set<Int> = [] // the columns with {} before a second part: the writer's Align At =, not At .
            for row in rows.prefix(EquationCodec.Limits.maxMatrixSide + 1) {
                var k = 0
                for c in 0..<logical {
                    var l = k < row.count ? row[k].list : List()
                    splits[c].append(items(l).count)
                    let second = l.parts.count
                    if width(c) == 2, k + 1 < row.count {
                        l.parts += row[k + 1].list.parts
                        if row[k + 1].braced { braced.insert(c) }
                    }
                    k += width(c)
                    slots.append(slot(l))
                    lines.append((l, second))
                }
            }
            let count = slots.count / logical
            for c in columns.indices where columns[c].splits && c < logical {
                // Align At = or Align At .: the one that splits each line at this place.
                func fits(_ a: HAlignment) -> Bool {
                    (0..<count).allSatisfy { slots[$0 * logical + c].alignmentSplit(for: a) == splits[c][$0] }
                }
                if fits(.equals) || isAlign && count == 1 { continue }
                if isAlign, splits[c].allSatisfy({ $0 == 0 }) { columns[c] = .left; continue }
                if isAlign, (0..<count).allSatisfy({ splits[c][$0] == slots[$0 * logical + c].items.count }) { columns[c] = .right; continue }
                if !braced.contains(c), fits(.decimal) { columns[c] = .decimal; continue }
                // The & at another place than the first relation: a mark there (#542).
                for r in 0..<count where slots[r * logical + c].alignmentSplit(for: .equals) != splits[c][r] {
                    var (list, second) = lines[r * logical + c]
                    list.parts.insert(character(Slot.alignmentMark), at: second)
                    slots[r * logical + c] = slot(list)
                }
            }

            var t: Template
            var sides: BoxSides = []
            if rules.contains(0) { sides.insert(.top) }
            if rules.contains(1), bottom { sides.insert(.bottom) }
            if bars.contains(0) { sides.insert(.left) }
            if bars.contains(columns.count) { sides.insert(.right) }
            let inner = rules.filter { $0 > 0 && $0 < count }
            if name == "array", count == 1, columns == [.center], !sides.isEmpty {
                t = Template(.box(sides), slots)
            } else if logical == 1, inner.isEmpty, !name.hasSuffix("matrix") {
                t = Template(kind: .pile, slots: slots, alignments: [name.hasPrefix("gather") ? .center : columns.first ?? .center])
            } else {
                t = Template(kind: .matrix(rows: count, columns: logical), slots: slots)
                if columns.contains(where: { $0 != .center }) {
                    t.alignments = columns + Array(repeating: .center, count: max(0, logical - columns.count))
                }
                t.columnLines = Template.normalized((1..<max(logical, 1)).map { bars.contains($0) ? .solid : .none }, count: logical - 1)
                t.rowLines = Template.normalized((1..<max(count, 1)).map { inner.contains($0) ? .solid : .none }, count: count - 1)
            }
            t.verticalAlignment = vertical
            t.color = color
            guard let around else { return [.item(.template(t))] }
            return [template(around, [Slot(items: [.template(t)])])]
        }

        /// A cell. `braced`: it starts with `{}`.
        private struct Cell {
            var list: List
            var braced: Bool
        }

        /// The `*` and the space `[2pt]` after `\\`. LaTeX finds them after a space or a new line too, but amsmath looks
        /// for the `[` directly after `\\` or `\\*` (\math@cr@), and in cases and the matrices for the `*` too
        /// (\new@ifnextchar): there `\\ [0,1]` is a row that starts with a bracket (#541). A bracket with no length in
        /// it would be an error of TeX: it is content.
        private mutating func rowEnd(in name: String) {
            let hasAmsStar = name == "cases" || name.hasSuffix("matrix") && name != "smallmatrix"
            i += 1
            var spaced = false
            func skipSpace(_ p: inout Parser) {
                spaced = p.next == .rowSpace
                if spaced { p.i += 1 }
            }
            skipSpace(&self)
            if next == .char("*"), !spaced || !hasAmsStar {
                i += 1
                skipSpace(&self)
            }
            if next == .char("["), !spaced || name == "array", let close = tokens[i...].firstIndex(of: .char("]")),
               Self.isLength(tokens[(i + 1)..<close]) { i = close + 1 }
        }

        /// `2pt`, `-.5\baselineskip`, `1ex plus 1fil`.
        private static func isLength(_ t: ArraySlice<Token>) -> Bool {
            var rest = t.drop { $0 == .char("+") || $0 == .char("-") }
            let number = rest.prefix { if case .char(let c) = $0 { c == "." || c == "," || ("0"..."9").contains(c) } else { false } }
            rest = rest.dropFirst(number.count)
            if case .command(let n)? = rest.first { return lengths.contains(n) }
            var unit = string(rest).lowercased()
            if unit.hasPrefix("true") { unit.removeFirst(4) }
            let after = unit.dropFirst(2)
            return number.contains { $0 != .char(".") && $0 != .char(",") } && units.contains(String(unit.prefix(2)))
                && (after.isEmpty || after.hasPrefix("plus") || after.hasPrefix("minus"))
        }

        private static let units: Set<String> = ["pt", "pc", "in", "bp", "cm", "mm", "dd", "cc", "sp", "ex", "em"]
        private static let lengths: Set<String> = ["baselineskip", "normalbaselineskip", "lineskip", "jot", "parskip", "smallskipamount",
                                                   "medskipamount", "bigskipamount", "abovedisplayskip", "belowdisplayskip",
                                                   "arraycolsep", "tabcolsep"]

        /// The rows up to `\end{name}`, and the rows that have an `\hline` before them.
        private mutating func cells(of name: String) -> (rows: [[Cell]], rules: Set<Int>) {
            let ends: Set<Token> = [.char("&"), .command("\\"), .command("end"), .char("}")]
            var rows: [[Cell]] = [[]], rules: Set<Int> = []
            while true {
                if rows[rows.count - 1].isEmpty {
                    while next == .command("hline") { rules.insert(rows.count - 1); i += 1 }
                }
                let braced = has("{}")
                rows[rows.count - 1].append(Cell(list: list(until: ends), braced: braced))
                switch next {
                case .char("&"): i += 1
                case .command("\\"):
                    rowEnd(in: name)
                    rows.append([])
                case .command("end"):
                    i += 1
                    _ = rawGroup()
                    return (rows, rules)
                default:
                    isIncomplete = true
                    return (rows, rules)
                }
            }
        }

        /// The columns of an array: `{l|c|r@{}l}`.
        private static func columns(_ spec: [Token]) -> ([HAlignment], bars: Set<Int>) {
            var columns: [HAlignment] = [], bars: Set<Int> = []
            var joined = false
            var k = 0
            while k < spec.count {
                switch spec[k] {
                case .char("l"):
                    if joined, columns.last == .right { columns[columns.count - 1] = .equals } else { columns.append(.left) }
                case .char("c"): columns.append(.center)
                case .char("r"): columns.append(.right)
                case .char("|"): bars.insert(columns.count)
                default: break
                }
                joined = spec[k] == .char("@")
                if joined, k + 2 < spec.count, spec[k + 1] == .char("{"), spec[k + 2] == .char("}") { k += 2 }
                k += 1
            }
            return (columns, bars)
        }
    }
}
