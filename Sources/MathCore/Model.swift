// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// One character in a slot.
public struct Char: Equatable, Sendable {
    public var scalar: Unicode.Scalar
    /// nil means the Math style: the style comes from `AutoStyle`.
    public var style: Style?
    /// nil means the size of the slot.
    public var size: SizeRole?
    /// Size > Other...: an explicit point size in place of `size`.
    public var pointSize: Double?
    /// Size > Smaller / Larger: steps of the size increment (negative = smaller).
    public var sizeSteps: Int
    /// Style > Other...: an explicit font in place of the style's font.
    public var font: FontChoice?
    /// Marks on the character (primes, dots, bars...), innermost first.
    public var embellishments: [Embellishment]
    /// Format > Color (#164). Nil: the default, black.
    public var color: EquationColor?
    /// Nudge (Cmd+arrows, #219): moved by this much, without moving anything else. Nil: none.
    public var nudge: Nudge?

    public init(_ scalar: Unicode.Scalar, style: Style? = nil, size: SizeRole? = nil,
                pointSize: Double? = nil, sizeSteps: Int = 0, font: FontChoice? = nil,
                embellishments: [Embellishment] = [], color: EquationColor? = nil, nudge: Nudge? = nil) {
        self.scalar = scalar
        self.style = style
        self.size = size
        self.pointSize = pointSize
        self.sizeSteps = sizeSteps
        self.font = font
        self.embellishments = embellishments
        self.color = color
        self.nudge = nudge
    }
}

/// A nudge (Cmd+arrows): an offset in points, y up (#219). JSON: [dx, dy].
public struct Nudge: Hashable, Sendable {
    public var dx: Double
    public var dy: Double

    public init(dx: Double, dy: Double) {
        self.dx = dx
        self.dy = dy
    }

    /// Nil for no offset, so a nudge back to the start is no nudge.
    static func normalized(_ n: Nudge) -> Nudge? {
        n.dx == 0 && n.dy == 0 ? nil : Nudge(dx: n.dx.clamped(to: range), dy: n.dy.clamped(to: range))
    }

    /// What a reader takes. An editor stops there too, so its equation can be read again.
    static let range = -9999.0...9999
}

extension Nudge: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        dx = try c.decode(Double.self)
        dy = try c.decode(Double.self)
        guard Self.range.contains(dx), Self.range.contains(dy) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "nudge out of range"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(dx)
        try c.encode(dy)
    }
}

/// A Format > Color color: 8-bit red, green, blue. JSON: "#RRGGBB" (#164).
public struct EquationColor: Hashable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let black = EquationColor(red: 0, green: 0, blue: 0)

    /// "#RRGGBB".
    public var hex: String {
        "#" + [red, green, blue].map { ($0 < 16 ? "0" : "") + String($0, radix: 16, uppercase: true) }.joined()
    }

    /// From "#RRGGBB" (case-insensitive), or nil.
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let v = UInt32(digits, radix: 16) else { return nil }
        self.init(red: UInt8(v >> 16 & 0xFF), green: UInt8(v >> 8 & 0xFF), blue: UInt8(v & 0xFF))
    }
}

extension EquationColor: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let color = EquationColor(hex: s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "color must be #RRGGBB")
        }
        self = color
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hex)
    }
}

/// A font picked with Style > Other...: a family name and its face.
public struct FontChoice: Hashable, Codable, Sendable {
    public var family: String
    public var bold: Bool
    public var italic: Bool

    public init(family: String, bold: Bool = false, italic: Bool = false) {
        self.family = family
        self.bold = bold
        self.italic = italic
    }
}

