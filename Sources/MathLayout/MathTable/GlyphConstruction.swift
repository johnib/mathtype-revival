// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics

public enum GlyphOrientation: Sendable {
    /// Grows upward; parts run bottom to top.
    case vertical
    /// Grows rightward; parts run left to right.
    case horizontal
}

/// A glyph grown to a size: either one ready-made variant, or an assembly of
/// parts. All lengths are in points.
///
/// Drawing at a point `p`: each glyph's origin goes to `p` moved by `offset`
/// along the growth axis. For a variant, `p` is the glyph origin on the
/// baseline. For a vertical assembly, `p` is the bottom of the assembly (the
/// parts are designed from y = 0 up), so a layout engine places it, e.g.,
/// centered on the math axis.
public struct GlyphConstruction: Equatable, Sendable {
    public struct Placed: Equatable, Sendable {
        public var glyph: CGGlyph
        /// Offset of this glyph's origin along the growth axis.
        public var offset: Double
    }

    public var orientation: GlyphOrientation
    public var glyphs: [Placed]
    /// Size along the growth axis: the variant's advance measurement, or for an
    /// assembly, offset of the last part + its full advance.
    public var size: Double
    public var isAssembly: Bool
    /// Italics correction of the assembly (0 for a variant; use
    /// `MathFont.italicsCorrection(for:)` on the variant glyph).
    public var italicsCorrection: Double
    /// Overlap between each pair of neighboring parts (empty for a variant).
    public var overlaps: [Double]
    /// How many times each extender part was repeated (0 for a variant).
    public var extenderRepeats: Int
}

/// The spec's assembly algorithm, in design units.
/// 1. Assemble with no extenders, connections at maximum overlap.
/// 2. If loosening every connection to the minimum overlap reaches the goal,
///    loosen all connections equally just enough.
/// 3. Otherwise add one of each extender and repeat.
enum AssemblyLayout {
    struct Result: Equatable {
        var parts: [GlyphPart]
        var offsets: [Double]
        var overlaps: [Double]
        var size: Double
        var repeats: Int
    }

    /// The least overlap of two parts, in design units, when either side has a connector.
    static let seamOverlap = 10.0

    static func layout(_ assembly: GlyphAssembly, minConnectorOverlap: Int, target: Double) -> Result? {
        guard !assembly.parts.isEmpty else { return nil }
        let extenders = assembly.parts.filter(\.isExtender)
        // Enough repeats that the extenders alone exceed the target, so the loop ends.
        let minExtender = extenders.map(\.fullAdvance).min() ?? 0
        let maxRepeats = extenders.isEmpty ? 0
            : Int(min(10_000, (max(0, target) / Double(max(1, minExtender - minConnectorOverlap))).rounded(.up) + 1))

        /// The parts with `repeats` of each extender, and the largest and least overlaps.
        func assemble(_ repeats: Int) -> (seq: [GlyphPart], maxOv: [Double], minOv: [Double], largest: Double) {
            var seq: [GlyphPart] = []
            for p in assembly.parts {
                if p.isExtender { seq += Array(repeating: p, count: repeats) } else { seq.append(p) }
            }
            // A part with a zero connector (the STIX → head starts with 0) would only touch the
            // extender, and the antialiased edges leave a hairline at high zoom (#173). Overlap such a
            // connection by `seamOverlap` units: the extender's end hides under the part's start.
            let maxOv = zip(seq, seq.dropFirst()).map {
                max(Double(min($0.endConnectorLength, $1.startConnectorLength)),
                    min(seamOverlap, Double(max($0.endConnectorLength, $1.startConnectorLength))))
            }
            let minOv = maxOv.map { min(Double(minConnectorOverlap), $0) }
            return (seq, maxOv, minOv, seq.reduce(0.0) { $0 + Double($1.fullAdvance) } - minOv.reduce(0, +))
        }

        // The fewest repeats that reach the target. The size grows with each repeat, so halve the range:
        // one more at a time took 17 s for a 10,000 pt letter under a 1 pt root (#510).
        var low = assembly.parts.contains { !$0.isExtender } ? 0 : min(1, maxRepeats), high = maxRepeats
        while low < high {
            let mid = (low + high) / 2
            if assemble(mid).largest >= target { high = mid } else { low = mid + 1 }
        }
        let repeats = low
        let (seq, maxOv, minOv, largest) = assemble(repeats)
        guard !seq.isEmpty else { return nil }

        let slack = zip(maxOv, minOv).map { $0 - $1 }
        let shrink = max(0, min(slack.reduce(0, +), largest - target))
        let loosen = waterFill(slack, amount: shrink)
        let overlaps = zip(minOv, loosen).map { $0 + $1 }

        var offsets: [Double] = [0]
        for i in 1..<max(1, seq.count) {
            offsets.append(offsets[i - 1] + Double(seq[i - 1].fullAdvance) - overlaps[i - 1])
        }
        let size = offsets.last! + Double(seq.last!.fullAdvance)
        return Result(parts: seq, offsets: offsets, overlaps: overlaps, size: size, repeats: repeats)
    }

    /// Splits `amount` over connections as equally as possible, each capped by
    /// its slack. Returns the extra overlap per connection.
    static func waterFill(_ slack: [Double], amount: Double) -> [Double] {
        var out = Array(repeating: 0.0, count: slack.count)
        var remaining = amount
        var open = slack.indices.filter { slack[$0] > 0 }.sorted { slack[$0] < slack[$1] }
        var level = 0.0
        while remaining > 1e-9, let smallest = open.first {
            let step = slack[smallest] - level
            let k = Double(open.count)
            if step * k >= remaining {
                level += remaining / k
                remaining = 0
            } else {
                remaining -= step * k
                level = slack[smallest]
                open.removeFirst()
            }
        }
        for i in slack.indices { out[i] = min(slack[i], level) }
        return out
    }
}
