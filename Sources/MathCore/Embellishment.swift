// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// A mark on one character, from the Embellishments palette
/// (docs/reference/mathtype6-mac-ui.md section 2, symbol palette 3).
public enum Embellishment: String, Codable, CaseIterable, Sendable {
    case prime, doublePrime, triplePrime, backPrime
    case not, strikeThrough, crossOut, slashUp, slashDown
    case dot, dot2, dot3, dot4, underDot, underDot2, underDot3, underDot4
    case overBar, tilde, arcFrown, arcSmile, hat
    case underBar, underTilde, underArcFrown, underArcSmile
    case rightArrow, leftArrow, doubleArrow, rightHarpoon, leftHarpoon
    case underRightArrow, underLeftArrow, underDoubleArrow, underRightHarpoon, underLeftHarpoon

    public enum Placement: Sendable { case after, before, over, under, strike }

    public var placement: Placement {
        switch self {
        case .prime, .doublePrime, .triplePrime: .after
        case .backPrime: .before
        case .not, .strikeThrough, .crossOut, .slashUp, .slashDown: .strike
        case .underDot, .underDot2, .underDot3, .underDot4, .underBar, .underTilde, .underArcFrown,
             .underArcSmile, .underRightArrow, .underLeftArrow, .underDoubleArrow, .underRightHarpoon,
             .underLeftHarpoon: .under
        default: .over
        }
    }

    /// The math font character drawn for the mark (nil for strikes, which are lines).
    /// Marks over and under are placed by their ink, so a combining or a spacing form works.
    public var scalar: Unicode.Scalar? {
        switch self {
        case .prime: "\u{2032}"
        case .doublePrime: "\u{2033}"
        case .triplePrime: "\u{2034}"
        case .backPrime: "\u{2035}"
        case .not, .strikeThrough, .crossOut, .slashUp, .slashDown: nil
        case .dot, .underDot: "\u{0307}"
        case .dot2, .underDot2: "\u{0308}"
        case .dot3, .underDot3: "\u{20DB}"
        case .dot4, .underDot4: "\u{20DC}"
        case .overBar, .underBar: "\u{0305}"
        case .tilde, .underTilde: "\u{0303}"
        case .arcFrown, .underArcFrown: "\u{0311}"
        case .arcSmile, .underArcSmile: "\u{0306}"
        case .hat: "\u{0302}"
        case .rightArrow, .underRightArrow: "\u{20D7}"
        case .leftArrow, .underLeftArrow: "\u{20D6}"
        case .doubleArrow, .underDoubleArrow: "\u{20E1}"
        case .rightHarpoon, .underRightHarpoon: "\u{20D1}"
        case .leftHarpoon, .underLeftHarpoon: "\u{20D0}"
        }
    }

    /// Bars and arrows stretch to the character's width.
    public var stretches: Bool {
        switch self {
        case .overBar, .underBar, .rightArrow, .leftArrow, .doubleArrow, .rightHarpoon, .leftHarpoon,
             .underRightArrow, .underLeftArrow, .underDoubleArrow, .underRightHarpoon, .underLeftHarpoon: true
        default: false
        }
    }

    var linearSuffix: String {
        switch self {
        case .prime: "′"
        case .doublePrime: "″"
        case .triplePrime: "‴"
        default: "{" + rawValue + "}"
        }
    }
}

// MARK: Marks in text (#585)

extension Embellishment {
    /// The mark that a combining character of Unicode is, as in x and U+0304; nil when there is none for it.
    public init?(combining s: Unicode.Scalar) {
        switch s {
        case "\u{0304}", "\u{0305}": self = .overBar // macron, overline
        case "\u{0302}": self = .hat
        case "\u{0303}": self = .tilde
        case "\u{0306}": self = .arcSmile
        case "\u{0311}": self = .arcFrown
        case "\u{0307}": self = .dot
        case "\u{0308}": self = .dot2
        case "\u{20DB}": self = .dot3
        case "\u{20DC}": self = .dot4
        case "\u{20D7}": self = .rightArrow
        case "\u{20D6}": self = .leftArrow
        case "\u{20E1}": self = .doubleArrow
        case "\u{20D1}": self = .rightHarpoon
        case "\u{20D0}": self = .leftHarpoon
        case "\u{0331}", "\u{0332}": self = .underBar // macron below, low line
        case "\u{0330}": self = .underTilde
        case "\u{032E}": self = .underArcSmile
        case "\u{032F}": self = .underArcFrown
        case "\u{0323}": self = .underDot
        case "\u{0324}": self = .underDot2
        case "\u{20E8}": self = .underDot3
        case "\u{20EF}": self = .underRightArrow
        case "\u{20EE}": self = .underLeftArrow
        case "\u{034D}": self = .underDoubleArrow
        case "\u{20EC}": self = .underRightHarpoon
        case "\u{20ED}": self = .underLeftHarpoon
        case "\u{0338}": self = .not // long solidus: no composed sign, as in ≠, came with it
        case "\u{0336}": self = .strikeThrough // long stroke
        case "\u{20E5}": self = .slashDown // reverse solidus
        default: return nil
        }
    }
}

extension Slot {
    /// This slot, with each combining character that follows its letter as a mark on the letter. A combining character
    /// that is no mark of the palette stays an item, and so does one with no letter before it.
    public func withMarksOnLetters() -> Slot {
        var s = self
        s.items = []
        var letter: Int?
        for item in items {
            switch item {
            case .template(var t):
                t.slots = t.slots.map { $0.withMarksOnLetters() }
                s.items.append(.template(t))
                letter = nil
            case .char(let c):
                if let letter, let mark = Embellishment(combining: c.scalar), case .char(var base) = s.items[letter] {
                    base.embellishments.append(mark)
                    s.items[letter] = .char(base)
                    continue
                }
                s.items.append(item)
                switch c.scalar.properties.generalCategory {
                case .nonspacingMark, .enclosingMark, .spacingMark: break // the next mark is on the same letter
                case .control, .format, .spaceSeparator, .lineSeparator, .paragraphSeparator: letter = nil
                default: letter = s.items.count - 1
                }
            }
        }
        return s
    }
}
