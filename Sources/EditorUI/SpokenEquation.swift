// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MathCore

/// An equation as words, for VoiceOver (#570): "x to the power of 2", "fraction, a over b". Symbols and marks have the
/// names of the palettes. It also knows the place of each insertion point in the words, as VoiceOver reads what is
/// between the old one and the new one.
///
/// A part with more than one word group gets an end, so that a + b/c and (a + b)/c are not the same: "fraction, a plus b
/// over c, end fraction". Color, size and nudges are not in the words.
@MainActor
struct SpokenEquation {
    /// Where the items of a slot are in `text`, in UTF-16 units.
    private struct Place {
        var starts: [Int] = []
        var ends: [Int] = []
        /// The gap after the last item; in an empty slot the only gap.
        var end = 0
    }

    private(set) var text = ""
    private(set) var length = 0
    private var places: [SlotPath: Place] = [:]
    /// What goes in before the next word: nothing, a space, or a comma and a space.
    private var separator = ""

    /// `functions`: the names that the Math style recognizes in it.
    init(_ equation: Equation, functions: [String] = AutoStyle.functionNames) {
        if equation.root.isEmpty { places[.root] = Place(); return }
        AutoStyle.$recognized.withValue(functions) { write(equation.root, .root) }
    }

    // MARK: Insertion points

    /// The place of an insertion point in the words.
    func offset(of c: Cursor) -> Int {
        guard let p = places[c.path] else { return length }
        return p.starts.indices.contains(c.index) ? p.starts[c.index] : p.end
    }

    /// The words of the selected items of a slot.
    func range(of items: Range<Int>, in path: SlotPath) -> NSRange {
        guard let p = places[path], !items.isEmpty, p.starts.indices.contains(items.lowerBound),
              p.ends.indices.contains(items.upperBound - 1) else { return NSRange(location: length, length: 0) }
        return NSRange(location: p.starts[items.lowerBound], length: p.ends[items.upperBound - 1] - p.starts[items.lowerBound])
    }

    /// The insertion point that is nearest to a place in the words. Of two with the same place, the outer one.
    func cursor(at offset: Int) -> Cursor {
        var best = Cursor(index: 0), bestKey = (Int.max, 0, 0)
        for (path, p) in places {
            // A gap is also directly after the item before it, in front of the space or comma.
            let gaps = (p.starts + [p.end]).enumerated().map { ($0, $1, 0) } + p.ends.enumerated().map { ($0 + 1, $1, 1) }
            for (i, at, after) in gaps {
                let key = (abs(at - offset), after, path.steps.count)
                if key < bestKey { (best, bestKey) = (Cursor(path: path, index: i), key) }
            }
        }
        return best
    }

    // MARK: Words

    private mutating func separate() {
        text += separator
        length += separator.utf16.count
        separator = ""
    }

    private mutating func add(_ words: String) {
        separate()
        text += words
        length += words.utf16.count
        separator = words.hasSuffix(" ") ? "" : " "
    }

    /// Ends a part: `, end fraction`.
    private mutating func close(_ name: String) {
        separator = ", "
        add("end " + name)
    }

    private mutating func write(_ slot: Slot, _ path: SlotPath) {
        separate()
        var place = Place()
        guard !slot.isEmpty else {
            place.end = length
            places[path] = place
            add("empty")
            return
        }
        for group in Self.groups(slot) {
            separate()
            let start = length
            if let words = group.words {
                add(words)
                place.starts += group.offsets.map { start + $0 }
                place.ends += group.offsets.dropFirst().map { start + $0 } + [length]
            } else if let t = slot.items[group.items.lowerBound].template {
                write(t, path, group.items.lowerBound, hasBase: group.items.lowerBound > 0)
                place.starts.append(start)
                place.ends.append(length)
            }
        }
        place.end = length
        places[path] = place
    }

