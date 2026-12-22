// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// Big operators (sums, products, set operators, integrals). The glyph comes
/// from the math font at the Symbol size.
public enum BigOperator: String, Codable, CaseIterable, Sendable {
    case sum, product, coproduct, union, intersection
    case integral, doubleIntegral, tripleIntegral, contourIntegral, areaIntegral, volumeIntegral
    case clockwiseIntegral, counterClockwiseIntegral

    public var scalar: Unicode.Scalar {
        switch self {
        case .sum: "\u{2211}"
        case .product: "\u{220F}"
        case .coproduct: "\u{2210}"
        case .union: "\u{22C3}"
        case .intersection: "\u{22C2}"
        case .integral: "\u{222B}"
        case .doubleIntegral: "\u{222C}"
        case .tripleIntegral: "\u{222D}"
        case .contourIntegral: "\u{222E}"
        case .areaIntegral: "\u{222F}"
        case .volumeIntegral: "\u{2230}"
        case .clockwiseIntegral: "\u{2232}"
        case .counterClockwiseIntegral: "\u{2233}"
        }
    }

    public var isIntegral: Bool {
        switch self {
        case .sum, .product, .coproduct, .union, .intersection: false
        default: true
        }
    }
}

/// Where the limits of a big operator go.
public enum Limits: String, Codable, CaseIterable, Sendable {
    /// No limits: one slot (the operand).
    case none
    /// A lower limit under the operator.
    case under
    /// Lower and upper limits under and over the operator.
    case underOver
    /// A lower limit at the subscript position.
    case sub
    /// Lower and upper limits at the subscript and superscript positions.
    case subSup

    /// Slots after the operand: 0, 1 (lower) or 2 (lower, upper).
    public var limitCount: Int {
        switch self {
        case .none: 0
        case .under, .sub: 1
        case .underOver, .subSup: 2
        }
    }

    /// True for limits under / over the operator, false for limits at the script positions.
    public var isUnderOver: Bool { self == .under || self == .underOver }
}

/// Lines over, under or through a slot.
public enum BarKind: String, Codable, CaseIterable, Sendable {
    case over, overDouble, under, underDouble
    case strikeHorizontal, strikeX, strikeUp, strikeDown
}

/// A stretchy mark over or under a slot (Underbar and overbar palette, horizontal braces).
public enum AccentKind: String, Codable, CaseIterable, Sendable {
    case tilde, hat, arc
    case overRightArrow, overLeftArrow, overRightHarpoon, overDoubleArrow
    case underRightArrow, underLeftArrow, underRightHarpoon, underDoubleArrow
    case overBrace, underBrace, overBracket, underBracket

    /// The math font character that stretches horizontally.
    public var scalar: Unicode.Scalar {
        switch self {
        case .tilde: "\u{0303}"
        case .hat: "\u{0302}"
        case .arc: "\u{23DC}"
        case .overRightArrow, .underRightArrow: "\u{20D7}"
        case .overLeftArrow, .underLeftArrow: "\u{20D6}"
        case .overRightHarpoon, .underRightHarpoon: "\u{20D1}"
        case .overDoubleArrow, .underDoubleArrow: "\u{20E1}"
        case .overBrace: "\u{23DE}"
        case .underBrace: "\u{23DF}"
        case .overBracket: "\u{23B4}"
        case .underBracket: "\u{23B5}"
        }
    }

    public var isBelow: Bool {
        switch self {
        case .underRightArrow, .underLeftArrow, .underRightHarpoon, .underDoubleArrow, .underBrace, .underBracket: true
        default: false
        }
    }
}

/// The arrows of the Labeled arrows palette.
public enum ArrowKind: String, Codable, CaseIterable, Sendable {
    case right, left, both, double, largeOverSmall, smallOverLarge, harpoons
    case largeOverSmallHarpoon, smallOverLargeHarpoon

    /// The stretchy arrows, top first, and the length of each (1 = full).
    public var parts: [(scalar: Unicode.Scalar, length: Double)] {
        switch self {
        case .right: [("\u{2192}", 1)]
        case .left: [("\u{2190}", 1)]
        case .both: [("\u{2194}", 1)]
        case .double: [("\u{2192}", 1), ("\u{2190}", 1)]
        case .largeOverSmall: [("\u{2192}", 1), ("\u{2190}", 0.6)]
        case .smallOverLarge: [("\u{2192}", 0.6), ("\u{2190}", 1)]
        case .harpoons: [("\u{21C0}", 1), ("\u{21BD}", 1)]
        case .largeOverSmallHarpoon: [("\u{21C0}", 1), ("\u{21BD}", 0.6)]
        case .smallOverLargeHarpoon: [("\u{21C0}", 0.6), ("\u{21BD}", 1)]
        }
    }
}

