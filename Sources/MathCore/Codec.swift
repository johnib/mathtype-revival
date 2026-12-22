// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

/// Versioned JSON for an `Equation`.
public enum EquationCodec {
    public enum Error: Swift.Error, Equatable {
        /// The JSON was written by a newer version of the app.
        case unsupportedVersion(Int)
        /// The JSON is over one of the `Limits` (#73).
        case tooLarge(String)
    }

    /// Bounds on what `decode` accepts. Payloads come from outside the app (a pasted PDF,
    /// the Pages pasteboard, an MTRV1 string), so a hostile one must fail, not crash or hang (#73).
    public enum Limits {
        /// Bytes of JSON.
        public static let maxPayloadBytes = 1 << 20
        /// Bytes of it for the equation's own styles, sizes, spacing and function names, which the editor adds to
        /// each payload (about 1.5 KB with common font names).
        public static let maxDefinitionBytes = 16 << 10
        /// Rows and columns of a matrix (the Matrix dialog allows 32).
        public static let maxMatrixSide = 64
        /// Templates inside templates. Codable recurses per level: in a debug build on a
        /// 512 KB thread, decoding crashes near 96 levels and encoding near 54.
        public static let maxDepth = 32
        /// Items and slots in the whole equation.
        public static let maxItems = 50_000
        /// JSON objects and arrays inside each other. One template level is 5 of them
        /// (item, template, slots array, slot, items array).
        static let maxJSONDepth = 5 * maxDepth + 16
    }

    public static func encode(_ equation: Equation, pretty: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
                                          : [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(equation)
    }

    public static func decode(_ data: Data) throws -> Equation {
        guard data.count <= Limits.maxPayloadBytes else { throw Error.tooLarge("\(data.count) bytes") }
        // Checked before decoding: the decoder recurses once per level.
        guard jsonDepth(data) <= Limits.maxJSONDepth else { throw Error.tooLarge("nesting") }
        let eq = try JSONDecoder().decode(Equation.self, from: data)
        guard (1...Equation.currentFormatVersion).contains(eq.formatVersion) else {
            throw Error.unsupportedVersion(eq.formatVersion)
        }
        try checkSize(eq.root)
        return eq
    }

    /// Deepest nesting of objects and arrays, ignoring brackets inside strings.
    static func jsonDepth(_ data: Data) -> Int {
        var depth = 0, deepest = 0, inString = false, escaped = false
        for b in data {
            if inString {
                if escaped { escaped = false } else if b == UInt8(ascii: "\\") { escaped = true } else if b == UInt8(ascii: "\"") { inString = false }
                continue
            }
            switch b {
            case UInt8(ascii: "\""): inString = true
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
                deepest = max(deepest, depth)
            case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
            default: break
            }
        }
        return deepest
    }

    /// True when `decode` would take the equation back: the editor refuses edits that break
    /// a limit, so every equation it makes can be edited again (#73).
    public static func fits(_ equation: Equation) -> Bool {
        guard let count = try? checkSize(equation.root) else { return false }
        // Encoding is the only exact byte count; below this many items and slots it cannot reach the limit.
        if count > 2_000 {
            let room = Limits.maxPayloadBytes - Limits.maxDefinitionBytes
            guard let data = try? encode(Equation(root: equation.root)), data.count <= room else { return false }
        }
        return true
    }

    /// Throws when the equation is deeper than `maxDepth`, has more than `maxItems` items and
    /// slots, or has a matrix side over `maxMatrixSide`. Returns the item and slot count.
    @discardableResult
    static func checkSize(_ root: Slot) throws -> Int {
        var count = 0
        var stack: [(slot: Slot, depth: Int)] = [(root, 0)]
        while let (slot, depth) = stack.popLast() {
            count += 1 + slot.items.count
            guard count <= Limits.maxItems else { throw Error.tooLarge("over \(Limits.maxItems) items") }
            for case .template(let t) in slot.items {
                guard depth < Limits.maxDepth else { throw Error.tooLarge("over \(Limits.maxDepth) levels") }
                if case .matrix(let r, let c) = t.kind, max(r, c) > Limits.maxMatrixSide {
                    throw Error.tooLarge("matrix \(r) x \(c)")
                }
                stack += t.slots.map { ($0, depth + 1) }
            }
        }
        return count
    }
}
