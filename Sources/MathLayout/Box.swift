// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// The size of a laid-out box, in points. The baseline is at y = 0;
/// `ascent` goes up from it and `descent` goes down from it (both >= 0).
public struct Box: Equatable, Sendable {
    public var width: Double
    public var ascent: Double
    public var descent: Double

    public init(width: Double, ascent: Double, descent: Double) {
        self.width = width
        self.ascent = ascent
        self.descent = descent
    }

    public var height: Double { ascent + descent }

    /// Places `other` to the right of this box on the same baseline.
    public func appending(_ other: Box) -> Box {
        Box(width: width + other.width,
            ascent: max(ascent, other.ascent),
            descent: max(descent, other.descent))
    }
}