    private mutating func write(_ t: Template, _ path: SlotPath, _ item: Int, hasBase: Bool) {
        func isLong(_ k: Int) -> Bool { !Self.isShort(t.slots[k]) }
        func part(_ k: Int, in s: inout SpokenEquation) { s.write(t.slots[k], path.appending(item: item, slot: k)) }
        /// `before`, the slot, and an end if the slot is long.
        func part(_ before: String, _ k: Int, end: String, in s: inout SpokenEquation) {
            s.add(before)
            part(k, in: &s)
            if isLong(k) { s.close(end) }
            s.separator = ", "
        }
        func superscript(_ k: Int, in s: inout SpokenEquation) {
            let isPower = hasBase && !Self.isSign(t.slots[k])
            part(isPower ? "to the power of" : "superscript", k, end: isPower ? "power" : "superscript", in: &s)
        }
        let isAnyLong = t.slots.indices.contains(where: isLong)
        // Not after a fence: "close parenthesis to the power of 2".
        defer { separator = t.kind.fenceCharacters?.close != nil && t.kind != .absoluteValue ? " " : ", " }

        switch t.kind {
        case .fraction, .reducedFraction, .diagonalFraction, .slashFraction, .reducedDiagonalFraction:
            add("fraction,")
            part(0, in: &self)
            add("over")
            part(1, in: &self)
            if isAnyLong { close("fraction") }
        case .superscript: superscript(0, in: &self)
        case .subscript: part("sub", 0, end: "sub", in: &self)
        case .subSuperscript:
            part("sub", 0, end: "sub", in: &self)
            superscript(1, in: &self)
        case .leftSuperscript: part("left superscript", 0, end: "superscript", in: &self)
        case .leftSubscript: part("left subscript", 0, end: "subscript", in: &self)
        case .leftSubSuperscript:
            part("left subscript", 0, end: "subscript", in: &self)
            part("left superscript", 1, end: "superscript", in: &self)
        case .squareRoot: part("square root of", 0, end: "root", in: &self)
        case .nthRoot:
            part("root with index", 1, end: "index", in: &self)
            part("of", 0, end: "root", in: &self)
        case .longDivision: part("long division,", 0, end: "division", in: &self)
        case .longDivisionWithQuotient:
            part("long division,", 0, end: "division", in: &self)
            part("quotient", 1, end: "quotient", in: &self)
        case .braKet:
            part("bra", 0, end: "bra", in: &self)
            part("ket", 1, end: "ket", in: &self)
        case .absoluteValue:
            var isMatrix = false
            if t.slots[0].items.count == 1, case .matrix? = t.slots[0].items[0].template?.kind { isMatrix = true }
            let name = isMatrix ? "determinant" : "absolute value"
            part(name + " of", 0, end: name, in: &self)
        case .parentheses, .brackets, .braces, .fence:
            let (open, close) = t.kind.fenceCharacters ?? (nil, nil)
            if let open { add(Self.fence(open, "open")) }
            part(0, in: &self)
            if let close { add(Self.fence(close, "close")) }
        case .bigOperator(let op, let limits):
            let name = op == .sum ? "sum" : Self.name(of: .bigOperator(op, .none)).components(separatedBy: ",")[0]
            add(name)
            if limits.limitCount == 1 { add("over"); part(1, in: &self) }
            if limits.limitCount == 2 { add("from"); part(1, in: &self); add("to"); part(2, in: &self) }
            part("of", 0, end: name, in: &self)
        case .bar, .accent, .box:
            let name = Self.name(of: t.kind)
            if isAnyLong { part(name + ",", 0, end: name, in: &self) } else { part(0, in: &self); add("with " + name) }
        case .labeledArrow(let arrow, let labels):
            add((TemplatePalettes.arrowKinds.first { $0.kind == arrow }?.name ?? "Arrow").lowercased())
            if labels != .lower { part("with upper label", 0, end: "label", in: &self) }
            if labels != .upper { part("with lower label", labels == .both ? 1 : 0, end: "label", in: &self) }
        case .limit(let scripts):
            part(0, in: &self)
            if scripts != .over { add("with"); part(1, in: &self); add("below") }
            if scripts != .under { add("with"); part(scripts == .over ? 1 : 2, in: &self); add("above") }
        case .largeOperator(let limits):
            part("big operator", 0, end: "operator", in: &self)
            if limits.hasLower { part("lower limit", 1, end: "limit", in: &self) }
            if limits.hasUpper { part("upper limit", limits.hasLower ? 2 : 1, end: "limit", in: &self) }
        case .matrix(let rows, let columns):
            add("\(rows) by \(columns) matrix")
            for r in 0..<rows {
                separator = ", "
                add("row \(r + 1)")
                for c in 0..<columns {
                    separator = ", "
                    part(r * columns + c, in: &self)
                }
            }
            close("matrix")
        case .pile:
            add("\(t.slots.count) lines")
            for k in t.slots.indices {
                separator = ", "
                add("line \(k + 1),")
                part(k, in: &self)
            }
            close("lines")
        }
    }

    // MARK: Word groups

    /// Characters that are read as one: a number, a function name, a text, or one character; or a template.
    private struct Group {
        var items: Range<Int>
        /// Nil for a template.
        var words: String?
        /// Where each item starts in `words`, in UTF-16 units.
        var offsets: [Int] = []
    }

    private static func groups(_ slot: Slot) -> [Group] {
        let items = slot.items, resolved = slot.resolved()
        func char(_ i: Int) -> Char? { items.indices.contains(i) ? items[i].char : nil }
        func isDigit(_ i: Int) -> Bool { char(i).map { ("0"..."9").contains($0.scalar) } == true }
        var out: [Group] = []
        var i = 0
        while i < items.count {
            guard let c = char(i) else { out.append(Group(items: i..<(i + 1))); i += 1; continue }
            let style = resolved[i].style
            /// The next character goes on with the group.
            func goesOn(_ n: Int) -> Bool {
                guard let d = char(n), resolved[n].style == style || isDigit(i) else { return false }
                if style == .function { return !resolved[n - 1].endsFunction && d.style == c.style }
                guard char(n - 1)?.embellishments.isEmpty == true, d.embellishments.isEmpty else { return false }
                if isDigit(i) { return isDigit(n) && resolved[n].style == style || d.scalar == "." && isDigit(n + 1) }
                return c.style == .text && spaces[c.scalar] == nil && spaces[d.scalar] == nil
            }
            var end = i + 1
            while goesOn(end) { end += 1 }
            let run = items[i..<end].compactMap(\.char)
            let isRun = style == .function || isDigit(i) || (c.style == .text && spaces[c.scalar] == nil)
            var words = style == .vectorMatrix ? "bold " : ""
            var offsets: [Int] = []
            for d in run {
                offsets.append(offsets.isEmpty ? 0 : words.utf16.count)
                if d.embellishments.contains(.not) { words += "not " }
                words += isRun ? String(Character(d.scalar)) : name(of: AutoStyle.displayScalar(d))
            }
            for mark in run.flatMap(\.embellishments) where mark != .not {
                words += (mark.placement == .after || mark.placement == .before ? " " : " with ") + marks[mark, default: mark.rawValue]
            }
            out.append(Group(items: i..<end, words: words, offsets: offsets))
            i = end
        }
        return out
    }

