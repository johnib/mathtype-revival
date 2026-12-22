// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MathLayout

// Renders stretched glyphs and checks the ink has no horizontal gap rows
// (a broken joint in a vertical assembly shows up as an empty pixel row).
// Writes math-stretchy.png to $MATH_RENDER_DIR (or the temp dir) for a look.

private let characters: [Character] = ["(", "[", "{", "√", "∫", "∑"]
private let factors: [Double] = [1, 2, 4, 8]
private let pointSize = 24.0
private let pixelsPerPoint = 2.0

private func bitmap(width: Int, height: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.scaleBy(x: pixelsPerPoint, y: pixelsPerPoint)
    return ctx
}

/// Rows (or columns) between the first and last inked one that have no ink.
private func emptyInkRows(_ ctx: CGContext, columns: Bool = false) -> [Int] {
    let w = ctx.width, h = ctx.height, bpr = ctx.bytesPerRow
    let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
    let lines = columns ? w : h, across = columns ? h : w
    var inked = [Bool](repeating: false, count: lines)
    for line in 0..<lines {
        for a in 0..<across {
            let (x, row) = columns ? (line, a) : (a, line)
            if p[row * bpr + x * 4] < 128 { inked[line] = true; break }
        }
    }
    guard let first = inked.firstIndex(of: true), let last = inked.lastIndex(of: true) else { return [-1] }
    return (first...last).filter { !inked[$0] }
}

private func requestedHeight(_ f: MathFont, _ g: CGGlyph, _ k: Double) -> Double {
    let base = f.table.verticalConstructions[g]?.variants.first?.advance ?? 1000
    return k * Double(base) * f.scale
}

@Test(.timeLimit(.minutes(1))) func stretchedGlyphsHaveNoGaps() throws {
    let f = try MathFont(size: pointSize)
    for ch in characters {
        let g = try #require(f.glyph(for: ch))
        for k in factors + [12, 20] {
            let c = f.verticalVariant(for: g, minHeight: requestedHeight(f, g, k))
            let b = f.bounds(of: c)
            let ctx = bitmap(width: Int((b.width + 4) * pixelsPerPoint), height: Int((b.height + 4) * pixelsPerPoint))
            f.draw(c, at: CGPoint(x: 2 - b.minX, y: 2 - b.minY), in: ctx)
            let gaps = emptyInkRows(ctx)
            #expect(gaps.isEmpty, "\(ch) at \(k)x: empty ink rows \(gaps.prefix(10))")
        }
    }
}

@Test(.timeLimit(.minutes(1))) func stretchedHorizontalGlyphsHaveNoGaps() throws {
    let f = try MathFont(size: pointSize)
    // The arrows join a bar to a head whose start connector is 0 (butt joint).
    for ch: Character in ["→", "↔", "↦", "⏞", "⏟"] {
        let g = try #require(f.glyph(for: ch))
        for width in [30.0, 80, 200, 500] {
            let c = f.horizontalVariant(for: g, minWidth: width)
            let b = f.bounds(of: c)
            let ctx = bitmap(width: Int((b.width + 4) * pixelsPerPoint), height: Int((b.height + 4) * pixelsPerPoint))
            f.draw(c, at: CGPoint(x: 2 - b.minX, y: 2 - b.minY), in: ctx)
            let gaps = emptyInkRows(ctx, columns: true)
            #expect(gaps.isEmpty, "\(ch) at \(width) pt: empty ink columns \(gaps.prefix(10))")
        }
    }
}

@Test(.timeLimit(.minutes(1))) func renderStretchyGlyphSheet() throws {
    let f = try MathFont(size: pointSize)
    let cellW = 70.0
    let tallest = factors.max()! * 1.0 * pointSize * 1.2
    let cellH = tallest + 20
    let ctx = bitmap(width: Int(cellW * Double(factors.count * characters.count) * pixelsPerPoint / 2 + 40),
                     height: Int(cellH * 2 * pixelsPerPoint))
    // Two rows of three glyphs, each with its four sizes.
    for (i, ch) in characters.enumerated() {
        let g = try #require(f.glyph(for: ch))
        let originY = (i < 3 ? cellH : 0) + 10
        for (j, k) in factors.enumerated() {
            let x = 10 + Double((i % 3) * factors.count + j) * cellW
            let want = requestedHeight(f, g, k)
            let c = f.verticalVariant(for: g, minHeight: want)
            let b = f.bounds(of: c)
            // Pale bar: the requested height, next to the glyph.
            ctx.setFillColor(CGColor(red: 0.6, green: 0.8, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: x, y: originY, width: 3, height: want))
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            f.draw(c, at: CGPoint(x: x + 8 - b.minX, y: originY - b.minY), in: ctx)
        }
    }
    let dir = ProcessInfo.processInfo.environment["MATH_RENDER_DIR"] ?? NSTemporaryDirectory()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("math-stretchy.png")
    let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(dest, try #require(ctx.makeImage()), nil)
    #expect(CGImageDestinationFinalize(dest))
}

@Test(.timeLimit(.minutes(1))) func renderHorizontalStretchySheet() throws {
    let f = try MathFont(size: pointSize)
    let chars: [Character] = ["→", "↔", "⏞", "⏟"]
    let widths = [30.0, 80, 200]
    let ctx = bitmap(width: Int(560 * pixelsPerPoint), height: Int(Double(chars.count) * 45 * pixelsPerPoint))
    for (i, ch) in chars.enumerated() {
        let g = try #require(f.glyph(for: ch))
        var x = 10.0
        let y = Double(chars.count - 1 - i) * 45 + 15
        for w in widths {
            let c = f.horizontalVariant(for: g, minWidth: w)
            ctx.setFillColor(CGColor(red: 0.6, green: 0.8, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: x, y: y - 6, width: w, height: 3))
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            f.draw(c, at: CGPoint(x: x, y: y), in: ctx)
            x += w + 20
        }
    }
    let dir = ProcessInfo.processInfo.environment["MATH_RENDER_DIR"] ?? NSTemporaryDirectory()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("math-stretchy-horizontal.png")
    let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(dest, try #require(ctx.makeImage()), nil)
    #expect(CGImageDestinationFinalize(dest))
}

/// Issue #33: a text position left in the text matrix (by CTLineDraw) must not move the glyph.
@Test(.timeLimit(.minutes(1))) func drawIgnoresTextPositionLeftByEarlierText() throws {
    let f = try MathFont(size: pointSize)
    let g = try #require(f.glyph(for: "("))
    let c = f.verticalVariant(for: g, minHeight: 0)
    let b = f.bounds(of: c)
    let ctx = bitmap(width: Int((b.width + 4) * pixelsPerPoint), height: Int((b.height + 4) * pixelsPerPoint))
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: 500, y: 500) // what CTLineDraw leaves behind
    f.draw(c, at: CGPoint(x: 2 - b.minX, y: 2 - b.minY), in: ctx)
    #expect(emptyInkRows(ctx) != [-1], "no ink: the glyph was drawn off the bitmap")
    #expect(ctx.textPosition == CGPoint(x: 500, y: 500), "the caller's text matrix is restored")
}
