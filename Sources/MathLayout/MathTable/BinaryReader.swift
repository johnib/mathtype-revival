// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// Errors from reading the OpenType MATH table.
public enum MathTableError: Error, Equatable, CustomStringConvertible {
    /// The font file is not at the expected path.
    case fontNotFound(path: String)
    /// The font has no MATH table.
    case noMathTable
    /// The MATH table is shorter than its offsets say, or has a bad version.
    case malformed(String)

    public var description: String {
        switch self {
        case .fontNotFound(let path): "Math font not found at \(path)"
        case .noMathTable: "The font has no OpenType MATH table"
        case .malformed(let why): "Malformed MATH table: \(why)"
        }
    }
}

/// Big-endian reads with bounds checks over a table's bytes.
struct BinaryReader {
    let bytes: [UInt8]

    func u16(_ at: Int) throws -> UInt16 {
        guard at >= 0, at + 2 <= bytes.count else {
            throw MathTableError.malformed("read of 2 bytes at \(at) past end \(bytes.count)")
        }
        return UInt16(bytes[at]) << 8 | UInt16(bytes[at + 1])
    }

    func i16(_ at: Int) throws -> Int16 { Int16(bitPattern: try u16(at)) }

    /// Reads an Offset16 relative to `base`. Returns nil for a NULL offset.
    func offset(_ at: Int, from base: Int) throws -> Int? {
        let o = try u16(at)
        return o == 0 ? nil : base + Int(o)
    }

    /// A MathValueRecord is {FWORD value, Offset16 deviceOffset}. Device
    /// corrections are ignored: we lay out resolution-independent (PDF).
    func mathValue(_ at: Int) throws -> Int16 { try i16(at) }

    /// Parses a Coverage table (format 1 or 2) into glyph -> coverage index.
    func coverage(_ at: Int) throws -> [UInt16: Int] {
        var map: [UInt16: Int] = [:]
        switch try u16(at) {
        case 1:
            let count = Int(try u16(at + 2))
            for i in 0..<count { map[try u16(at + 4 + 2 * i)] = i }
        case 2:
            let count = Int(try u16(at + 2))
            for r in 0..<count {
                let rec = at + 4 + 6 * r
                let start = try u16(rec), end = try u16(rec + 2)
                let startIndex = Int(try u16(rec + 4))
                guard start <= end else { throw MathTableError.malformed("coverage range \(start)>\(end)") }
                for g in start...end { map[g] = startIndex + Int(g - start) }
            }
        case let f:
            throw MathTableError.malformed("coverage format \(f) at \(at)")
        }
        return map
    }
}