/// Which labels a labeled arrow has.
public enum ArrowLabels: String, Codable, CaseIterable, Sendable {
    case upper, lower, both
}

/// The sides of a box template.
public struct BoxSides: OptionSet, Hashable, Codable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let top = BoxSides(rawValue: 1)
    public static let bottom = BoxSides(rawValue: 2)
    public static let left = BoxSides(rawValue: 4)
    public static let right = BoxSides(rawValue: 8)
    public static let all: BoxSides = [.top, .bottom, .left, .right]
}

/// Which scripts an over/under-script template has (lim under a function name).
public enum ScriptPlacement: String, Codable, CaseIterable, Sendable {
    case over, under, overUnder

    var hasUnder: Bool { self != .over }
    var hasOver: Bool { self != .under }
}

/// Where the limits of a generic big operator go (Subscripts and superscripts palette):
/// at the script positions or over / under the operator.
public enum OperatorLimits: String, Codable, CaseIterable, Sendable {
    case sup, sub, subSup, over, under, overUnder

    public var hasLower: Bool { self == .sub || self == .subSup || self == .under || self == .overUnder }
    public var hasUpper: Bool { self == .sup || self == .subSup || self == .over || self == .overUnder }
    /// True for limits over / under the operator, false for script positions.
    public var isOverUnder: Bool { self == .over || self == .under || self == .overUnder }
    /// Limit slots after the operator: 1 or 2.
    public var limitCount: Int { (hasLower ? 1 : 0) + (hasUpper ? 1 : 0) }
}

/// Horizontal alignment of pile lines and matrix columns.
/// `equals` and `decimal` are Format > Align At = and Align At . (#164): the lines line up at
/// their split point (`Slot.alignmentSplit`).
public enum HAlignment: String, Codable, CaseIterable, Sendable {
    case left, center, right, equals, decimal

    /// True for Align At = and Align At .: the column splits at a point in each line.
    public var splits: Bool { self == .equals || self == .decimal }
}

/// Format > Align At Top / Center / Bottom: what part of a pile or matrix sits on the
/// baseline of the slot around it (#164). Top: the baseline of the first line; Center: the
/// middle on the math axis (the default, marked in the menu); Bottom: the baseline of the
/// last line. Inferred from the 6.x Format menu picture and MathType 7 docs.
public enum VAlignment: String, Codable, CaseIterable, Sendable {
    case top, center, bottom
}

/// Matrix dialog, Row alignment: where each cell sits in its row (#164). Baseline is the
/// default (DL7 picture).
public enum RowAlignment: String, Codable, CaseIterable, Sendable {
    case top, baseline, bottom
}

/// Format > Fence Alignment… (#219), from the MathType 7 docs (DL7): `axis` (the default here):
/// the contents stay, the fence is centered on the math axis and covers them; `content`: the
/// contents stay, the fence covers just them; `centered`: the fence covers the contents, then
/// the whole template is centered on the math axis. Cmd+Shift+A goes to the next one (K7).
public enum FenceAlignment: String, Codable, CaseIterable, Sendable {
    case axis, content, centered

    public var next: FenceAlignment {
        switch self {
        case .axis: .content
        case .content: .centered
        case .centered: .axis
        }
    }
}

/// Fence Alignment for new fence templates: "pointy" fences (⟨ ⟩) and the others. The bra-ket
/// template has its own layout and no fence alignment.
public struct FenceDefaults: Equatable, Codable, Sendable {
    public var pointy: FenceAlignment
    public var other: FenceAlignment

    public init(pointy: FenceAlignment = .axis, other: FenceAlignment = .axis) {
        self.pointy = pointy
        self.other = other
    }

    /// The default for a new template of `kind` (nil: not a fence).
    public func alignment(for kind: TemplateKind) -> FenceAlignment? {
        guard let f = kind.fenceCharacters else { return nil }
        let angle: Set<Unicode.Scalar> = ["\u{27E8}", "\u{27E9}", "\u{2329}", "\u{232A}"]
        return [f.open, f.close].contains { $0.map(angle.contains) == true } ? pointy : other
    }
}

/// Matrix dialog: a partition line between two rows or two columns (#164). A click in the
/// dialog's preview cycles solid -> dashed -> dotted -> none (DL7 picture).
public enum MatrixLine: String, Codable, CaseIterable, Sendable {
    case none, solid, dashed, dotted

