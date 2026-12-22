// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// Style and Size menu edits (M3).
///
/// MathType behavior (docs/reference/mathtype6-mac-ui.md sections 4 and 5):
/// a Style or Size choice applies to the selection; with no selection it sets
/// the style / size of the next typed characters. Text style lets the space
/// bar type spaces. Greek style turns typed Latin letters into Greek ones.

/// A Style menu choice.
public enum StyleChoice: Hashable, Sendable {
    /// The automatic style (`Char.style == nil`).
    case math
    /// Latin letters become Greek letters (L.C. / U.C. Greek styles).
    case greek
    /// One fixed style: text, function, variable, vectorMatrix, user1, user2.
    case style(Style)
    /// Style > Other...: a font of the user's choice, drawn as Text.
    case other(FontChoice)

    public var displayName: String {
        switch self {
        case .math: Style.mathDisplayName
        case .greek: "Greek"
        case .style(let s): s.displayName
        case .other: "Other"
        }
    }
}

/// A Size menu choice.
public enum SizeChoice: Hashable, Sendable {
    case role(SizeRole)
    /// Size > Other...: a point size.
    case other(Double)
}

/// Style and size for the next typed character.
public struct TypingAttributes: Equatable, Sendable {
    public var style: StyleChoice
    /// Nil: the slot's size.
    public var size: SizeChoice?
    /// Smaller / Larger steps.
    public var sizeSteps: Int
    /// Format > Color (#164). Nil: black. Not from the menu choice of `typingOverride`, but `pickedColor`.
    public var color: EquationColor?

    public init(style: StyleChoice = .math, size: SizeChoice? = nil, sizeSteps: Int = 0, color: EquationColor? = nil) {
        self.style = style
        self.size = size
        self.sizeSteps = sizeSteps
        self.color = color
    }
}

/// Latin letter -> Greek letter, in the Symbol font layout (Cmd+G and Greek style).
/// Source: MathType 7 keyboard shortcuts, "Greek Characters" tables. See
/// GreekKeyMap in EditorUI for the code point notes.
public enum GreekLetters {
    public static let map: [Character: Character] = [
        "a": "α", "b": "β", "c": "χ", "d": "δ", "e": "ε", "f": "\u{03D5}", "g": "γ",
        "h": "η", "i": "ι", "j": "\u{03C6}", "k": "κ", "l": "λ", "m": "μ", "n": "ν",
        "o": "ο", "p": "π", "q": "θ", "r": "ρ", "s": "σ", "t": "τ", "u": "υ",
        "v": "ϖ", "w": "ω", "x": "ξ", "y": "ψ", "z": "ζ",
        "A": "Α", "B": "Β", "C": "Χ", "D": "Δ", "E": "Ε", "F": "Φ", "G": "Γ",
        "H": "Η", "I": "Ι", "J": "ϑ", "K": "Κ", "L": "Λ", "M": "Μ", "N": "Ν",
        "O": "Ο", "P": "Π", "Q": "Θ", "R": "Ρ", "S": "Σ", "T": "Τ", "U": "Υ",
        "V": "ς", "W": "Ω", "X": "Ξ", "Y": "Ψ", "Z": "Ζ",
    ]

    /// The Greek style for a Greek letter: U.C. Greek for capitals, else L.C. Greek.
    public static func style(for greek: Unicode.Scalar) -> Style {
        (0x391...0x3A9).contains(greek.value) ? .ucGreek : .lcGreek
    }

    /// The Greek character for a typed Latin letter, with its style; nil for other characters.
    public static func greekChar(for latin: Unicode.Scalar) -> Char? {
        guard latin.isASCII, let g = map[Character(latin)], let scalar = g.unicodeScalars.first else { return nil }
        return Char(scalar, style: style(for: scalar))
    }
}

/// MathType's explicit spaces (Spaces palette; M5 p.103): Unicode space characters
/// in Text style, so the Math style does not drop them. The layout draws each one
/// with its MathType width, not the font's width.
public enum MathSpace {
    /// Zero space, no width (U+200B ZERO WIDTH SPACE). Shift+Space.
    public static let zero: Unicode.Scalar = "\u{200B}"
    /// 1-point space, 1 pt at any size (U+200A HAIR SPACE). Control+Option+Space.
    public static let onePoint: Unicode.Scalar = "\u{200A}"
    /// Thin space, 1/6 em (U+2006 SIX-PER-EM SPACE). Control+Space.
    public static let thin: Unicode.Scalar = "\u{2006}"
    /// Thick space, 1/3 em (U+2004 THREE-PER-EM SPACE). Control+Shift+Space.
    public static let thick: Unicode.Scalar = "\u{2004}"
    /// Em space, 1 em (U+2003 EM SPACE). Cmd+K, 4.
    public static let em: Unicode.Scalar = "\u{2003}"

