// SPDX-License-Identifier: LicenseRef-MITNC-1.0
/// One ready-made size variant of a glyph (MathGlyphVariantRecord).
public struct GlyphVariant: Equatable, Sendable {
    public var glyph: UInt16
    /// Advance in the direction of growth, in design units.
    public var advance: Int
}

/// One part of a glyph assembly (GlyphPart record). Lengths in design units.
public struct GlyphPart: Equatable, Sendable {
    public var glyph: UInt16
    public var startConnectorLength: Int
    public var endConnectorLength: Int
    public var fullAdvance: Int
    /// EXTENDER_FLAG (0x0001): the part can be skipped or repeated.
    public var isExtender: Bool
}

/// GlyphAssembly table. Parts run bottom to top (vertical) or left to right
/// (horizontal).
public struct GlyphAssembly: Equatable, Sendable {
    public var italicsCorrection: Int
    public var parts: [GlyphPart]
}

/// MathGlyphConstruction table for one glyph.
public struct MathGlyphConstruction: Equatable, Sendable {
    public var assembly: GlyphAssembly?
    public var variants: [GlyphVariant]
}

/// MathKern table: kern values per height range, design units.
public struct MathKern: Equatable, Sendable {
    /// Sorted from lowest to highest.
    public var correctionHeights: [Int]
    /// `correctionHeights.count + 1` values.
    public var kernValues: [Int]

    /// Kern at `height` (design units), per the spec lookup rule.
    public func kern(atHeight height: Int) -> Int {
        // Index of the first correction height greater than `height`.
        var i = 0
        while i < correctionHeights.count, height >= correctionHeights[i] { i += 1 }
        return kernValues[i]
    }
}

/// MathKernInfoRecord: one optional MathKern per corner.
public struct MathKernInfo: Equatable, Sendable {
    public var topRight: MathKern?
    public var topLeft: MathKern?
    public var bottomRight: MathKern?
    public var bottomLeft: MathKern?
}

/// A parsed OpenType MATH table, all values in design units.
/// Spec: https://learn.microsoft.com/en-us/typography/opentype/spec/math
public struct MathTable: Sendable {
    /// The 56 MathConstants values in spec order (design units / percent).
    public let rawConstants: [Int]
    public let italicsCorrection: [UInt16: Int]
    public let topAccentAttachment: [UInt16: Int]
    public let extendedShapes: Set<UInt16>
    public let kernInfo: [UInt16: MathKernInfo]
    public let minConnectorOverlap: Int
    public let verticalConstructions: [UInt16: MathGlyphConstruction]
    public let horizontalConstructions: [UInt16: MathGlyphConstruction]

    /// Constants in design units (scale 1).
    public var constants: MathConstants { MathConstants(raw: rawConstants, scale: 1) }

    public init(data bytes: [UInt8]) throws {
        let r = BinaryReader(bytes: bytes)
        let major = try r.u16(0)
        guard major == 1 else { throw MathTableError.malformed("major version \(major)") }
        guard let constantsAt = try r.offset(4, from: 0),
              let glyphInfoAt = try r.offset(6, from: 0),
              let variantsAt = try r.offset(8, from: 0)
        else { throw MathTableError.malformed("NULL subtable offset in header") }

        rawConstants = try MathConstants.readRaw(r, at: constantsAt)

        // MathGlyphInfo
        if let at = try r.offset(glyphInfoAt, from: glyphInfoAt) {
            italicsCorrection = try Self.valuesByCoverage(r, at: at)
        } else { italicsCorrection = [:] }
        if let at = try r.offset(glyphInfoAt + 2, from: glyphInfoAt) {
            topAccentAttachment = try Self.valuesByCoverage(r, at: at)
        } else { topAccentAttachment = [:] }
        if let at = try r.offset(glyphInfoAt + 4, from: glyphInfoAt) {
            extendedShapes = Set(try r.coverage(at).keys)
        } else { extendedShapes = [] }
        if let at = try r.offset(glyphInfoAt + 6, from: glyphInfoAt) {
            kernInfo = try Self.kernInfo(r, at: at)
        } else { kernInfo = [:] }

        // MathVariants
        minConnectorOverlap = Int(try r.u16(variantsAt))
        let vertCount = Int(try r.u16(variantsAt + 6))
        let horizCount = Int(try r.u16(variantsAt + 8))
        let vertOffsets = variantsAt + 10
        let horizOffsets = vertOffsets + 2 * vertCount
        verticalConstructions = try Self.constructions(
            r, coverageAt: try r.offset(variantsAt + 2, from: variantsAt),
            count: vertCount, offsetsAt: vertOffsets, base: variantsAt)
        horizontalConstructions = try Self.constructions(
            r, coverageAt: try r.offset(variantsAt + 4, from: variantsAt),
            count: horizCount, offsetsAt: horizOffsets, base: variantsAt)
    }