    /// The next style a click gives.
    public var next: MatrixLine {
        switch self {
        case .none: .solid
        case .solid: .dashed
        case .dashed: .dotted
        case .dotted: .none
        }
    }
}

extension Slot {
    /// The alignment mark (U+2060 WORD JOINER, no width, not drawn): Align At = splits its line there, and not at the
    /// relation symbol. TeX entry puts one where the `&` of `aligned` is at another place (#542). A version of the app that
    /// does not know it splits the line at the relation symbol.
    public static let alignmentMark: Unicode.Scalar = "\u{2060}"

    /// Where a line splits for Align At = (`equals`) or Align At . (`decimal`), as an item index
    /// in this slot (#164). Equals: at the alignment mark, else before the first relation symbol (=, <, ≤, ≈…) that is not
    /// inside a template, as MathType's "relation align". Decimal: before the first ".".
    /// A line without one splits at its end, so it ends at the alignment point (best guess,
    /// not verified on 6.7h). Nil for the other alignments.
    public func alignmentSplit(for a: HAlignment) -> Int? {
        switch a {
        case .equals:
            if let mark = items.firstIndex(where: { $0.char?.scalar == Self.alignmentMark }) { return mark }
            let r = resolved()
            return items.indices.first { items[$0].char != nil && r[$0].mathClass == .relation } ?? items.count
        case .decimal:
            return items.firstIndex { $0.char?.scalar == "." } ?? items.count
        default:
            return nil
        }
    }

    /// The parts of a line before and after its split point, without the alignment mark there.
    public func alignmentParts(for a: HAlignment) -> (before: Slot, after: Slot)? {
        guard let k = alignmentSplit(for: a) else { return nil }
        let isMark = a == .equals && k < items.count && items[k].char?.scalar == Self.alignmentMark
        return (Slot(items: Array(items[..<k]), size: size), Slot(items: Array(items[(isMark ? k + 1 : k)...]), size: size))
    }
}

/// The templates. Slot order follows MathType's (MTEF) order and is the Tab order.
public enum TemplateKind: Hashable, Sendable {
    /// Slots: numerator, denominator. Full size, like the parent slot.
    case fraction
    /// Slots: numerator, denominator, one size smaller (Cmd+T, Shift+F).
    case reducedFraction
    /// Slots: numerator, denominator; raised numerator, diagonal bar, lowered denominator (Cmd+/).
    case diagonalFraction
    /// Slots: numerator, denominator; a diagonal fraction one size smaller.
    case reducedDiagonalFraction
    /// Slots: numerator, denominator on the baseline with a slash between (Cmd+T, Control+/).
    case slashFraction
    /// Slot: the superscript. Attaches to the item on its left.
    case superscript
    /// Slot: the subscript. Attaches to the item on its left.
    case `subscript`
    /// Slots: subscript, superscript (MTEF order).
    case subSuperscript
    /// Slot: the superscript, before the item on its right (¹⁴C).
    case leftSuperscript
    /// Slot: the subscript, before the item on its right.
    case leftSubscript
    /// Slots: subscript, superscript (MTEF order), before the item on its right.
    case leftSubSuperscript
    /// Slot: the radicand.
    case squareRoot
    /// Slots: radicand, index (MTEF order).
    case nthRoot
    /// Slot: the dividend, under the long division sign (the divisor is typed on the left).
    case longDivision
    /// Slots: dividend, quotient (over the bar).
    case longDivisionWithQuotient
    /// Slots: bra, ket: ⟨▫|▫⟩, all three fences stretch.
    case braKet
    case parentheses, brackets, braces, absoluteValue
    /// Any other fence; nil is a missing side (one-sided fences). Slot: the content.
    case fence(open: Unicode.Scalar?, close: Unicode.Scalar?)
    /// Slots: operand, then lower limit, then upper limit (MTEF order), as `Limits` says.
    case bigOperator(BigOperator, Limits)
    /// Slot: the content.
    case bar(BarKind)
    /// Slot: the content.
    case accent(AccentKind)
    /// Slots: upper label, lower label (as `ArrowLabels` says).
    case labeledArrow(ArrowKind, ArrowLabels)
    /// Slots: the cells, row by row.
    case matrix(rows: Int, columns: Int)
    /// Slots: the lines, top first (a vertical stack; Return adds a line).
    case pile
    /// Slot: the content.
    case box(BoxSides)
    /// Slots: the base, then the under-script, then the over-script (as `ScriptPlacement`
    /// says), centered on the base (Cmd+T, Control+L; lim under a function name).
    case limit(ScriptPlacement)
    /// A generic big operator: the operator is a slot (any character, at the Symbol size),
    /// with limits. Slots: operator, then lower, then upper limit (as `OperatorLimits` says).
    /// The operand is typed after the template.
    case largeOperator(OperatorLimits)

