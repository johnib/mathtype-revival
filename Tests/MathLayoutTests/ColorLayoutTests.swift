// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Testing
import MathCore
@testable import MathLayout

// #164: Format > Color reaches the layout and the drawing.

private let red = EquationColor(red: 255, green: 0, blue: 0)
private let engine = LinearLayout()

@Test(.timeLimit(.minutes(1))) func coloredCharacterAndItsMarksGetTheColor() {
    let r = engine.layout(Slot(items: [.char(Char("x", embellishments: [.dot], color: red)), .char(Char("y"))]))
    #expect(r.runs.map(\.color) == [red, nil])
    #expect(!r.glyphs.isEmpty && r.glyphs.allSatisfy { $0.color == red }, "the dot over x")
}

@Test(.timeLimit(.minutes(1))) func coloredTemplateColorsItsOwnParts() {
    var t = Template(.fraction, [Slot(items: [.char(Char("a", color: red))]), Slot(text: "b")])
    t.color = red
    let r = engine.layout(Slot(items: [.template(t)]))
    #expect(r.rules.count == 1 && r.rules[0].color == red, "the fraction bar")
    #expect(r.runs.map(\.color) == [red, nil], "the characters keep their own colors")
    var slash = Template(.slashFraction, [Slot(text: "a"), Slot(text: "b")])
    slash.color = red
    let s = engine.layout(Slot(items: [.template(slash)]))
    #expect(s.runs.filter { $0.color == red }.count == 1, "the slash")
    let plain = engine.layout(Slot(items: [.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))]))
    #expect(plain.rules[0].color == nil)
}

/// The drawing uses the color: a red x has red pixels, a black one none.
@Test(.timeLimit(.minutes(1))) func rendererDrawsTheColor() throws {
    func redPixels(_ c: EquationColor?) throws -> Int {
        let layout = engine.layout(Slot(items: [.char(Char("x", size: .symbol, color: c))]))
        let w = 40, h = 40
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        Renderer.draw(layout, in: ctx, at: CGPoint(x: 5, y: 10))
        let data = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        var n = 0
        for i in 0..<(w * h) where data[i * 4] > 200 && data[i * 4 + 1] < 80 && data[i * 4 + 2] < 80 { n += 1 }
        return n
    }
    #expect(try redPixels(red) > 10)
    #expect(try redPixels(nil) == 0)
}