    /// One group of characters, also with a minus: where it ends is clear.
    private static func isShort(_ slot: Slot) -> Bool {
        let g = groups(slot)
        guard g.allSatisfy({ $0.words != nil }) else { return false }
        return g.count <= 1 || g.count == 2 && g[0].words == "minus"
    }

    /// One sign, such as a star or a degree: not a power.
    private static func isSign(_ slot: Slot) -> Bool {
        guard slot.items.count == 1, let s = slot.items[0].char?.scalar else { return false }
        return !s.properties.isAlphabetic && s.properties.numericType == nil && s != "\u{221E}"
    }

    // MARK: Names

    private static func fence(_ s: Unicode.Scalar, _ side: String) -> String {
        let bar = s == "|" || s == "\u{2016}"
        return bar ? "\(side) \(name(of: s))" : name(of: s)
    }

    private static func name(of s: Unicode.Scalar) -> String {
        if let n = signs[s] ?? spaces[s] ?? symbols[s] { return n }
        guard !s.properties.isAlphabetic else { return (s.properties.isUppercase ? "capital " : "") + String(Character(s)) }
        return s.properties.name?.lowercased() ?? String(Character(s))
    }

    /// The palette name of a template.
    private static func name(of kind: TemplateKind) -> String {
        let item = PaletteCatalog.templatePalettes.lazy.flatMap(\.items)
            .first { $0.action.command.flatMap(EquationView.templateKind(for:)) == kind }
        if let item { return words(item.name) }
        if case .box = kind { return "box" }
        return kind.name
    }

    /// A palette name inside a sentence: "Phi (variant)" is "phi variant". "X strike" stays.
    private static func words(_ name: String) -> String {
        let first = name.dropFirst().first == " " ? String(name.prefix(1)) : name.prefix(1).lowercased()
        return first + name.dropFirst().filter { $0 != "(" && $0 != ")" }
    }

    private static let spaces: [Unicode.Scalar: String] = [
        MathSpace.zero: "zero space", MathSpace.onePoint: "1-point space", MathSpace.thin: "thin space",
        MathSpace.thick: "thick space", MathSpace.em: "em space", Slot.alignmentMark: "alignment mark",
    ]

    /// Signs that are not in the palettes, and brackets with their side.
    private static let signs: [Unicode.Scalar: String] = [
        "+": "plus", "-": "hyphen", "\u{2212}": "minus", "=": "equals", "<": "less than", ">": "greater than",
        "*": "asterisk", "/": "slash", "|": "vertical bar", "\u{2016}": "double vertical bar", ",": "comma", ".": "point",
        ";": "semicolon", ":": "colon", "!": "factorial", "%": "percent", " ": "space",
        "(": "open parenthesis", ")": "close parenthesis", "[": "open bracket", "]": "close bracket",
        "{": "open brace", "}": "close brace", "\u{27E8}": "open angle bracket", "\u{27E9}": "close angle bracket",
        "\u{230A}": "open floor bracket", "\u{230B}": "close floor bracket",
        "\u{2308}": "open ceiling bracket", "\u{2309}": "close ceiling bracket",
        "\u{27E6}": "open white bracket", "\u{27E7}": "close white bracket",
    ]

    /// The names of the symbol palettes. Greek first: Ω is omega and not ohm.
    private static let symbols: [Unicode.Scalar: String] = {
        var out: [Unicode.Scalar: String] = [:]
        let greek = [PaletteCatalog.greekLower, PaletteCatalog.greekUpper]
        for palette in greek + PaletteCatalog.symbolPalettes {
            for item in palette.items {
                let scalar: Unicode.Scalar? = switch item.action {
                case .insert(let s, _): s
                case .command(.greekCharacter(let c)): c.unicodeScalars.first
                default: nil
                }
                guard let scalar, out[scalar] == nil else { continue }
                out[scalar] = (palette.id == "greekUpper" ? "capital " : "") + words(item.name)
            }
        }
        return out
    }()

    private static let marks: [Embellishment: String] = {
        var out: [Embellishment: String] = [:]
        for item in PaletteCatalog.embellishments.items {
            if case .command(.embellish(let e)) = item.action { out[e] = words(item.name) }
        }
        return out
    }()
}
