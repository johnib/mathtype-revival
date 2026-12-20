/// An equation document. M0 holds only the format version; the slot tree comes in M1.
public struct Equation: Codable, Equatable, Sendable {
    /// Version of the JSON format. Bump it when the encoding changes.
    public static let currentFormatVersion = 1

    public var formatVersion: Int

    public init(formatVersion: Int = Equation.currentFormatVersion) {
        self.formatVersion = formatVersion
    }
}
