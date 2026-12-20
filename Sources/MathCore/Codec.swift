import Foundation

/// Versioned JSON for an `Equation`.
public enum EquationCodec {
    public enum Error: Swift.Error, Equatable {
        /// The JSON was written by a newer version of the app.
        case unsupportedVersion(Int)
    }

    public static func encode(_ equation: Equation, pretty: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
                                          : [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(equation)
    }

    public static func decode(_ data: Data) throws -> Equation {
        let eq = try JSONDecoder().decode(Equation.self, from: data)
        guard (1...Equation.currentFormatVersion).contains(eq.formatVersion) else {
            throw Error.unsupportedVersion(eq.formatVersion)
        }
        return eq
    }
}
