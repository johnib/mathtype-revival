import Foundation
import MathCore

/// The equation data that rides inside the exported PDF (Info dict and XMP).
/// Format: `MTRV1:` + JSON of the `Equation`.
public enum Payload {
    public static let prefix = "MTRV1:"

    public static func encode(_ equation: Equation) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(equation)
        return prefix + String(decoding: json, as: UTF8.self)
    }

    /// Returns nil when the string is not one of our payloads.
    public static func decode(_ string: String) -> Equation? {
        guard string.hasPrefix(prefix) else { return nil }
        let json = Data(string.dropFirst(prefix.count).utf8)
        return try? JSONDecoder().decode(Equation.self, from: json)
    }
}
