// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Testing
import MathCore
@testable import MathLayout

// #220: View > Show All (explicit spaces) and View > Show Nesting (gray slot backgrounds),
// drawn in the editor only.

private let engine = LinearLayout()

/// Pixels that are gray (not white, not black-ish ink, R = G = B).
private func render(_ slot: Slot, showSpaces: Bool = false, showNesting: Bool = false) throws -> (gray: Int, w: Int) {
    let layout = engine.layout(slot)
    let w = 200, h = 80, scale = 4.0
    let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.scaleBy(x: scale, y: scale)
    Renderer.draw(layout, in: ctx, at: CGPoint(x: 2, y: 6), showSpaces: showSpaces, showNesting: showNesting)
    let d = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
    var gray = 0
    for i in 0..<(w * h) {
        let r = Int(d[i * 4]), g = Int(d[i * 4 + 1]), b = Int(d[i * 4 + 2])
        if r == g, g == b, r > 120, r < 245 { gray += 1 }
    }
    return (gray, w)
}

@Test(.timeLimit(.minutes(1))) func explicitSpacesAreMarkedInTheLayout() {
    let r = engine.layout(Slot(items: [.char(Char("a")), .char(Char(MathSpace.thick, style: .text)), .char(Char("b"))]))
    #expect(r.runs.map(\.isExplicitSpace) == [false, true, false])
}

@Test(.timeLimit(.minutes(1))) func showAllDrawsTheSpacesInGray() throws {
    let s = Slot(items: [.char(Char("a")), .char(Char(MathSpace.em, style: .text)), .char(Char("b"))])
    let plain = try render(s), shown = try render(s, showSpaces: true)
    #expect(shown.gray > plain.gray + 10, "\(plain.gray) -> \(shown.gray)")
    // Nothing to show without a space.
    let none = Slot(text: "ab")
    #expect(try render(none, showSpaces: true).gray == render(none).gray)
}

@Test(.timeLimit(.minutes(1))) func showNestingGivesSlotsAGrayBackground() throws {
    let s = Slot(items: [.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))])
    let plain = try render(s), nested = try render(s, showNesting: true)
    #expect(nested.gray > plain.gray + 100, "\(plain.gray) -> \(nested.gray)")
}
