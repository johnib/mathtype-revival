// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MathCore

/// SplitMix64: a small seeded generator, so every case comes back from its seed.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &self) < p }
    mutating func pick<T>(_ a: [T]) -> T { a.randomElement(using: &self)! }
    mutating func int(_ r: ClosedRange<Int>) -> Int { Int.random(in: r, using: &self) }
}

/// Seeds per property. Fixed, so CI runs the same cases each time.
enum Seeds {
    /// 500 in CI; set PROPERTY_SEEDS for a longer local hunt.
    static let count = ProcessInfo.processInfo.environment["PROPERTY_SEEDS"].flatMap(Int.init) ?? 500
    static let all: [UInt64] = (0..<UInt64(count)).map { $0 &* 7919 &+ 17 }
    /// Part `k` of `n`: parameterized tests run the parts in parallel.
    static func chunk(_ k: Int, of n: Int) -> [UInt64] {
        all.enumerated().filter { $0.offset % n == k }.map(\.element)
    }
    static let chunks = 0..<10
}

/// Random equations: every template kind, embellishments, styles, sizes, nesting
/// up to depth 5, empty slots, TeX/XML special characters and non-BMP scalars.
struct EquationGenerator {
    var maxDepth = 5
    var maxItems = 4

    static let scalars: [Unicode.Scalar] = Array("abxyzfgjpqsinco0123456789+-=<>()[]!,;.:/*|'\"".unicodeScalars)
        + ["\\", "{", "}", "<", ">", "&", "%", "#", "_", "^", "~", "$", "@", "`", "?"]
        + ["\u{3B1}", "\u{3B2}", "\u{3C0}", "\u{3A3}", "\u{3A9}", "\u{3BF}", "\u{3D5}"]
        + ["\u{2211}", "\u{222B}", "\u{221E}", "\u{2202}", "\u{2264}", "\u{2260}", "\u{2192}", "\u{2208}", "\u{00D7}",
           "\u{2212}", "\u{22C5}", "\u{2026}", "\u{00B0}", "\u{2032}", "\u{210F}"]
        + ["\u{211D}", "\u{2124}", "\u{2102}", "\u{211A}", "\u{2115}", "\u{2118}", "\u{2135}", "\u{2221}", "\u{25AD}", "\u{25B1}", "\u{019B}"] // ℝ ℤ ℂ ℚ ℕ ℘ ℵ ∡ ▭ ▱ ƛ
        + ["\u{1D538}", "\u{1D465}", "\u{1D4AE}", "\u{1D7D9}", "\u{1F600}", "\u{10348}"] // 𝔸 𝑥 𝒮 𝟙 😀 𐍈
        + ["\u{0233}", "\u{012B}", "\u{00E5}", "\u{03AC}", "\u{0131}", "\u{01D6}"] // ȳ ī å ά ı ǖ (#589)
        + ["\u{00E9}", "\u{05D0}", "\u{4E2D}", " "] + MathSpace.all

    /// The fences the palettes offer, plus missing sides.
    static let fenceScalars: [Unicode.Scalar?] = ["(", ")", "[", "]", "{", "}", "|", "\u{2016}", "\u{27E8}", "\u{27E9}",
                                                  "\u{230A}", "\u{230B}", "\u{2308}", "\u{2309}", "\u{27E6}", "\u{27E7}", nil]

    static let fontFamilies = ["Times", "Courier", "Helvetica Neue", "STIX Two Math", "Weird & <Font> \"x\" \\ {}", "𝔸 font"]

    static let pointSizes: [Double] = [1, 7.5, 9, 12, 13.37, 24, 0.1 + 0.2, 72, 1.0 / 3.0, 100]

    func equation(_ rng: inout SeededRNG) -> Equation {
        Equation(root: slot(size: .full, depth: 0, &rng), formatVersion: rng.int(1...Equation.currentFormatVersion))
    }

    func slot(size: SizeRole, depth: Int, _ rng: inout SeededRNG) -> Slot {
        // Some slots stay empty at every level.
        let n = rng.chance(0.15) ? 0 : rng.int(1...maxItems)
        var items: [Item] = []
        for _ in 0..<n {
            let templateChance = depth >= maxDepth ? 0 : 0.45 - 0.07 * Double(depth)
            if rng.chance(templateChance) {
                items.append(.template(template(parent: size, depth: depth + 1, &rng)))
            } else {
                items.append(.char(char(&rng)))
            }
        }
        return Slot(items: items, size: size)
    }

