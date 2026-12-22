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
