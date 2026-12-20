/// MathType character styles. The font for each style lives in one table:
/// `FontTable` in MathLayout.
public enum Style: String, Codable, CaseIterable, Sendable {
    case text, function, variable, lcGreek, ucGreek, symbol, vectorMatrix, number, extraMath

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
        }
    }

    /// The name of the automatic style (a char with `style == nil`).
    public static let mathDisplayName = "Math"
}

/// MathType size roles. Point sizes come from a `SizeTable`.
public enum SizeRole: String, Codable, CaseIterable, Sendable {
    case full, sub, subSub, symbol, subSymbol

    public var displayName: String {
        switch self {
        case .full: "Full"
        case .sub: "Subscript"
        case .subSub: "Sub-Subscript"
        case .symbol: "Symbol"
        case .subSymbol: "Sub-Symbol"
        }
    }
}

/// Point sizes per role. Defaults from docs/spec.md: Full 12 pt, Subscript 58%,
/// Sub-subscript 42%, Symbol 150%, Sub-symbol 100%.
public struct SizeTable: Equatable, Sendable {
    public var fullPoints: Double
    /// Percent of `fullPoints` per role.
    public var percent: [SizeRole: Double]

    public static let defaultPercent: [SizeRole: Double] = [
        .full: 100, .sub: 58, .subSub: 42, .symbol: 150, .subSymbol: 100,
    ]

    public init(fullPoints: Double = 12, percent: [SizeRole: Double] = SizeTable.defaultPercent) {
        self.fullPoints = fullPoints
        self.percent = percent
    }

    public func points(_ role: SizeRole) -> Double {
        fullPoints * (percent[role] ?? 100) / 100
    }
}