    /// The M2 kinds, which have no parameters. Their JSON name is the case name.
    public static let simpleKinds: [TemplateKind] = [
        .fraction, .reducedFraction, .diagonalFraction, .slashFraction, .superscript, .subscript,
        .subSuperscript, .squareRoot, .nthRoot, .parentheses, .brackets, .braces, .absoluteValue,
    ]

    /// Later kinds without parameters (#69). Their JSON name is the case name too.
    public static let moreSimpleKinds: [TemplateKind] = [
        .reducedDiagonalFraction, .leftSuperscript, .leftSubscript, .leftSubSuperscript,
        .longDivision, .longDivisionWithQuotient, .braKet,
    ]

    /// The JSON name of the kind.
    public var name: String {
        switch self {
        case .fraction: "fraction"
        case .reducedFraction: "reducedFraction"
        case .diagonalFraction: "diagonalFraction"
        case .slashFraction: "slashFraction"
        case .superscript: "superscript"
        case .subscript: "subscript"
        case .subSuperscript: "subSuperscript"
        case .squareRoot: "squareRoot"
        case .nthRoot: "nthRoot"
        case .parentheses: "parentheses"
        case .brackets: "brackets"
        case .braces: "braces"
        case .absoluteValue: "absoluteValue"
        case .fence: "fence"
        case .bigOperator: "bigOperator"
        case .bar: "bar"
        case .accent: "accent"
        case .labeledArrow: "labeledArrow"
        case .matrix: "matrix"
        case .pile: "pile"
        case .box: "box"
        case .limit: "limit"
        case .reducedDiagonalFraction: "reducedDiagonalFraction"
        case .leftSuperscript: "leftSuperscript"
        case .leftSubscript: "leftSubscript"
        case .leftSubSuperscript: "leftSubSuperscript"
        case .longDivision: "longDivision"
        case .longDivisionWithQuotient: "longDivisionWithQuotient"
        case .braKet: "braKet"
        case .largeOperator: "largeOperator"
        }
    }

    /// Slots of a new template. A pile starts with 2 lines; it can have any number >= 1.
    public var slotCount: Int {
        switch self {
        case .fraction, .reducedFraction, .diagonalFraction, .slashFraction, .subSuperscript, .nthRoot: 2
        case .reducedDiagonalFraction, .leftSubSuperscript, .longDivisionWithQuotient, .braKet: 2
        case .bigOperator(_, let l): 1 + l.limitCount
        case .largeOperator(let l): 1 + l.limitCount
        case .labeledArrow(_, let l): l == .both ? 2 : 1
        case .limit(let p): p == .overUnder ? 3 : 2
        case .matrix(let r, let c): Self.matrixSlots(r, c) ?? 0
        case .pile: 2
        default: 1
        }
    }

    /// True if a template of this kind may have `n` slots.
    public func accepts(slotCount n: Int) -> Bool {
        if case .pile = self { return n >= 1 }
        if case .matrix(let r, let c) = self { return n == Self.matrixSlots(r, c) }
        return n == slotCount
    }

    /// rows x columns, or nil when either is below 1 or the product overflows (#73).
    static func matrixSlots(_ rows: Int, _ columns: Int) -> Int? {
        guard rows >= 1, columns >= 1 else { return nil }
        let (n, overflow) = rows.multipliedReportingOverflow(by: columns)
        return overflow ? nil : n
    }

    public var isScript: Bool { self == .superscript || self == .subscript || self == .subSuperscript }

    /// Scripts that attach to the item on their right.
    public var isLeftScript: Bool { self == .leftSuperscript || self == .leftSubscript || self == .leftSubSuperscript }

    public var isFence: Bool { fenceCharacters != nil }

    /// Opening and closing characters of a fence (nil for a missing side).
    public var fenceCharacters: (open: Unicode.Scalar?, close: Unicode.Scalar?)? {
        switch self {
        case .parentheses: ("(", ")")
        case .brackets: ("[", "]")
        case .braces: ("{", "}")
        case .absoluteValue: ("|", "|")
        case .fence(let o, let c): (o, c)
        default: nil
        }
    }

