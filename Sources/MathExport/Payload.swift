// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import MathCore

/// The equation data that rides inside the exported PDF (Info dict and XMP).
/// Format: `MTRV1:` + versioned JSON of the `Equation` (see `EquationCodec`).
public enum Payload {
    public static let prefix = "MTRV1:"

    public static func encode(_ equation: Equation) throws -> String {
        prefix + String(decoding: try EquationCodec.encode(equation), as: UTF8.self)
    }

    /// The payload inside text (Cut and Copy Preferences, "Include equation data", #222):
    /// `MTRV1B64:` + base64 of the JSON, safe in a LaTeX `%` line and an XML comment.
    public static let textPrefix = "MTRV1B64:"

    public static func encodeForText(_ equation: Equation) throws -> String {
        textPrefix + (try EquationCodec.encode(equation)).base64EncodedString()
    }

    /// The equation of the first `MTRV1B64:` payload in `text`, if any.
    public static func decode(embeddedIn text: String) -> Equation? {
        guard text.utf8.count <= 4 * EquationCodec.Limits.maxPayloadBytes, let r = text.range(of: textPrefix) else { return nil }
        let b64 = text[r.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" || $0 == "=" }
        guard let data = Data(base64Encoded: String(b64)) else { return nil }
        return try? EquationCodec.decode(data)
    }

    /// `text` is a payload or holds one, whether this version can read it or not.
    public static func isPayload(_ text: String) -> Bool { text.hasPrefix(prefix) || text.contains(textPrefix) }

    /// Returns nil when the string is not one of our payloads.
    public static func decode(_ string: String) -> Equation? {
        // utf8.count is cheap; it keeps a huge string from being copied before the codec rejects it (#73).
        guard string.hasPrefix(prefix), string.utf8.count <= prefix.utf8.count + EquationCodec.Limits.maxPayloadBytes else { return nil }
        return try? EquationCodec.decode(Data(string.dropFirst(prefix.count).utf8))
    }
}
