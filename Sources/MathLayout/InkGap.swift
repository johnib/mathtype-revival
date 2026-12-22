// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Foundation

/// The free space between the ink of two neighbors (#562). The ink of a slanted letter leaves its box: the hook of an
/// italic f goes over what follows, and its tail under what is before it. The boxes say nothing about this, and a box
/// around the ink says too much: a d leans over a fraction bar and does not touch it. So this looks at the outlines.
extension Piece {
    /// How far `next`, drawn `dx` to the right of this, must go to the right to be `gap` away from the ink of this.
    func distance(to next: Piece, at dx: Double, gap: Double) -> Double {
        guard gap > 0, !ink.isNull, !next.ink.isNull, Double(ink.maxX) + gap > Double(next.ink.minX) + dx else { return 0 }
        // The right end of this in each band of the height. A band is a quarter of the gap high.
        let bands = 4, height = gap / Double(bands)
        var ends: [Int: Double] = [:]
        func band(_ y: CGFloat) -> Int { Int((Double(y) / height).rounded(.down)) }
        for r in outline(step: height, where: { Double($0.maxX) + gap > Double(next.ink.minX) + dx }) {
            for b in band(r.minY)...band(r.maxY) { ends[b] = max(ends[b] ?? -.infinity, Double(r.maxX)) }
        }
        // The space to ink that is `k` bands higher or lower: the gap is a distance, in each direction.
        let space = (0...bands).map { k in (gap * gap - pow(Double(max(k - 1, 0)) * height, 2)).squareRoot() }
        var out = 0.0
        for r in next.outline(step: height, where: { Double($0.minX) + dx < Double(ink.maxX) + gap }) {
            let low = band(r.minY), high = band(r.maxY)
            for b in (low - bands)...(high + bands) {
                if let end = ends[b] { out = max(out, end + space[max(low - b, b - high, 0)] - Double(r.minX) - dx) }
            }
        }
        return out
    }

    /// How far the ink reaches to the left and to the right for a line along its top or its bottom (#571). `slant`: the ink
    /// of a slanted letter goes to that line along the slant, so a line over it does not begin over the letter before.
    func extent(atTop: Bool, slant: Double) -> ClosedRange<Double> {
        let y0 = atTop ? ink.maxY : ink.minY
        var low = Double.infinity, high = -Double.infinity
        for r in outline(step: max(Double(ink.height) / 24, 0.01), where: { _ in true }) {
            low = min(low, Double(r.minX) + slant * Double(y0 - (atTop ? r.maxY : r.minY)))
            high = max(high, Double(r.maxX) + slant * Double(y0 - (atTop ? r.minY : r.maxY)))
        }
        guard low < high else { return Double(ink.minX)...Double(ink.maxX) }
        low = max(low, Double(ink.minX))
        return low...max(low, min(high, Double(ink.maxX)))
    }

    /// Small boxes along the outlines, where `isNear` says, not larger than `step` on a slant.
    private func outline(step: Double, where isNear: (CGRect) -> Bool) -> [CGRect] {
        var out: [CGRect] = []

        func add(_ a: CGPoint, _ b: CGPoint, grow: Double = 0) {
            func box(_ p: CGPoint, _ q: CGPoint) -> CGRect {
                CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(q.x - p.x), height: abs(q.y - p.y)).insetBy(dx: -grow, dy: -grow)
            }
            let whole = box(a, b)
            guard isNear(whole) else { return }
            // The box of a long slanted line is much larger than the line.
            let n = max(1, min(64, Int((Double(min(abs(b.x - a.x), abs(b.y - a.y))) / step).rounded(.up))))
            if n == 1 { out.append(whole); return }
            func at(_ i: Int) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * CGFloat(i) / CGFloat(n), y: a.y + (b.y - a.y) * CGFloat(i) / CGFloat(n)) }
            for k in 0..<n { out.append(box(at(k), at(k + 1))) }
        }

        func add(_ glyph: CGGlyph, _ font: CTFont, at origin: CGPoint) {
            var move = CGAffineTransform(translationX: origin.x, y: origin.y)
            guard let path = CTFontCreatePathForGlyph(font, glyph, &move) else { return }
            var start = CGPoint.zero, pen = CGPoint.zero
            path.applyWithBlock { element in
                let p = element.pointee.points
                switch element.pointee.type {
                case .moveToPoint: start = p[0]; pen = p[0]
                case .addLineToPoint: add(pen, p[0]); pen = p[0]
                case .addQuadCurveToPoint:
                    let a = pen, b = p[0], c = p[1]
                    for k in 1...8 {
                        let t = CGFloat(k) / 8, u = 1 - t
                        let next = CGPoint(x: u * u * a.x + 2 * u * t * b.x + t * t * c.x, y: u * u * a.y + 2 * u * t * b.y + t * t * c.y)
                        add(pen, next)
                        pen = next
                    }
                case .addCurveToPoint:
                    let a = pen, b = p[0], c = p[1], d = p[2]
                    for i in 1...8 {
                        let t = CGFloat(i) / 8, u = 1 - t, k = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                        let next = CGPoint(x: k.0 * a.x + k.1 * b.x + k.2 * c.x + k.3 * d.x, y: k.0 * a.y + k.1 * b.y + k.2 * c.y + k.3 * d.y)
                        add(pen, next)
                        pen = next
                    }
                case .closeSubpath: add(pen, start); pen = start
                @unknown default: break
                }
            }
        }

        for run in runs {
            let box = CTLineGetBoundsWithOptions(run.line, .useGlyphPathBounds).offsetBy(dx: run.x, dy: run.y)
            guard !box.isEmpty, isNear(box) else { continue }
            for part in CTLineGetGlyphRuns(run.line) as! [CTRun] {
                let n = CTRunGetGlyphCount(part)
                var glyphs = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
                CTRunGetGlyphs(part, CFRange(), &glyphs)
                CTRunGetPositions(part, CFRange(), &at)
                let font = (CTRunGetAttributes(part) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
                for i in 0..<n { add(glyphs[i], font, at: CGPoint(x: at[i].x + run.x, y: at[i].y + run.y)) }
            }
        }
        for g in glyphs where isNear(g.bounds) {
            let parts = g.construction.glyphs
            // A sign with more parts is a tall bar: its box is its shape.
            if parts.count == 1 { add(parts[0].glyph, g.font.ctFont, at: g.origin) } else { out.append(g.bounds) }
        }
        out += rules.map(\.rect).filter(isNear)
        for s in strokes { add(s.from, s.to, grow: s.width / 2) }
        return out
    }
}