    /// {Offset16 coverage, uint16 count, MathValueRecord[count]} — the shape of
    /// MathItalicsCorrectionInfo and MathTopAccentAttachment.
    private static func valuesByCoverage(_ r: BinaryReader, at: Int) throws -> [UInt16: Int] {
        guard let coverageAt = try r.offset(at, from: at) else { return [:] }
        let count = Int(try r.u16(at + 2))
        var out: [UInt16: Int] = [:]
        for (glyph, index) in try r.coverage(coverageAt) where index < count {
            out[glyph] = Int(try r.mathValue(at + 4 + 4 * index))
        }
        return out
    }

    private static func kernInfo(_ r: BinaryReader, at: Int) throws -> [UInt16: MathKernInfo] {
        guard let coverageAt = try r.offset(at, from: at) else { return [:] }
        let count = Int(try r.u16(at + 2))
        // Kern offsets in a MathKernInfoRecord are from the start of MathKernInfo.
        func kern(_ field: Int) throws -> MathKern? {
            guard let k = try r.offset(field, from: at) else { return nil }
            let n = Int(try r.u16(k))
            let heights = try (0..<n).map { Int(try r.mathValue(k + 2 + 4 * $0)) }
            let values = try (0...n).map { Int(try r.mathValue(k + 2 + 4 * (n + $0))) }
            return MathKern(correctionHeights: heights, kernValues: values)
        }
        var out: [UInt16: MathKernInfo] = [:]
        for (glyph, index) in try r.coverage(coverageAt) where index < count {
            let rec = at + 4 + 8 * index
            out[glyph] = MathKernInfo(topRight: try kern(rec), topLeft: try kern(rec + 2),
                                      bottomRight: try kern(rec + 4), bottomLeft: try kern(rec + 6))
        }
        return out
    }

    private static func constructions(_ r: BinaryReader, coverageAt: Int?, count: Int,
                                      offsetsAt: Int, base: Int) throws -> [UInt16: MathGlyphConstruction] {
        guard let coverageAt else { return [:] }
        var out: [UInt16: MathGlyphConstruction] = [:]
        for (glyph, index) in try r.coverage(coverageAt) where index < count {
            guard let c = try r.offset(offsetsAt + 2 * index, from: base) else { continue }
            var assembly: GlyphAssembly?
            if let a = try r.offset(c, from: c) {
                let partCount = Int(try r.u16(a + 4))
                let parts = try (0..<partCount).map { i -> GlyphPart in
                    let p = a + 6 + 10 * i
                    return GlyphPart(glyph: try r.u16(p),
                                     startConnectorLength: Int(try r.u16(p + 2)),
                                     endConnectorLength: Int(try r.u16(p + 4)),
                                     fullAdvance: Int(try r.u16(p + 6)),
                                     isExtender: try r.u16(p + 8) & 1 != 0)
                }
                assembly = GlyphAssembly(italicsCorrection: Int(try r.mathValue(a)), parts: parts)
            }
            let variantCount = Int(try r.u16(c + 2))
            let variants = try (0..<variantCount).map { i in
                GlyphVariant(glyph: try r.u16(c + 4 + 4 * i), advance: Int(try r.u16(c + 6 + 4 * i)))
            }
            out[glyph] = MathGlyphConstruction(assembly: assembly, variants: variants)
        }
        return out
    }
}
