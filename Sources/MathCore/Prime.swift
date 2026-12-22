// SPDX-License-Identifier: LicenseRef-MITNC-1.0

// A prime is a mark on a letter, or a character of its own: after a template, and in equations from before #602, where
// the ' key gave a '. Both look the same (#602). A curly ’ after a letter is one too (#604).

extension Embellishment {
    /// Adds one prime to `marks`: ′ becomes ″, and ″ becomes ‴.
    public static func addPrime(to marks: inout [Embellishment]) {
        switch marks.last {
        case .prime: marks[marks.count - 1] = .doublePrime
        case .doublePrime: marks[marks.count - 1] = .triplePrime
        default: marks.append(.prime)
        }
    }

    /// Takes one prime away. False: the last mark is not one.
    static func removePrime(from marks: inout [Embellishment]) -> Bool {
        switch marks.last {
        case .prime: marks.removeLast()
        case .doublePrime: marks[marks.count - 1] = .prime
        case .triplePrime: marks[marks.count - 1] = .doublePrime
        default: return false
        }
        return true
    }
}

extension Char {
    static let primes: [Unicode.Scalar] = ["\u{2032}", "\u{2033}", "\u{2034}"]

    /// The signs that text has in place of a prime, and how many: ’ and ” (Pages types them for ' and "), ʹ and ʼ.
    static let curlyPrimes: [Unicode.Scalar: Int] = ["\u{2019}": 1, "\u{201D}": 2, "\u{2B9}": 1, "\u{2BC}": 1]

    /// How many primes this character is: 1 for ′ and ', 2 for ″, 3 for ‴. 0: it is not a prime.
    public var primeCount: Int {
        guard canBePrime else { return 0 }
        return scalar == "'" ? 1 : (Self.primes.firstIndex(of: scalar) ?? -1) + 1
    }

    /// In the Text and User styles, a sign is what the font has. (A font from Style > Other… is Text style.)
    fileprivate var canBePrime: Bool { style != .text && style != .user1 && style != .user2 }

    /// The primes of this character together: itself, when it is one, and its marks.
    public var allPrimes: Int {
        embellishments.reduce(primeCount) { $0 + ($1 == .prime ? 1 : $1 == .doublePrime ? 2 : $1 == .triplePrime ? 3 : 0) }
    }

    /// The prime `p` after this character is a mark on it, as in TeX: not after a space, a degree sign (a superscript
    /// already) or text, and not in another color or size.
    func takes(prime p: Char) -> Bool {
        style != .text && scalar != "\u{B0}" && !MathSpace.isSpace(scalar) && scalar != Slot.alignmentMark
            && !scalar.properties.isWhitespace && nudge == nil && p.nudge == nil && p.embellishments.allSatisfy { $0.placement == .after }
            && color == p.color && size == p.size && pointSize == p.pointSize && sizeSteps == p.sizeSteps
    }

    /// The prime `p` as marks on this character.
    mutating func add(prime p: Char) {
        for _ in 0..<p.allPrimes { Embellishment.addPrime(to: &embellishments) }
    }

    /// A prime with primes as marks, as one character: ′ with a ′ on it is ″.
    fileprivate var asOnePrime: Char {
        guard primeCount > 0, embellishments.allSatisfy({ $0.placement == .after }) else { return self }
        var c = self
        c.scalar = Self.primes[min(allPrimes, Self.primes.count) - 1]
        c.style = nil // it looks the same in each style
        c.embellishments = []
        for _ in 0..<max(allPrimes - Self.primes.count, 0) { Embellishment.addPrime(to: &c.embellishments) }
        return c
    }
}

extension StyleChoice {
    /// The ' key types a prime. In the Text and User styles and in a font of its own it types an apostrophe.
    var typesPrimes: Bool {
        switch self {
        case .math, .greek: true
        case .style(let s): ![.text, .user1, .user2].contains(s)
        case .other: false
        }
    }
}

extension Slot {
    /// The slot with each curly sign after a letter as a prime character (#604). The items keep their places. It stays
    /// after a space, an operator and a letter in Text style, and when it ends a quotation: “ab”.
    public func withCurlyPrimes() -> Slot {
        guard items.contains(where: { $0.char.map { Char.curlyPrimes[$0.scalar] != nil } == true }) else { return self }
        var out = self
        var open: [Unicode.Scalar: Int] = [:] // by the sign that ends it
        for i in items.indices {
            guard case .char(var c) = items[i] else { continue }
            if c.scalar == "\u{201C}" { open["\u{201D}", default: 0] += 1 }
            if c.scalar == "\u{2018}" { open["\u{2019}", default: 0] += 1 }
            guard let n = Char.curlyPrimes[c.scalar] else { continue }
            if let quotations = open[c.scalar], quotations > 0 { open[c.scalar] = quotations - 1; continue }
            guard c.canBePrime, i > 0, Self.canHavePrime(out.items[i - 1]) else { continue }
            c.scalar = Char.primes[n - 1]
            out.items[i] = .char(c)
        }
        return out
    }

    private static func canHavePrime(_ item: Item) -> Bool {
        guard let c = item.char else { return true }
        let mathClass = AutoStyle.mathClass(for: c.scalar)
        return c.style != .text && (mathClass == .ordinary || mathClass == .close) && !["\u{201C}", "\u{2018}"].contains(c.scalar)
            && !MathSpace.isSpace(c.scalar) && !c.scalar.properties.isWhitespace && c.scalar != Slot.alignmentMark
    }

    /// The slot with each prime that is a character of its own as a mark on the letter before it. The others are
    /// ′, ″ or ‴ as one character.
    /// `first`: which item of this slot each item comes from, and the number of items at the end. Nil: it has no such prime.
    public func withPrimesOnLetters() -> (slot: Slot, first: [Int])? {
        guard var out = withPrimesAsMarks() else { return nil }
        out.slot.items = out.slot.items.map { if case .char(let c) = $0 { .char(c.asOnePrime) } else { $0 } }
        return out
    }

    /// The same as a person types it: ″ after a template is a ′ with one more as its mark, so Backspace takes one.
    func withPrimesAsMarks() -> (slot: Slot, first: [Int])? {
        let slot = withCurlyPrimes()
        guard slot.items.contains(where: { ($0.char?.primeCount ?? 0) > 0 }) else { return nil }
        var out = self, first: [Int] = []
        out.items = []
        for (i, item) in slot.items.enumerated() {
            if let p = item.char, p.primeCount > 0, case .char(var c)? = out.items.last, c.takes(prime: p) {
                c.add(prime: p)
                out.items[out.items.count - 1] = .char(c)
            } else {
                out.items.append(item)
                first.append(i)
            }
        }
        return (out, first + [items.count])
    }
}