    func char(_ rng: inout SeededRNG) -> Char {
        var c = Char(rng.pick(Self.scalars))
        if rng.chance(0.3) { c.style = rng.pick(Style.allCases) }
        if rng.chance(0.15) { c.size = rng.pick(SizeRole.allCases) }
        if rng.chance(0.08) { c.pointSize = rng.pick(Self.pointSizes) }
        if rng.chance(0.1) { c.sizeSteps = rng.int(-3...3) }
        if rng.chance(0.06) {
            c.font = FontChoice(family: rng.pick(Self.fontFamilies), bold: rng.chance(0.5), italic: rng.chance(0.5))
        }
        if rng.chance(0.2) {
            c.embellishments = (0..<rng.int(1...3)).map { _ in rng.pick(Embellishment.allCases) }
        }
        if rng.chance(0.1) { c.color = rng.pick(Self.colors) }
        if rng.chance(0.05) { c.nudge = Nudge(dx: Double(rng.int(-4...4)) / 2, dy: Double(rng.int(-4...4)) / 2) }
        return c
    }

    /// Format > Color samples (#164).
    static let colors = [EquationColor(red: 255, green: 0, blue: 0), EquationColor(red: 0, green: 128, blue: 255)]

    func kind(_ rng: inout SeededRNG) -> TemplateKind {
        switch rng.int(0...11) {
        case 0: return rng.pick(TemplateKind.simpleKinds)
        case 1: return rng.pick(TemplateKind.moreSimpleKinds)
        case 2: return .fence(open: rng.pick(Self.fenceScalars), close: rng.pick(Self.fenceScalars))
        case 3: return .bigOperator(rng.pick(BigOperator.allCases), rng.pick(Limits.allCases))
        case 4: return .bar(rng.pick(BarKind.allCases))
        case 5: return .accent(rng.pick(AccentKind.allCases))
        case 6: return .labeledArrow(rng.pick(ArrowKind.allCases), rng.pick(ArrowLabels.allCases))
        case 7: return .matrix(rows: rng.int(1...4), columns: rng.int(1...4))
        case 8: return .pile
        case 9: return .box(BoxSides(rawValue: rng.int(0...15)))
        case 10: return .limit(rng.pick(ScriptPlacement.allCases))
        default: return .largeOperator(rng.pick(OperatorLimits.allCases))
        }
    }

    func template(parent: SizeRole, depth: Int, _ rng: inout SeededRNG) -> Template {
        let k = kind(&rng)
        let count = k == .pile ? rng.int(1...4) : k.slotCount
        let sizes = k.slotSizes(in: parent, count: count)
        let slots = sizes.map { slot(size: $0, depth: depth, &rng) }
        var alignments: [HAlignment] = []
        switch k {
        case .pile where rng.chance(0.4): alignments = [rng.pick(HAlignment.allCases)]
        case .matrix(_, let c) where rng.chance(0.4): alignments = (0..<c).map { _ in rng.pick(HAlignment.allCases) }
        default: break
        }
        // #164: vertical alignment of piles and matrices, matrix row alignment.
        var vertical = VAlignment.center
        var rows: [RowAlignment] = []
        switch k {
        case .pile, .matrix: if rng.chance(0.3) { vertical = rng.pick(VAlignment.allCases) }
        default: break
        }
        if case .matrix(let r, _) = k, rng.chance(0.3) { rows = (0..<r).map { _ in rng.pick(RowAlignment.allCases) } }
        var t = Template(kind: k, slots: slots, alignments: alignments, verticalAlignment: vertical, rowAlignments: rows)
        if rng.chance(0.1) { t.color = rng.pick(Self.colors) }
        if rng.chance(0.05) { t.nudge = Nudge(dx: 1, dy: -1) }
        if t.kind.isFence, rng.chance(0.3) { t.fenceAlignment = rng.pick(FenceAlignment.allCases) }
        if case .pile = t.kind, rng.chance(0.3) { t.slots[t.slots.count - 1].lineSpacing = Double(rng.int(50...300)) }
        // Matrix dialog: equal sizes and partition lines.
        if case .matrix(let r, let c) = k, rng.chance(0.3) {
            t.equalColumnWidths = rng.chance(0.5)
            t.equalRowHeights = rng.chance(0.5)
            t.columnLines = Template.normalized((0..<(c - 1)).map { _ in rng.pick(MatrixLine.allCases) }, count: c - 1)
            t.rowLines = Template.normalized((0..<(r - 1)).map { _ in rng.pick(MatrixLine.allCases) }, count: r - 1)
        }
        return t
    }
}

// MARK: Shrinking

/// Greedy shrinking: smaller candidates of an equation, tried until none fails.
enum Shrink {
    /// Shrinks `value` while `fails` holds, at most `limit` steps.
    static func minimize(_ eq: Equation, limit: Int = 2000, _ fails: (Equation) -> Bool) -> Equation {
        var current = eq
        var steps = 0
        var progress = true
        while progress, steps < limit {
            progress = false
            for c in candidates(current) {
                steps += 1
                if fails(c) { current = c; progress = true; break }
                if steps >= limit { break }
            }
        }
        return current
    }

