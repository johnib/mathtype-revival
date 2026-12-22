// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// MathType character styles. The font for each style lives in one table:
/// `FontTable` in MathLayout.
public enum Style: String, Codable, CaseIterable, Sendable {
    case text, function, variable, lcGreek, ucGreek, symbol, vectorMatrix, number, extraMath
    /// User styles from Define Styles (Mac default fonts: Courier, Times).
    case user1, user2

    /// The name the Style menu and the status bar show.
    public var displayName: String {
        switch self {
        case .text: "Text"
        case .function: "Function"
        case .variable: "Variable"
        case .lcGreek: "L.C. Greek"
        case .ucGreek: "U.C. Greek"
        case .symbol: "Symbol"
        case .vectorMatrix: "Vector-Matrix"
        case .number: "Number"
        case .extraMath: "Extra Math"
        case .user1: "User 1"
        case .user2: "User 2"
        }
    }

    /// The name of the automatic style (a char with `style == nil`).
    public static let mathDisplayName = "Math"
}

/// MathType size roles. Point sizes come from a `SizeTable`.
public enum SizeRole: String, Codable, CaseIterable, Sendable {
    case full, sub, subSub, symbol, subSymbol
    /// User sizes from Define Sizes.
    case user1, user2

    public var displayName: String {
        switch self {
        case .full: "Full"
        case .sub: "Subscript"
        case .subSub: "Sub-Subscript"
        case .symbol: "Symbol"
        case .subSymbol: "Sub-Symbol"
        case .user1: "User 1"
        case .user2: "User 2"
        }
    }
}

/// Point sizes per role. Defaults from docs/spec.md: Full 12 pt, Subscript 58%,
/// Sub-subscript 42%, Symbol 150%, Sub-symbol 100%; Define Sizes: User 1 75%,
/// User 2 150%, Smaller/Larger increment 1 pt (docs/reference/mathtype6-mac-ui.md section 6).
public struct SizeTable: Equatable, Codable, Sendable {
    public var fullPoints: Double
    /// Percent of `fullPoints` per role.
    public var percent: [SizeRole: Double]
    /// Points that Size > Smaller / Larger take off or add.
    public var increment: Double = 1

    public static let defaultPercent: [SizeRole: Double] = [
        .full: 100, .sub: 58, .subSub: 42, .symbol: 150, .subSymbol: 100, .user1: 75, .user2: 150,
    ]

    /// Smallest size Smaller can reach, and the largest one of Larger and of any size: 1000 % of 1000 pt.
    public static let minimumPoints = 1.0
    public static let maximumPoints = 10_000.0
    /// Smaller / Larger steps that a character can have.
    public static let stepRange = -10_000...10_000

    public init(fullPoints: Double = 12, percent: [SizeRole: Double] = SizeTable.defaultPercent,
                increment: Double = 1) {
        self.fullPoints = fullPoints
        self.percent = percent
        self.increment = increment
    }

    public func points(_ role: SizeRole) -> Double {
        min(Self.maximumPoints, fullPoints * (percent[role] ?? 100) / 100)
    }

    /// Point size of a character in a slot of size `slot`: its own role, or an
    /// Other size, plus its Smaller / Larger steps.
    public func points(for char: Char, in slot: SizeRole) -> Double {
        let base = char.pointSize ?? points(char.size ?? slot)
        return min(Self.maximumPoints, max(Self.minimumPoints, base + Double(char.sizeSteps) * increment))
    }
}
