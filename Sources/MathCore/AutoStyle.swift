// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// Spacing class of a character (like TeX atom classes).
public enum MathClass: Equatable, Sendable {
    case ordinary, binary, relation, open, close, punctuation
}

/// The Math style: picks the style of characters typed without an explicit style.
public enum AutoStyle {
    /// Names that become Function style when typed as consecutive Math-style letters.
    /// Longest names first, so "sinh" wins over "sin".
    public static let functionNames: [String] = [
        "arcsin", "arccos", "arctan",
        "sinh", "cosh", "tanh", "coth",
        "sin", "cos", "tan", "cot", "sec", "csc",
        "log", "exp", "lim", "max", "min", "sup", "inf", "det", "gcd", "deg", "dim", "ker", "arg",
        "lg", "ln",
    ].sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }

    /// The names the Math style recognizes now: Preferences > Functions Recognized (#222), longest
    /// first. The layout and the writers bind it from their `functionNames` for one call.
    @TaskLocal public static var recognized: [String] = functionNames

    /// `names` longest first (so "sinh" wins over "sin"), without repeats.
    public static func sortedFunctions(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    /// A name the Functions Recognized dialog takes: 1 to 15 letters, accented or not, no
    /// punctuation, digits or operators (MathType 7 docs, DL7). Latin letters: the Math style reads no
    /// others as a name (`resolved()`), so γδ was in the list and did nothing (#505).
    public static func isValidFunctionName(_ s: String) -> Bool {
        (1...15).contains(s.count) && s.unicodeScalars.count == s.count && s.unicodeScalars.allSatisfy(isFunctionLetter)
    }

    /// The names in a run of Math-style letters, from the left; at each place the first of `names` that fits.
    static func functions(in run: [Character], names: [String]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var k = 0
        while k < run.count {
            if let name = names.first(where: { run[k...].starts(with: $0) }), !name.isEmpty {
                out.append(k..<(k + name.count))
                k += name.count
            } else {
                k += 1
            }
        }
        return out
    }

    /// The minus sign. Typed "-" in the Math style becomes this (#82): in the Math style MathType
    /// turns a typed hyphen into a minus sign, because math rarely needs a hyphen (MathType 5
    /// Mac manual, Tutorial 1, p.24).
    public static let minus: Unicode.Scalar = "\u{2212}"

    /// The character to draw for `c`: a Math-style hyphen (from equations saved before #82)
    /// is drawn as a minus, and a ' (from before #602) as a prime; every other character as itself. The stored
    /// character is kept.
    public static func displayScalar(_ c: Char) -> Unicode.Scalar {
        c.style == nil && c.scalar == "-" ? minus : c.scalar == "'" && c.primeCount > 0 ? Char.primes[0] : c.scalar
    }

    static let binaryOperators: Set<Unicode.Scalar> = [
        "+", "-", "\u{2212}", "\u{00B1}", "\u{2213}", "\u{00D7}", "\u{00F7}", "\u{22C5}", "\u{2022}",
        "\u{2217}", "\u{2295}", "\u{2297}", "*",
        // ∪ ∩ (#153): binary like TeX \cup \cap, and Symbol style: Times has no ∪ (a small fallback glyph).
        "\u{222A}", "\u{2229}",
        // The rest of the Operator and Logical palettes, binary in TeX too (#166): ∓ ⊙ ∙ ∘ ∧ ∨.
        "\u{2299}", "\u{2219}", "\u{2218}", "\u{2227}", "\u{2228}",
    ]
    static let relations: Set<Unicode.Scalar> = [
        "=", "<", ">", "\u{2264}", "\u{2265}", "\u{2260}", "\u{2248}", "\u{2261}", "\u{223C}",
        "\u{221D}", "\u{2192}", "\u{21D2}", "\u{21D4}", "\u{2208}", "\u{2209}", "\u{2282}", "\u{2283}",
        // The rest of the Relational, Set theory and Logical palettes, relations in TeX too (#166):
        // ≪ ≫ ≺ ≻ ⊲ ⊳ ≃ ≅ ≜ ≙ ≐, ⊆ ⊇ ⊄ ∋ ∍, ∴ ∵, ⊥ ∥.
        "\u{226A}", "\u{226B}", "\u{227A}", "\u{227B}", "\u{22B2}", "\u{22B3}", "\u{2243}", "\u{2245}",
        "\u{225C}", "\u{2259}", "\u{2250}", "\u{2286}", "\u{2287}", "\u{2284}", "\u{220B}", "\u{220D}",
        "\u{2234}", "\u{2235}", "\u{22A5}", "\u{2225}",
    ]

    /// Arrows (U+2190-U+21FF, U+2900-U+297F) are relations, as in TeX (#166).
    static func isArrow(_ s: Unicode.Scalar) -> Bool {
        (0x2190...0x21FF).contains(s.value) || (0x2900...0x297F).contains(s.value)
    }

    /// Style for one character in the Math style (without the function-name rule).
    public static func style(for s: Unicode.Scalar) -> Style {
        switch s.value {
        case 0x30...0x39: return .number
        case 0x3B1...0x3C9, 0x3D1, 0x3D5, 0x3D6: return .lcGreek
        case 0x391...0x3A9: return .ucGreek
        default: break
        }
        if binaryOperators.contains(s) || relations.contains(s) || isMathSymbol(s) { return .symbol }
        if s.properties.isAlphabetic { return .variable }
        return .text
    }

    /// Arrows, mathematical operators, technical and geometric symbols, math brackets and
    /// supplemental operators (U+2190-U+2BFF): Symbol style in the Math style, like MathType,
    /// not Text, whose Times has none of most of them (#162).
    static func isMathSymbol(_ s: Unicode.Scalar) -> Bool { (0x2190...0x2BFF).contains(s.value) }

    public static func mathClass(for s: Unicode.Scalar) -> MathClass {
        if binaryOperators.contains(s) { return .binary }
        if relations.contains(s) || isArrow(s) { return .relation }
        switch s {
        case "(", "[", "{", "\u{27E8}", "\u{27E6}": return .open
        case ")", "]", "}", "!", "\u{27E9}", "\u{27E7}": return .close
        case ",", ";": return .punctuation
        default: return .ordinary
        }
    }

    /// Latin letters, accented ones too: a recognized name may have them (#222).
    static func isFunctionLetter(_ s: Unicode.Scalar) -> Bool {
        (0x41...0x5A).contains(s.value) || (0x61...0x7A).contains(s.value)
            || ((0xC0...0x24F).contains(s.value) && s.properties.isAlphabetic)
    }
}