    public static let all: [Unicode.Scalar] = [zero, onePoint, thin, thick, em]

    /// The width of a MathType space at a type size, in points; nil for other characters.
    /// An em is the type size.
    public static func width(of s: Unicode.Scalar, points: Double) -> Double? {
        switch s {
        case zero: 0
        case onePoint: 1
        case thin: points / 6
        case thick: points / 3
        case em: points
        default: nil
        }
    }

    public static func isSpace(_ s: Unicode.Scalar) -> Bool { all.contains(s) }
}

extension Char {
    /// The Style menu choice this character shows.
    public var styleChoice: StyleChoice {
        if let font { return .other(font) }
        switch style {
        case nil: return .math
        case .lcGreek?, .ucGreek?: return .greek
        case let s?: return .style(s)
        }
    }

    /// The Size menu choice this character shows (nil: the slot's size).
    public var sizeChoice: SizeChoice? {
        if let pointSize { return .other(pointSize) }
        return size.map { .role($0) }
    }

    /// This character in `choice`.
    func restyled(_ choice: StyleChoice) -> Char {
        var c = self
        c.font = nil
        switch choice {
        case .math:
            c.style = nil
        case .greek:
            if let g = GreekLetters.greekChar(for: scalar) {
                c.scalar = g.scalar
                c.style = g.style
            } else if (0x391...0x3C9).contains(scalar.value) {
                c.style = GreekLetters.style(for: scalar)
            }
        case .style(let s):
            c.style = s
        case .other(let f):
            c.style = .text
            c.font = f
        }
        return c
    }
}

/// Styles whose choice carries on to the next typed character. Greek, Symbol,
/// Number and Extra Math come from one-shots, palettes or the Math style.
private let inheritedStyles: Set<Style> = [.text, .function, .variable, .vectorMatrix, .user1, .user2]

extension EditorState {
    /// Style and size for the next typed character: the menu choice since the
    /// last move, else the style of the character left of the insertion point.
    /// MathType spaces (thin, thick, ...) are not a style context: they are Text so the
    /// Math style keeps them, and the character before them gives the style (#116).
    public var typingAttributes: TypingAttributes {
        var a = typingOverride ?? attributesOnTheLeft
        a.color = pickedColor ?? colorAround
        return a
    }

    /// The color for new text when the user picked none: of the item on the left, else of the template that
    /// the slot belongs to (#504).
    private var colorAround: EquationColor? {
        switch itemOnTheLeft {
        case .char(let c): c.color
        case .template(let t): t.color
        case nil: equation.template(holding: cursor.path)?.color
        }
    }

    private var itemOnTheLeft: Item? {
        currentSlot.items[..<cursor.index].last { !($0.char.map { MathSpace.isSpace($0.scalar) } ?? false) }
    }

    private var attributesOnTheLeft: TypingAttributes {
        guard let left = itemOnTheLeft?.char else { return TypingAttributes() }
        var a = TypingAttributes(size: left.sizeChoice, sizeSteps: left.sizeSteps)
        if left.font != nil {
            a.style = left.styleChoice
        } else if let s = left.style, inheritedStyles.contains(s) {
            a.style = .style(s)
        }
        return a
    }

    /// A typed character with the typing style and size.
    func typed(_ s: Unicode.Scalar) -> Char {
        let a = typingAttributes
        var c = Char(s).restyled(a.style)
        // Math style: a typed hyphen is a minus sign (#82). Text and other styles keep "-".
        if c.style == nil, c.scalar == "-" { c.scalar = AutoStyle.minus }
        // The ' key types a prime there (#602), which is the same in each of these styles.
        if a.style.typesPrimes, c.scalar == "'" || Char.primes.contains(c.scalar) {
            if c.scalar == "'" { c.scalar = Char.primes[0] }
            c.style = nil
        }
        switch a.size {
        case .role(let r)?: c.size = r
        case .other(let p)?: c.pointSize = p
        case nil: break
        }
        c.sizeSteps = a.sizeSteps
        c.color = a.color
        return c
    }

    /// A character that comes ready with its style (Greek, a palette symbol, a one-shot letter): new text too, so
    /// it gets the typing color and size, if it has none of its own (#504).
    func inTypingColorAndSize(_ c: Char) -> Char {
        let a = typingAttributes
        var c = c
        if c.color == nil { c.color = a.color }
        guard c.size == nil, c.pointSize == nil, c.sizeSteps == 0 else { return c }
        switch a.size {
        case .role(let r)?: c.size = r
        case .other(let p)?: c.pointSize = p
        case nil: break
        }
        c.sizeSteps = a.sizeSteps
        return c
    }

