/// The M2 templates. Slot order follows MathType's (MTEF) order and is the Tab order.
public enum TemplateKind: String, Codable, CaseIterable, Sendable {
    /// Slots: numerator, denominator. Full size, like the parent slot.
    case fraction
    /// Slots: numerator, denominator, one size smaller (Cmd+T, Shift+F).
    case reducedFraction
    /// Slots: numerator, denominator; raised numerator, diagonal bar, lowered denominator (Cmd+/).
    case diagonalFraction
    /// Slots: numerator, denominator on the baseline with a slash between (Cmd+T, Control+/).
    case slashFraction
    /// Slot: the superscript. Attaches to the item on its left.
    case superscript
    /// Slot: the subscript. Attaches to the item on its left.
    case `subscript`
    /// Slots: subscript, superscript (MTEF order).
    case subSuperscript
    /// Slot: the radicand.
    case squareRoot
    /// Slots: radicand, index (MTEF order).
    case nthRoot
    case parentheses, brackets, braces, absoluteValue

    public var slotCount: Int {
        switch self {
        case .fraction, .reducedFraction, .diagonalFraction, .slashFraction, .subSuperscript, .nthRoot: 2
        default: 1
        }
    }

    public var isScript: Bool { self == .superscript || self == .subscript || self == .subSuperscript }

    public var isFence: Bool {
        switch self {
        case .parentheses, .brackets, .braces, .absoluteValue: true
        default: false
        }
    }

    /// Opening and closing characters of a fence.
    public var fenceCharacters: (open: Unicode.Scalar, close: Unicode.Scalar)? {
        switch self {
        case .parentheses: ("(", ")")
        case .brackets: ("[", "]")
        case .braces: ("{", "}")
        case .absoluteValue: ("|", "|")
        default: nil
        }
    }

    /// Size role of each slot when the template sits in a slot of size `parent`.
    /// Scripts, root indexes and reduced fractions go one size down; nothing goes
    /// below Sub-subscript (docs/reference/mathtype6-mac-ui.md section 7).
    public func slotSizes(in parent: SizeRole) -> [SizeRole] {
        let smaller = parent.smaller
        switch self {
        case .superscript, .subscript, .reducedFraction: return Array(repeating: smaller, count: slotCount)
        case .subSuperscript: return [smaller, smaller]
        case .nthRoot: return [parent, smaller]
        default: return Array(repeating: parent, count: slotCount)
        }
    }

    /// The slot that Up (true) or Down (false) goes to from `slot`, if any.
    public func verticalNeighbor(of slot: Int, up: Bool) -> Int? {
        switch self {
        case .fraction, .reducedFraction, .diagonalFraction, .slashFraction:
            return up ? (slot == 1 ? 0 : nil) : (slot == 0 ? 1 : nil)
        case .subSuperscript, .nthRoot:
            return up ? (slot == 0 ? 1 : nil) : (slot == 1 ? 0 : nil)
        default:
            return nil
        }
    }
}

extension SizeRole {
    /// The script size for a slot of this size: Full -> Sub -> Sub-sub (the floor).
    public var smaller: SizeRole {
        switch self {
        case .full, .symbol, .subSymbol, .user1, .user2: .sub
        case .sub, .subSub: .subSub
        }
    }
}

/// A template: a kind and its slots.
public struct Template: Equatable, Codable, Sendable {
    public var kind: TemplateKind
    public var slots: [Slot]

    public init(kind: TemplateKind, slots: [Slot]) {
        precondition(slots.count == kind.slotCount, "\(kind) has \(kind.slotCount) slots")
        self.kind = kind
        self.slots = slots
    }

    /// A template with empty slots, sized for a parent slot of size `parent`.
    public init(_ kind: TemplateKind, in parent: SizeRole = .full) {
        self.kind = kind
        self.slots = kind.slotSizes(in: parent).map { Slot(size: $0) }
    }

    /// A template with the given slot contents, sized for `parent`.
    public init(_ kind: TemplateKind, _ contents: [Slot], in parent: SizeRole = .full) {
        self.init(kind: kind, slots: contents)
        let sizes = kind.slotSizes(in: parent)
        for k in slots.indices { slots[k].resize(to: sizes[k]) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(TemplateKind.self, forKey: .kind)
        slots = try c.decode([Slot].self, forKey: .slots)
        guard slots.count == kind.slotCount else {
            throw DecodingError.dataCorruptedError(forKey: .slots, in: c,
                                                   debugDescription: "\(kind) needs \(kind.slotCount) slots")
        }
    }

    public var isAllEmpty: Bool { slots.allSatisfy(\.isEmpty) }

    var linearText: String {
        let s = slots.map { "(" + $0.linearText + ")" }
        switch kind {
        case .fraction, .diagonalFraction, .slashFraction: return s[0] + "/" + s[1]
        case .reducedFraction: return s[0] + "//" + s[1]
        case .superscript: return "^" + s[0]
        case .subscript: return "_" + s[0]
        case .subSuperscript: return "_" + s[0] + "^" + s[1]
        case .squareRoot: return "√" + s[0]
        case .nthRoot: return "root" + s[1] + s[0]
        case .parentheses, .brackets, .braces, .absoluteValue:
            let f = kind.fenceCharacters!
            return String(Character(f.open)) + slots[0].linearText + String(Character(f.close))
        }
    }
}
