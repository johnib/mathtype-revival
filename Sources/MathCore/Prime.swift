// SPDX-License-Identifier: LicenseRef-MITNC-1.0

// A prime is a mark on a letter, or a character of its own: after a template, and in equations from before #602, where
// the ' key gave a '. Both look the same (#602).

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

    /// How many primes this character is: 1 for ′ and for a ' in the Math style, 2 for ″, 3 for ‴. 0: it is not a prime.
    /// In the Text and User styles and in a font of its own, it is what the font has.
    public var primeCount: Int {
        guard font == nil, style != .text, style != .user1, style != .user2 else { return 0 }
        return scalar == "'" ? (style == nil ? 1 : 0) : (Self.primes.firstIndex(of: scalar) ?? -1) + 1
    }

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
    /// The slot with each prime that is a character of its own as a mark on the letter before it. The others are
    /// ′, ″ or ‴ as one character.
    /// `first`: which item of this slot each item comes from, and the number of items at the end. Nil: it has no such prime.
    public func withPrimesOnLetters() -> (slot: Slot, first: [Int])? {
        guard items.contains(where: { ($0.char?.primeCount ?? 0) > 0 }) else { return nil }
        var out = self, first: [Int] = []
        out.items = []
        for (i, item) in items.enumerated() {
            if let p = item.char, p.primeCount > 0, case .char(var c)? = out.items.last, c.takes(prime: p) {
                c.add(prime: p)
                out.items[out.items.count - 1] = .char(c)
            } else {
                out.items.append(item)
                first.append(i)
            }
        }
        out.items = out.items.map { if case .char(let c) = $0 { .char(c.asOnePrime) } else { $0 } }
        return (out, first + [items.count])
    }
}