    // MARK: Format > Color

    /// Format > Color (#164): colors the selection (every character, and every template's own
    /// parts, nested ones too), or the next typed characters. Black is stored as no color.
    @discardableResult
    public mutating func applyColor(_ color: EquationColor?) -> Bool {
        let c = color == .black ? nil : color
        guard let r = selection else {
            pickedColor = .some(c)
            return true
        }
        return edit { eq, cursor, _ in
            eq.modifySlot(at: cursor.path) { slot in
                let part = Slot(items: Array(slot.items[r]), size: slot.size).colored(c)
                slot.items.replaceSubrange(r, with: part.items)
            }
            return true
        }
    }

    /// The colors at the insertion point (nil: black): every color in the selection (characters
    /// and templates), else the color of the next typed character. One element: one color.
    public var currentColors: Set<EquationColor?> {
        guard let r = selection else { return [typingAttributes.color] }
        var colors = Set<EquationColor?>()
        func walk(_ items: ArraySlice<Item>) {
            for item in items {
                switch item {
                case .char(let ch): colors.insert(ch.color)
                case .template(let t):
                    colors.insert(t.color)
                    for s in t.slots { walk(s.items[...]) }
                }
            }
        }
        walk(currentSlot.items[r])
        return colors
    }

    // MARK: Style and Size menus

    /// Style menu: restyles the selection, or sets the style of the next typed characters.
    @discardableResult
    public mutating func applyStyle(_ choice: StyleChoice) -> Bool {
        guard let r = selection else {
            var a = typingAttributes
            a.style = choice
            typingOverride = a
            return true
        }
        return editSelection(r) { $0.restyled(choice) }
    }

    /// Size menu: resizes the selection, or sets the size of the next typed characters.
    /// A size role also resizes templates in the selection: their slots follow the template rules, and
    /// the characters in them get the size of their slot.
    @discardableResult
    public mutating func applySize(_ choice: SizeChoice) -> Bool {
        guard let r = selection else {
            var a = typingAttributes
            a.size = choice
            a.sizeSteps = 0
            typingOverride = a
            return true
        }
        return edit { eq, c, _ in
            eq.modifySlot(at: c.path) { slot in
                for i in r {
                    switch slot.items[i] {
                    case .char(var ch):
                        ch.sizeSteps = 0
                        switch choice {
                        case .role(let role): ch.size = role; ch.pointSize = nil
                        case .other(let p): ch.pointSize = p
                        }
                        slot.items[i] = .char(ch)
                    case .template(var t):
                        switch choice {
                        case .role(let role):
                            // A pile can have any number of lines (#106).
                            let sizes = t.kind.slotSizes(in: role, count: t.slots.count)
                            // The size of the slot counts again, and not an own size of a character in it (#563).
                            for k in t.slots.indices {
                                t.slots[k].resize(to: sizes[k])
                                t.slots[k] = t.slots[k].mapChars { var x = $0; x.size = nil; x.pointSize = nil; x.sizeSteps = 0; return x }
                            }
                        case .other(let p):
                            t.slots = t.slots.map { $0.mapChars { var x = $0; x.pointSize = p; x.sizeSteps = 0; return x } }
                        }
                        slot.items[i] = .template(t)
                    }
                }
            }
            return true
        }
    }

    /// Size > Smaller (-1) / Larger (+1): one increment on the selection (all
    /// characters, also inside templates), or on the next typed characters.
    @discardableResult
    public mutating func stepSize(by delta: Int) -> Bool {
        guard let r = selection else {
            var a = typingAttributes
            a.sizeSteps = Self.step(a.sizeSteps, by: delta)
            typingOverride = a
            return true
        }
        return editSelection(r) { var c = $0; c.sizeSteps = Self.step(c.sizeSteps, by: delta); return c }
    }

    private static func step(_ steps: Int, by delta: Int) -> Int { (steps + delta).clamped(to: SizeTable.stepRange) }

    /// Size > Reset Smaller/Larger.
    @discardableResult
    public mutating func resetSizeSteps() -> Bool {
        guard let r = selection else {
            var a = typingAttributes
            a.sizeSteps = 0
            typingOverride = a
            return true
        }
        return editSelection(r) { var c = $0; c.sizeSteps = 0; return c }
    }