    /// Size role of each slot when the template sits in a slot of size `parent`.
    /// Scripts, root indexes, reduced fractions, limits and arrow labels go one
    /// size down; nothing goes below Sub-subscript (docs/reference/mathtype6-mac-ui.md section 7).
    public func slotSizes(in parent: SizeRole) -> [SizeRole] {
        let smaller = parent.smaller
        switch self {
        case .superscript, .subscript, .reducedFraction, .subSuperscript, .labeledArrow,
             .reducedDiagonalFraction, .leftSuperscript, .leftSubscript, .leftSubSuperscript:
            return Array(repeating: smaller, count: slotCount)
        case .nthRoot: return [parent, smaller]
        case .largeOperator(let l):
            return [parent.operatorSize] + Array(repeating: smaller, count: l.limitCount)
        case .bigOperator(_, let l): return [parent] + Array(repeating: smaller, count: l.limitCount)
        case .limit: return [parent] + Array(repeating: smaller, count: slotCount - 1)
        default: return Array(repeating: parent, count: slotCount)
        }
    }

    /// Size roles for `n` slots (piles have a variable count).
    public func slotSizes(in parent: SizeRole, count n: Int) -> [SizeRole] {
        let s = slotSizes(in: parent)
        return s.count == n ? s : Array(repeating: s.first ?? parent, count: n)
    }

    /// The order Left / Right walk the slots: left to right on screen, then top to bottom
    /// (#101). It differs from the slot (Tab) order where a slot is drawn left of slot 0:
    /// the index of a root, and the limits of a big operator (drawn at the operator, left of
    /// the operand). In MathType an arrow key at the end of a slot's characters moves the
    /// insertion point out of the template (MathType 5 Mac manual p.17): Right at the end of
    /// the last slot here leaves the template.
    public func arrowOrder(count: Int) -> [Int] {
        switch self {
        case .nthRoot: return [1, 0]
        case .bigOperator(_, let l) where l.limitCount > 0: return Array(1...l.limitCount) + [0]
        default: return Array(0..<count)
        }
    }