    static func candidates(_ eq: Equation) -> [Equation] {
        var out: [Equation] = []
        if eq.formatVersion != Equation.currentFormatVersion {
            var e = eq; e.formatVersion = Equation.currentFormatVersion; out.append(e)
        }
        out += slotCandidates(eq.root).map { Equation(root: $0, formatVersion: eq.formatVersion) }
        return out
    }

    /// Smaller versions of a slot: fewer items, a template replaced by one of its slots'
    /// items, simpler characters, and the same for each nested slot.
    static func slotCandidates(_ s: Slot) -> [Slot] {
        var out: [Slot] = []
        // Halves first, then one item at a time.
        if s.items.count > 1 {
            let h = s.items.count / 2
            out.append(Slot(items: Array(s.items[..<h]), size: s.size))
            out.append(Slot(items: Array(s.items[h...]), size: s.size))
        }
        for i in s.items.indices {
            var t = s; t.items.remove(at: i); out.append(t)
        }
        for i in s.items.indices {
            switch s.items[i] {
            case .template(let tp):
                for inner in tp.slots {
                    var t = s; t.items.replaceSubrange(i...i, with: inner.items); out.append(t)
                }
                for k in tp.slots.indices {
                    for smaller in slotCandidates(tp.slots[k]) {
                        var tp2 = tp; tp2.slots[k] = smaller
                        var t = s; t.items[i] = .template(tp2); out.append(t)
                    }
                }
                if !tp.alignments.isEmpty {
                    var tp2 = tp; tp2.alignments = []
                    var t = s; t.items[i] = .template(tp2); out.append(t)
                }
                if tp.verticalAlignment != .center || !tp.rowAlignments.isEmpty || !tp.columnLines.isEmpty
                    || !tp.rowLines.isEmpty || tp.equalColumnWidths || tp.equalRowHeights || tp.color != nil {
                    var tp2 = tp; tp2.verticalAlignment = .center; tp2.rowAlignments = []; tp2.color = nil
                    tp2.columnLines = []; tp2.rowLines = []; tp2.equalColumnWidths = false; tp2.equalRowHeights = false
                    var t = s; t.items[i] = .template(tp2); out.append(t)
                }
                if case .pile = tp.kind, tp.slots.count > 1 {
                    var tp2 = tp; tp2.slots.removeLast()
                    if !tp2.alignments.isEmpty { tp2.alignments = [tp2.alignments[0]] }
                    var t = s; t.items[i] = .template(tp2); out.append(t)
                }
            case .char(let c):
                let plain = Char(c.scalar)
                if c != plain { var t = s; t.items[i] = .char(plain); out.append(t) }
                if !c.embellishments.isEmpty, c.embellishments.count > 1 {
                    var c2 = c; c2.embellishments = [c.embellishments[0]]
                    var t = s; t.items[i] = .char(c2); out.append(t)
                }
                for (field, change) in charSimplifications where field(c) {
                    var c2 = c; change(&c2)
                    var t = s; t.items[i] = .char(c2); out.append(t)
                }
                if c.scalar != "x" {
                    var c2 = c; c2.scalar = "x"
                    var t = s; t.items[i] = .char(c2); out.append(t)
                }
            }
        }
        return out
    }

    nonisolated(unsafe) static let charSimplifications: [((Char) -> Bool, (inout Char) -> Void)] = [
        ({ $0.style != nil }, { $0.style = nil }),
        ({ $0.size != nil }, { $0.size = nil }),
        ({ $0.pointSize != nil }, { $0.pointSize = nil }),
        ({ $0.sizeSteps != 0 }, { $0.sizeSteps = 0 }),
        ({ $0.font != nil }, { $0.font = nil }),
        ({ !$0.embellishments.isEmpty }, { $0.embellishments = [] }),
    ]
}

extension Equation {
    /// Compact JSON for failure messages and issue repros.
    var json: String { (try? EquationCodec.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "<unencodable>" }

    /// Every template, depth-first.
    var allTemplates: [Template] {
        var out: [Template] = []
        func walk(_ s: Slot) {
            for item in s.items { if let t = item.template { out.append(t); t.slots.forEach(walk) } }
        }
        walk(root)
        return out
    }

    var allChars: [Char] {
        var out: [Char] = []
        func walk(_ s: Slot) {
            for item in s.items {
                switch item {
                case .char(let c): out.append(c)
                case .template(let t): t.slots.forEach(walk)
                }
            }
        }
        walk(root)
        return out
    }
}