    /// Inserts items (a tabbed-bar expression) at the insertion point, in place of
    /// the selection, sized for the current slot. The insertion point ends after them. `inTypingColor`: they are new
    /// text, so those with no color of their own get the typing color (#504, #540).
    @discardableResult
    public mutating func insert(items: [Item], inTypingColor: Bool = false) -> Bool {
        guard !items.isEmpty else { return false }
        var items = inTypingColor ? Slot(items: items).inTypingColor(typingAttributes.color).items : items
        // New text has the primes that typing gives (#604), and with the Text or a User style on, apostrophes.
        let typesPrimes = typingAttributes.style.typesPrimes
        if inTypingColor, !typesPrimes { items = items.map(Self.withApostropheOfText) }
        let sel = selection
        return edit { eq, c, anchor in
            var piece = Slot(items: items)
            piece.resize(to: eq.slot(at: c.path)?.size ?? .full)
            var at = c.index
            eq.modifySlot(at: c.path) { slot in
                if let sel {
                    slot.items.removeSubrange(sel)
                    at = sel.lowerBound
                }
                slot.items.insert(contentsOf: piece.items, at: at)
                c.index = at + piece.items.count
                guard inTypingColor, typesPrimes else { return }
                // The first one can go on the letter before the new text.
                let end = c.index, start = max(at - 1, 0), whole = slot.withCurlyPrimes()
                guard let new = Slot(items: Array(whole.items[start..<end])).withPrimesAsMarks()?.slot.items else { return }
                slot.items.replaceSubrange(start..<end, with: new)
                c.index = start + new.count
            }
            anchor = nil
            return true
        }
    }

    /// A ' or a curly one with no style of its own, in the Text style.
    private static func withApostropheOfText(_ item: Item) -> Item {
        guard case .char(var c) = item, c.style == nil, c.scalar == "'" || Char.curlyPrimes[c.scalar] != nil else { return item }
        c.style = .text
        return .char(c)
    }

    /// Changes every character in the selected items (nested ones too) as one undo step.
    private mutating func editSelection(_ r: Range<Int>, _ change: @escaping (Char) -> Char) -> Bool {
        edit { eq, c, _ in
            eq.modifySlot(at: c.path) { slot in
                var part = Slot(items: Array(slot.items[r]), size: slot.size).mapChars(change)
                part.size = slot.size
                slot.items.replaceSubrange(r, with: part.items)
            }
            return true
        }
    }
}

extension Slot {
    /// This slot with no nudges, nested ones too (Reset Nudge, #219).
    public func withoutNudges() -> Slot {
        var s = self
        s.items = items.map { item in
            switch item {
            case .char(var c): c.nudge = nil; return .char(c)
            case .template(var t):
                t.nudge = nil
                t.slots = t.slots.map { $0.withoutNudges() }
                return .template(t)
            }
        }
        return s
    }

    /// This slot with every character and every template (nested ones too) in `color`.
    public func colored(_ color: EquationColor?) -> Slot {
        var s = self
        s.items = items.map { item in
            switch item {
            case .char(var c): c.color = color; return .char(c)
            case .template(var t):
                t.color = color
                t.slots = t.slots.map { $0.colored(color) }
                return .template(t)
            }
        }
        return s
    }

    /// This slot as new text in the typing color `color`: each item with a color of its own, from TeX, keeps it (#540).
    /// In a template with a color no color is black. Black is stored as no color.
    func inTypingColor(_ color: EquationColor?) -> Slot {
        func result(_ own: EquationColor?) -> EquationColor? { own == nil ? color : own == .black ? nil : own }
        var s = self
        s.items = items.map { item in
            switch item {
            case .char(var c): c.color = result(c.color); return .char(c)
            case .template(var t):
                let inner = t.color == nil ? color : nil
                t.color = result(t.color)
                t.slots = t.slots.map { $0.inTypingColor(inner) }
                return .template(t)
            }
        }
        return s
    }

    /// This slot with `change` applied to every character, also inside templates.
    public func mapChars(_ change: (Char) -> Char) -> Slot {
        var s = self
        s.items = items.map { item in
            switch item {
            case .char(let c): return .char(change(c))
            case .template(var t):
                t.slots = t.slots.map { $0.mapChars(change) }
                return .template(t)
            }
        }
        return s
    }
}

extension EditCommand {
    /// Commands that move the insertion point to another place; they end a
    /// typing style set from the menus.
    var movesInsertionPoint: Bool {
        switch self {
        case .moveLeft, .moveRight, .moveHome, .moveEnd, .moveUp, .moveDown,
             .nextSlot, .previousSlot, .selectLeft, .selectRight, .selectUp, .selectDown, .selectHome, .selectEnd,
             .selectSlot, .skipLeft, .skipRight, .moveWordLeft, .moveWordRight, .selectWordLeft, .selectWordRight: true
        default: false
        }
    }
}
