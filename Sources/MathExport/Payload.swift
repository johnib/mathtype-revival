import Foundation
import MathCore

/// The equation data that rides inside the exported PDF (Info dict and XMP).
/// Format: `MTRV1:` + versioned JSON of the `Equation` (see `EquationCodec`).
public enum Payload {
    public static let prefix = "MTRV1:"

    public static func encode(_ equation: Equation) throws -> String {
        prefix + String(decoding: try EquationCodec.encode(equation), as: UTF8.self)
    }

    /// Returns nil when the string is not one of our payloads.
    public static func decode(_ string: String) -> Equation? {
        guard string.hasPrefix(prefix) else { return nil }
        return try? EquationCodec.decode(Data(string.dropFirst(prefix.count).utf8))
    }
}