extension Char: Codable {
    private enum CodingKeys: String, CodingKey { case ch, style, size, pointSize, sizeSteps, font, emb, color, nudge }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let s = try c.decode(String.self, forKey: .ch)
        guard s.unicodeScalars.count == 1, let scalar = s.unicodeScalars.first else {
            throw DecodingError.dataCorruptedError(forKey: .ch, in: c,
                                                   debugDescription: "ch must be one Unicode scalar")
        }
        self.scalar = scalar
        style = try c.decodeIfPresent(Style.self, forKey: .style)
        size = try c.decodeIfPresent(SizeRole.self, forKey: .size)
        // Too large: the largest size (#510). One below 1 pt is kept, and drawn at 1 pt (`SizeTable.points`).
        pointSize = try c.decodeIfPresent(Double.self, forKey: .pointSize).map { min($0, SizeDefinition.fullRange.upperBound) }
        sizeSteps = (try c.decodeIfPresent(Int.self, forKey: .sizeSteps) ?? 0).clamped(to: SizeTable.stepRange)
        font = try c.decodeIfPresent(FontChoice.self, forKey: .font)
        embellishments = try c.decodeIfPresent([Embellishment].self, forKey: .emb) ?? []
        color = try c.decodeIfPresent(EquationColor.self, forKey: .color)
        nudge = try c.decodeIfPresent(Nudge.self, forKey: .nudge)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(String(Character(scalar)), forKey: .ch)
        try c.encodeIfPresent(style, forKey: .style)
        try c.encodeIfPresent(size, forKey: .size)
        try c.encodeIfPresent(pointSize, forKey: .pointSize)
        if sizeSteps != 0 { try c.encode(sizeSteps, forKey: .sizeSteps) }
        try c.encodeIfPresent(font, forKey: .font)
        if !embellishments.isEmpty { try c.encode(embellishments, forKey: .emb) }
        try c.encodeIfPresent(color, forKey: .color)
        try c.encodeIfPresent(nudge, forKey: .nudge)
    }
}

/// An element of a slot: a character or a template.
public enum Item: Equatable, Sendable {
    case char(Char)
    case template(Template)

    public var char: Char? {
        if case .char(let c) = self { return c }
        return nil
    }

    public var template: Template? {
        if case .template(let t) = self { return t }
        return nil
    }
}

extension Item: Codable {
    private enum CodingKeys: String, CodingKey { case char, template }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if c.contains(.char) {
            self = .char(try c.decode(Char.self, forKey: .char))
        } else if c.contains(.template) {
            self = .template(try c.decode(Template.self, forKey: .template))
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "unknown item kind"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .char(let ch): try c.encode(ch, forKey: .char)
        case .template(let t): try c.encode(t, forKey: .template)
        }
    }
}

/// A row of items with one size role.
public struct Slot: Equatable, Codable, Sendable {
    public var items: [Item]
    public var size: SizeRole
    /// Format > Line Spacing… on a pile line (#219): baseline to baseline from the line above,
    /// in percent of the Full size. Nil: Define Spacing > Line spacing.
    public var lineSpacing: Double?

    public init(items: [Item] = [], size: SizeRole = .full) {
        self.items = items
        self.size = size
    }

    /// A slot of Math-style characters, e.g. `Slot(text: "sinx")`.
    public init(text: String, size: SizeRole = .full) {
        self.init(items: text.unicodeScalars.map { .char(Char($0)) }, size: size)
    }
}

extension Slot {
    /// The coding keys are those that the compiler makes for `encode`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decode([Item].self, forKey: .items)
        size = try c.decode(SizeRole.self, forKey: .size)
        lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing)?.clamped(to: Equation.spacingRange)
    }
}

extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self { min(max(self, r.lowerBound), r.upperBound) }
}

/// An equation document.
public struct Equation: Equatable, Sendable {
    /// Version of the JSON format. Bump it when the encoding changes.
    /// 1: characters only (M1). 2: templates (M2). 3: M4 templates (big operators,
    /// matrices, piles, bars, accents, labeled arrows, boxes, fences) and embellishments.
    /// 4: bra-ket, reduced diagonal fraction, long division, left scripts, generic big operator (#69).
    /// 5: Align At = / . (`HAlignment.equals`, `.decimal`), vertical alignment of piles and
    /// matrices, matrix row alignment, equal column widths / row heights, partition lines,
    /// Format > Color on characters and templates (#164); nudges, pile line spacing, fence
    /// alignment, Inline Equation (#219). Older readers ignore these keys.
    /// 6: the equation's own style, size and spacing definitions (`styles`, `sizes`, `spacing`,
    /// #429, #436).
    public static let currentFormatVersion = 6
    /// The limits of a Define Spacing value and of Line Spacing, in percent.
    public static let spacingRange = 0.0...10_000