/// A character with its style and spacing class worked out.
public struct ResolvedChar: Equatable, Sendable {
    public var style: Style
    public var mathClass: MathClass
    /// True for the last letter of a function name (e.g. the "n" of "sin").
    public var endsFunction: Bool

    public init(style: Style, mathClass: MathClass, endsFunction: Bool = false) {
        self.style = style
        self.mathClass = mathClass
        self.endsFunction = endsFunction
    }
}

extension Slot {
    /// Style and class for each item, in order. Math-style letters that spell a
    /// known function name become Function. A binary operator with no left
    /// operand (e.g. a leading minus) is ordinary.
    public func resolved() -> [ResolvedChar] {
        var out: [ResolvedChar] = items.map { item in
            // A template is an ordinary operand; its style is not used.
            guard let c = item.char else { return ResolvedChar(style: .text, mathClass: .ordinary) }
            return ResolvedChar(style: c.style ?? AutoStyle.style(for: c.scalar),
                                mathClass: AutoStyle.mathClass(for: c.scalar))
        }

        // Function names inside runs of Math-style ASCII letters, greedy from the left.
        var i = 0
        while i < items.count {
            guard let c = items[i].char, c.style == nil, AutoStyle.isFunctionLetter(c.scalar) else {
                i += 1
                continue
            }
            var end = i
            while end < items.count, let d = items[end].char, d.style == nil,
                  AutoStyle.isFunctionLetter(d.scalar) { end += 1 }
            let run = items[i..<end].map { Character($0.char!.scalar) }
            for name in AutoStyle.functions(in: run, names: AutoStyle.recognized) {
                for j in name { out[i + j].style = .function }
                out[i + name.upperBound - 1].endsFunction = true
            }
            i = end
        }

        // Binary operators without a left operand are unary.
        for j in out.indices where out[j].mathClass == .binary {
            let prev = j == 0 ? nil : out[j - 1].mathClass
            switch prev {
            case nil, .binary?, .relation?, .open?, .punctuation?: out[j].mathClass = .ordinary
            default: break
            }
        }
        return out
    }
}

// What the Math style recognized in an equation goes with it (#526): a change of the list in Functions Recognized does not
// change an equation that was made before.
extension Equation {
    /// The runs of Math-style letters in all slots, as `Slot.resolved` finds them, each one once.
    private var letterRuns: Set<[Character]> {
        var out = Set<[Character]>()
        for path in slotPaths {
            var run: [Character] = []
            for item in slot(at: path)?.items ?? [] {
                if let c = item.char, c.style == nil, AutoStyle.isFunctionLetter(c.scalar) {
                    run.append(Character(c.scalar))
                } else if !run.isEmpty {
                    out.insert(run)
                    run = []
                }
            }
            if !run.isEmpty { out.insert(run) }
        }
        return out
    }

    /// The names of `names` that this equation uses, for its payload (`functions`).
    public func recognizedNames(from names: [String]) -> [String] {
        let used = letterRuns.reduce(into: Set<String>()) { out, run in
            for name in AutoStyle.functions(in: run, names: names) { out.insert(String(run[name])) }
        }
        return AutoStyle.sortedFunctions(Array(used))
    }

    /// The names to recognize while this equation is edited: those it was made with (`used`), and of `names` all that
    /// change nothing in it. So a name that is new in the list stays italic where the equation has it.
    public func namesToRecognize(used: [String], from names: [String]) -> [String] {
        let runs = Array(letterRuns)
        var out = AutoStyle.sortedFunctions(used)
        let before = runs.map { AutoStyle.functions(in: $0, names: out) }
        for name in names where !out.contains(name) {
            let more = AutoStyle.sortedFunctions(out + [name])
            let changes = zip(runs, before).contains { run, old in
                run.count >= name.count && AutoStyle.functions(in: run, names: more) != old
            }
            if !changes { out = more }
        }
        return out
    }
}