    /// The slot that Up (true) or Down (false) goes to from `slot`, if any.
    /// `count` is the template's slot count (piles).
    public func verticalNeighbor(of slot: Int, up: Bool, count: Int? = nil) -> Int? {
        switch self {
        case .fraction, .reducedFraction, .diagonalFraction, .slashFraction, .reducedDiagonalFraction:
            return up ? (slot == 1 ? 0 : nil) : (slot == 0 ? 1 : nil)
        case .subSuperscript, .nthRoot, .leftSubSuperscript, .longDivisionWithQuotient:
            return up ? (slot == 0 ? 1 : nil) : (slot == 1 ? 0 : nil)
        case .largeOperator(let l):
            // 0 operator, then lower, then upper.
            let lower: Int? = l.hasLower ? 1 : nil, upper: Int? = l.hasUpper ? (l.hasLower ? 2 : 1) : nil
            if slot == 0 { return up ? upper : lower }
            if slot == lower { return up ? 0 : nil }
            return up ? nil : 0
        case .bigOperator(_, let l):
            // 0 operand, 1 lower, 2 upper.
            let hasUpper = l.limitCount == 2, hasLower = l.limitCount >= 1
            switch (slot, up) {
            case (0, true): return hasUpper ? 2 : nil
            case (0, false): return hasLower ? 1 : nil
            case (1, true): return hasUpper ? 2 : 0
            case (2, false): return 1
            default: return nil
            }
        case .limit(let p):
            // 0 base, then under, then over.
            let under: Int? = p.hasUnder ? 1 : nil, over: Int? = p.hasOver ? (p.hasUnder ? 2 : 1) : nil
            if slot == 0 { return up ? over : under }
            if slot == under { return up ? 0 : nil }
            return up ? nil : 0
        case .labeledArrow(_, let l):
            guard l == .both else { return nil }
            return up ? (slot == 1 ? 0 : nil) : (slot == 0 ? 1 : nil)
        case .matrix(let rows, let columns):
            let r = slot / columns + (up ? -1 : 1)
            return (0..<rows).contains(r) ? r * columns + slot % columns : nil
        case .pile:
            let n = count ?? slotCount
            let k = slot + (up ? -1 : 1)
            return (0..<n).contains(k) ? k : nil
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

    /// The size of a big operator in a slot of this size: Symbol in a Full slot,
    /// Sub-symbol in smaller slots (docs/archive/phase2-plan.md, M4 decisions).
    public var operatorSize: SizeRole { self == .full ? .symbol : .subSymbol }
}

/// A template: a kind and its slots.
public struct Template: Equatable, Sendable {
    public var kind: TemplateKind
    public var slots: [Slot]
    /// Pile: one alignment for all lines. Matrix: one per column. Empty: the default.
    public var alignments: [HAlignment] = []
    /// Pile and matrix: Format > Align At Top / Center / Bottom.
    public var verticalAlignment: VAlignment = .center
    /// Matrix: one per row (Matrix dialog, Row alignment). Empty: all Baseline.
    public var rowAlignments: [RowAlignment] = []
    /// Matrix dialog: Equal column widths / Equal row heights (#164).
    public var equalColumnWidths = false
    public var equalRowHeights = false
    /// Matrix partition lines: `columnLines[i]` is between columns i and i+1, `rowLines[i]`
    /// between rows i and i+1. Empty: no lines (#164).
    public var columnLines: [MatrixLine] = []
    public var rowLines: [MatrixLine] = []
    /// Format > Color of the template's own parts: bars, fences, radical signs, lines (#164).
    /// Nil: black. The characters in its slots have their own color.
    public var color: EquationColor?
    /// Nudge (Cmd+arrows, #219): the template moves by this much. Nil: none.
    public var nudge: Nudge?
    /// Fence templates: Format > Fence Alignment… (#219). Nil: `.axis`.
    public var fenceAlignment: FenceAlignment?

    public init(kind: TemplateKind, slots: [Slot], alignments: [HAlignment] = [],
                verticalAlignment: VAlignment = .center, rowAlignments: [RowAlignment] = [],
                columnLines: [MatrixLine] = [], rowLines: [MatrixLine] = []) {
        precondition(kind.accepts(slotCount: slots.count), "\(kind) cannot have \(slots.count) slots")
        self.kind = kind
        self.slots = slots
        self.alignments = alignments
        self.verticalAlignment = verticalAlignment
        self.rowAlignments = rowAlignments
        self.columnLines = columnLines
        self.rowLines = rowLines
    }

    /// A template with empty slots, sized for a parent slot of size `parent`.
    public init(_ kind: TemplateKind, in parent: SizeRole = .full) {
        self.kind = kind
        self.slots = kind.slotSizes(in: parent).map { Slot(size: $0) }
    }

    /// A template with the given slot contents, sized for `parent`.
    public init(_ kind: TemplateKind, _ contents: [Slot], in parent: SizeRole = .full,
                alignments: [HAlignment] = [], verticalAlignment: VAlignment = .center,
                rowAlignments: [RowAlignment] = []) {
        self.init(kind: kind, slots: contents, alignments: alignments, verticalAlignment: verticalAlignment,
                  rowAlignments: rowAlignments)
        let sizes = kind.slotSizes(in: parent, count: slots.count)
        for k in slots.indices { slots[k].resize(to: sizes[k]) }
    }

    public var isAllEmpty: Bool { slots.allSatisfy(\.isEmpty) }

    /// Default line alignment of a pile. Unknown for 6.7h; MathType 7 starts piles left aligned.
    public static let defaultPileAlignment = HAlignment.left
    /// Default matrix column alignment (Matrix dialog default: Center).
    public static let defaultColumnAlignment = HAlignment.center

    /// The line after matrix column `i` (none when not set).
    public func columnLine(_ i: Int) -> MatrixLine { i < columnLines.count ? columnLines[i] : .none }
    /// The line after matrix row `i` (none when not set).
    public func rowLine(_ i: Int) -> MatrixLine { i < rowLines.count ? rowLines[i] : .none }

    /// Lines for `n` boundaries, stored as none when all are none.
    public static func normalized(_ lines: [MatrixLine], count n: Int) -> [MatrixLine] {
        let out = (0..<max(n, 0)).map { $0 < lines.count ? lines[$0] : .none }
        return out.allSatisfy { $0 == .none } ? [] : out
    }

    /// Alignment of matrix row `row` (Baseline when not set).
    public func rowAlignment(_ row: Int) -> RowAlignment {
        row < rowAlignments.count ? rowAlignments[row] : .baseline
    }

    /// Alignment of a pile's lines, or of matrix column `column`.
    public func alignment(column: Int = 0) -> HAlignment {
        switch kind {
        case .pile: return alignments.first ?? Self.defaultPileAlignment
        case .matrix:
            return column < alignments.count ? alignments[column] : Self.defaultColumnAlignment
        default: return .left
        }
    }

    var linearText: String {
        let s = slots.map { "(" + $0.linearText + ")" }
        switch kind {
        case .fraction, .diagonalFraction, .slashFraction: return s[0] + "/" + s[1]
        case .reducedFraction, .reducedDiagonalFraction: return s[0] + "//" + s[1]
        case .leftSuperscript: return "pre^" + s[0]
        case .leftSubscript: return "pre_" + s[0]
        case .leftSubSuperscript: return "pre_" + s[0] + "^" + s[1]
        case .longDivision: return "longdiv" + s[0]
        case .longDivisionWithQuotient: return "longdiv" + s[0] + "^^" + s[1]
        case .braKet: return "⟨" + slots[0].linearText + "|" + slots[1].linearText + "⟩"
        case .largeOperator(let l):
            let o = "op" + s[0]
            let lower = l.hasLower ? (l.isOverUnder ? "__" : "_") + s[1] : ""
            let upper = l.hasUpper ? (l.isOverUnder ? "^^" : "^") + s[l.hasLower ? 2 : 1] : ""
            return o + lower + upper
        case .superscript: return "^" + s[0]
        case .subscript: return "_" + s[0]
        case .subSuperscript: return "_" + s[0] + "^" + s[1]
        case .squareRoot: return "√" + s[0]
        case .nthRoot: return "root" + s[1] + s[0]
        case .parentheses, .brackets, .braces, .absoluteValue, .fence:
            let f = kind.fenceCharacters!
            return (f.open.map { String(Character($0)) } ?? "") + slots[0].linearText
                + (f.close.map { String(Character($0)) } ?? "")
        case .bigOperator(let op, let l):
            let o = String(Character(op.scalar))
            switch l {
            case .none: return o + s[0]
            case .under, .sub: return o + "_" + s[1] + s[0]
            case .underOver, .subSup: return o + "_" + s[1] + "^" + s[2] + s[0]
            }
        case .bar(let b): return b.rawValue + s[0]
        case .accent(let a): return a.rawValue + s[0]
        case .labeledArrow(let a, let l):
            switch l {
            case .upper: return a.rawValue + "^" + s[0]
            case .lower: return a.rawValue + "_" + s[0]
            case .both: return a.rawValue + "^" + s[0] + "_" + s[1]
            }
        case .matrix(let rows, let columns):
            let r = (0..<rows).map { row in
                (0..<columns).map { slots[row * columns + $0].linearText }.joined(separator: ",")
            }
            return "[" + r.joined(separator: ";") + "]"
        case .pile: return "{" + slots.map(\.linearText).joined(separator: ";") + "}"
        case .box: return "box" + s[0]
        case .limit(let p):
            switch p {
            case .over: return s[0] + "^^" + s[1]
            case .under: return s[0] + "__" + s[1]
            case .overUnder: return s[0] + "__" + s[1] + "^^" + s[2]
            }
        }
    }
}

extension Template: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, slots, open, close, `operator`, limits, bar, accent, arrow, labels, rows, columns, sides, align, scripts
        case valign, rowAlign, equalColumns, equalRows, columnLines, rowLines, color, nudge, fenceAlign
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = try c.decode(String.self, forKey: .kind)
        func scalar(_ key: CodingKeys) throws -> Unicode.Scalar? {
            guard let s = try c.decodeIfPresent(String.self, forKey: key) else { return nil }
            guard s.unicodeScalars.count == 1 else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "one scalar")
            }
            return s.unicodeScalars.first
        }
        switch name {
        case "fence": kind = .fence(open: try scalar(.open), close: try scalar(.close))
        case "bigOperator":
            kind = .bigOperator(try c.decode(BigOperator.self, forKey: .operator),
                                try c.decode(Limits.self, forKey: .limits))
        case "bar": kind = .bar(try c.decode(BarKind.self, forKey: .bar))
        case "accent": kind = .accent(try c.decode(AccentKind.self, forKey: .accent))
        case "labeledArrow":
            kind = .labeledArrow(try c.decode(ArrowKind.self, forKey: .arrow),
                                 try c.decode(ArrowLabels.self, forKey: .labels))
        case "matrix":
            let rows = try c.decode(Int.self, forKey: .rows), columns = try c.decode(Int.self, forKey: .columns)
            let sides = 1...EquationCodec.Limits.maxMatrixSide
            guard sides.contains(rows), sides.contains(columns) else {
                throw DecodingError.dataCorruptedError(forKey: .rows, in: c,
                                                       debugDescription: "matrix \(rows) x \(columns) out of range")
            }
            kind = .matrix(rows: rows, columns: columns)
        case "pile": kind = .pile
        case "box": kind = .box(BoxSides(rawValue: try c.decode(Int.self, forKey: .sides)))
        case "limit": kind = .limit(try c.decode(ScriptPlacement.self, forKey: .scripts))
        case "largeOperator": kind = .largeOperator(try c.decode(OperatorLimits.self, forKey: .limits))
        default:
            guard let k = (TemplateKind.simpleKinds + TemplateKind.moreSimpleKinds).first(where: { $0.name == name }) else {
                throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "unknown kind \(name)")
            }
            kind = k
        }
        slots = try c.decode([Slot].self, forKey: .slots)
        alignments = try c.decodeIfPresent([HAlignment].self, forKey: .align) ?? []
        verticalAlignment = try c.decodeIfPresent(VAlignment.self, forKey: .valign) ?? .center
        rowAlignments = try c.decodeIfPresent([RowAlignment].self, forKey: .rowAlign) ?? []
        equalColumnWidths = try c.decodeIfPresent(Bool.self, forKey: .equalColumns) ?? false
        equalRowHeights = try c.decodeIfPresent(Bool.self, forKey: .equalRows) ?? false
        columnLines = try c.decodeIfPresent([MatrixLine].self, forKey: .columnLines) ?? []
        rowLines = try c.decodeIfPresent([MatrixLine].self, forKey: .rowLines) ?? []
        color = try c.decodeIfPresent(EquationColor.self, forKey: .color)
        nudge = try c.decodeIfPresent(Nudge.self, forKey: .nudge)
        fenceAlignment = try c.decodeIfPresent(FenceAlignment.self, forKey: .fenceAlign)
        guard kind.accepts(slotCount: slots.count) else {
            throw DecodingError.dataCorruptedError(forKey: .slots, in: c,
                                                   debugDescription: "\(name) cannot have \(slots.count) slots")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind.name, forKey: .kind)
        switch kind {
        case .fence(let o, let cl):
            try c.encodeIfPresent(o.map { String(Character($0)) }, forKey: .open)
            try c.encodeIfPresent(cl.map { String(Character($0)) }, forKey: .close)
        case .bigOperator(let op, let l):
            try c.encode(op, forKey: .operator)
            try c.encode(l, forKey: .limits)
        case .bar(let b): try c.encode(b, forKey: .bar)
        case .accent(let a): try c.encode(a, forKey: .accent)
        case .labeledArrow(let a, let l):
            try c.encode(a, forKey: .arrow)
            try c.encode(l, forKey: .labels)
        case .matrix(let r, let cols):
            try c.encode(r, forKey: .rows)
            try c.encode(cols, forKey: .columns)
        case .box(let s): try c.encode(s.rawValue, forKey: .sides)
        case .limit(let p): try c.encode(p, forKey: .scripts)
        case .largeOperator(let l): try c.encode(l, forKey: .limits)
        default: break
        }
        try c.encode(slots, forKey: .slots)
        if !alignments.isEmpty { try c.encode(alignments, forKey: .align) }
        if verticalAlignment != .center { try c.encode(verticalAlignment, forKey: .valign) }
        if !rowAlignments.isEmpty { try c.encode(rowAlignments, forKey: .rowAlign) }
        if equalColumnWidths { try c.encode(true, forKey: .equalColumns) }
        if equalRowHeights { try c.encode(true, forKey: .equalRows) }
        if !columnLines.isEmpty { try c.encode(columnLines, forKey: .columnLines) }
        if !rowLines.isEmpty { try c.encode(rowLines, forKey: .rowLines) }
        try c.encodeIfPresent(color, forKey: .color)
        try c.encodeIfPresent(nudge, forKey: .nudge)
        try c.encodeIfPresent(fenceAlignment, forKey: .fenceAlign)
    }
}

extension TemplateKind: CaseIterable {
    /// Every kind with each parameter value, for exhaustive checks (writers, tests).
    /// Matrices and fences take any size or characters; a few samples stand for them.
    public static var allCases: [TemplateKind] {
        simpleKinds + moreSimpleKinds
            + [.fence(open: "\u{27E8}", close: "\u{27E9}"), .fence(open: "\u{230A}", close: "\u{230B}"),
               .fence(open: "{", close: nil), .fence(open: nil, close: "|")]
            + BigOperator.allCases.flatMap { op in Limits.allCases.map { TemplateKind.bigOperator(op, $0) } }
            + BarKind.allCases.map { .bar($0) }
            + AccentKind.allCases.map { .accent($0) }
            + ArrowKind.allCases.flatMap { a in ArrowLabels.allCases.map { TemplateKind.labeledArrow(a, $0) } }
            + [.matrix(rows: 2, columns: 2), .matrix(rows: 1, columns: 3), .pile]
            + [.box(.all), .box([.bottom, .left]), .box([.top, .right])]
            + ScriptPlacement.allCases.map { .limit($0) }
            + OperatorLimits.allCases.map { .largeOperator($0) }
    }
}