    public var formatVersion: Int
    public var root: Slot
    /// Format > Inline Equation (#219): the equation sits in a line of text (MathML
    /// display="inline") or is a display equation (display="block"). The picture is the same.
    public var isInline = true
    /// The equation's own style definitions (Style > Define, #429), by style name ("text", "function"...).
    /// The editor always writes them, and the two tables below (#498). Nil: from a version that left out what
    /// was the same as the preferences for new equations; those are used.
    public var styles: [String: StyleDefinition]?
    /// The equation's own Define Sizes (#436).
    public var sizes: SizeDefinition?
    /// The equation's own Define Spacing values, by dimension name (#436).
    public var spacing: [String: Double]?
    /// The function names that the Math style recognized in this equation (Preferences > Functions Recognized, #526).
    /// Nil: from a version that did not write them; the list of the app is used.
    public var functions: [String]?

    public init(root: Slot = Slot(), formatVersion: Int = Equation.currentFormatVersion) {
        self.formatVersion = formatVersion
        self.root = root
    }

    /// The slot at `path`, or nil if the path does not exist.
    public func slot(at path: SlotPath) -> Slot? {
        var slot = root
        for step in path.steps {
            guard step.item >= 0, step.item < slot.items.count, let t = slot.items[step.item].template,
                  step.slot >= 0, step.slot < t.slots.count else { return nil }
            slot = t.slots[step.slot]
        }
        return slot
    }

    /// Runs `body` on the slot at `path`. Returns false if the path does not exist.
    @discardableResult
    public mutating func modifySlot(at path: SlotPath, _ body: (inout Slot) -> Void) -> Bool {
        guard slot(at: path) != nil else { return false }
        Self.modify(&root, path.steps[...], body)
        return true
    }

    private static func modify(_ slot: inout Slot, _ steps: ArraySlice<SlotPath.Step>, _ body: (inout Slot) -> Void) {
        guard let step = steps.first else { body(&slot); return }
        guard case .template(var t) = slot.items[step.item] else { return }
        modify(&t.slots[step.slot], steps.dropFirst(), body)
        slot.items[step.item] = .template(t)
    }

    /// The template that holds the slot at `path` (nil for the root).
    public func template(holding path: SlotPath) -> Template? {
        guard let parent = path.parent else { return nil }
        return slot(at: parent.path)?.items[parent.item].template
    }

    /// Every slot path in depth-first order: a slot, then the slots of each of
    /// its templates from left to right, each template's slots in slot order.
    /// The root comes first. Tab uses it only to wrap from the top slot (`EditorState.tab`).
    public var slotPaths: [SlotPath] {
        var out: [SlotPath] = []
        func walk(_ slot: Slot, _ path: SlotPath) {
            out.append(path)
            for (i, item) in slot.items.enumerated() {
                guard let t = item.template else { continue }
                for (k, s) in t.slots.enumerated() { walk(s, path.appending(item: i, slot: k)) }
            }
        }
        walk(root, .root)
        return out
    }
}

/// How an equation is drawn, beside its characters: its own styles, sizes and spacing (#429, #436), and all names that the
/// Math style recognizes in it (#526). The editor keeps them
/// outside `EditorState`; the undo history keeps them for a step that changed them (#525).
public struct EquationLook: Equatable, Sendable {
    public var styles: [String: StyleDefinition]?
    public var sizes: SizeDefinition?
    public var spacing: [String: Double]?
    public var functionNames: [String]?

    public init(styles: [String: StyleDefinition]? = nil, sizes: SizeDefinition? = nil, spacing: [String: Double]? = nil,
                functionNames: [String]? = nil) {
        self.styles = styles
        self.sizes = sizes
        self.spacing = spacing
        self.functionNames = functionNames
    }

    /// What `equation` brings. `names`: the list of the app.
    public init(_ equation: Equation, names: [String]) {
        self.init(styles: equation.styles, sizes: equation.sizes, spacing: equation.spacing,
                  functionNames: equation.functions.map { equation.namesToRecognize(used: $0, from: names) })
    }
}

extension Equation: Codable {
    private enum CodingKeys: String, CodingKey { case formatVersion, root, inline, styles, sizes, spacing, functions }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try c.decode(Int.self, forKey: .formatVersion)
        root = try c.decodeIfPresent(Slot.self, forKey: .root) ?? Slot()
        isInline = try c.decodeIfPresent(Bool.self, forKey: .inline) ?? true
        // Bad style data drops the styles, not the equation.
        if let st = try? c.decodeIfPresent([String: StyleDefinition].self, forKey: .styles),
           st.count <= StyleDefinition.maxCount, st.allSatisfy({ $0.key.count <= 32 && $0.value.family.count <= 256 }) {
            styles = st
        }
        if let sz = try? c.decodeIfPresent(SizeDefinition.self, forKey: .sizes), sz.isValid { sizes = sz }
        if let sp = try? c.decodeIfPresent([String: Double].self, forKey: .spacing), sp.count <= 64,
           sp.allSatisfy({ $0.key.count <= 32 && Self.spacingRange.contains($0.value) }) {
            spacing = sp
        }
        if let names = try? c.decodeIfPresent([String].self, forKey: .functions), names.count <= 256,
           names.allSatisfy(AutoStyle.isValidFunctionName) {
            functions = names
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(formatVersion, forKey: .formatVersion)
        try c.encode(root, forKey: .root)
        if !isInline { try c.encode(false, forKey: .inline) }
        if let styles { try c.encode(styles, forKey: .styles) }
        if let sizes { try c.encode(sizes, forKey: .sizes) }
        if let spacing { try c.encode(spacing, forKey: .spacing) }
        if let functions { try c.encode(functions, forKey: .functions) }
    }
}

/// An equation's own Define Sizes (#436): the Full size in points, the other sizes in percent
/// of it by size name, and the Smaller / Larger step in points.
public struct SizeDefinition: Hashable, Codable, Sendable {
    public var full: Double
    public var percent: [String: Double]
    public var increment: Double

    public init(full: Double, percent: [String: Double], increment: Double) {
        self.full = full
        self.percent = percent
        self.increment = increment
    }

    /// The limits of Define Sizes, of a payload and of a preferences file: Full in points, the other sizes
    /// in percent, the Smaller / Larger step in points (#505).
    public static let fullRange = 1.0...1000
    public static let percentRange = 1.0...1000
    public static let incrementRange = 0.1...100

    /// Sizes a reader keeps; anything else drops the table. The dialog took a smaller step before.
    public var isValid: Bool {
        Self.fullRange.contains(full) && (0...Self.incrementRange.upperBound).contains(increment) && percent.count <= 32
            && percent.allSatisfy { $0.key.count <= 32 && Self.percentRange.contains($0.value) }
    }
}

/// One style's font in an equation's own style definitions (#429).
public struct StyleDefinition: Hashable, Codable, Sendable {
    public var family: String
    public var bold: Bool
    public var italic: Bool

    /// More entries than this is not style data: dropped.
    public static let maxCount = 32

    public init(_ family: String, bold: Bool = false, italic: Bool = false) {
        self.family = family
        self.bold = bold
        self.italic = italic
    }
}

extension Slot {
    /// True when the slot has no items.
    public var isEmpty: Bool { items.isEmpty }

    /// A plain-text form for tests, e.g. `x^(2)+(1)/(2)`. VoiceOver gets words (`SpokenEquation` in EditorUI).
    public var linearText: String {
        items.map { item -> String in
            switch item {
            case .char(let c): return String(Character(c.scalar)) + c.embellishments.map(\.linearSuffix).joined()
            case .template(let t): return t.linearText
            }
        }.joined()
    }

    /// Sets this slot's size and the sizes of all nested slots from the template rules.
    public mutating func resize(to size: SizeRole) {
        self.size = size
        for i in items.indices {
            guard case .template(var t) = items[i] else { continue }
            let sizes = t.kind.slotSizes(in: size, count: t.slots.count)
            for k in t.slots.indices { t.slots[k].resize(to: sizes[k]) }
            items[i] = .template(t)
        }
    }
}

extension Equation {
    public var linearText: String { root.linearText }
}
