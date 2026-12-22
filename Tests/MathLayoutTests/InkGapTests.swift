// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import CoreText
import Testing
import MathCore
@testable import MathLayout

// #562: the prime of f′ went into the hook of the f, and an f touched a root, a bar or a box after it and a fraction
// or a subscript before it. These tests draw both parts and measure the free space between them, row by row.

private let engine = LinearLayout()

private func t(_ kind: TemplateKind, _ slots: String...) -> Item { .template(Template(kind, slots.map { Slot(text: $0) })) }
private func letters(_ s: String, _ marks: Embellishment...) -> [Item] {
    s.unicodeScalars.map { .char(Char($0, embellishments: marks)) }
}

/// The least horizontal space, in points, between the ink of the parts of `row` that `isLeft` takes and the other
/// parts. Below 0: they run into each other. Rows of pixels with only one of the two do not count.
private func space(in row: RowLayout, scale: Double = 20, isLeft: (EquationColor?) -> Bool) -> Double {
    let margin = 10.0, w = Int((row.width + 2 * margin) * scale), h = Int((row.ascent + row.descent + 2 * margin) * scale)
    func columns(_ take: (EquationColor?) -> Bool) -> [(first: Int, last: Int)?] {
        var part = row
        part.runs = row.runs.filter { take($0.color) }
        part.rules = row.rules.filter { take($0.color) }
        part.glyphs = row.glyphs.filter { take($0.color) }
        part.strokes = row.strokes.filter { take($0.color) }
        for i in part.runs.indices { part.runs[i].color = nil }
        for i in part.rules.indices { part.rules[i].color = nil }
        for i in part.glyphs.indices { part.glyphs[i].color = nil }
        for i in part.strokes.indices { part.strokes[i].color = nil }
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes { raw in
            let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            c.scaleBy(x: scale, y: scale)
            Renderer.draw(part, in: c, at: CGPoint(x: margin, y: row.descent + margin), color: CGColor(gray: 1, alpha: 1))
        }
        return (0..<h).map { y in
            let line = pixels[(y * w)..<((y + 1) * w)]
            guard let a = line.firstIndex(where: { $0 > 100 }), let b = line.lastIndex(where: { $0 > 100 }) else { return nil }
            return (a - y * w, b - y * w)
        }
    }
    let left = columns(isLeft), right = columns { !isLeft($0) }
    return zip(left, right).compactMap { l, r in l.flatMap { l in r.map { Double($0.first - l.last - 1) / scale } } }.min() ?? .infinity
}

private let red = EquationColor(red: 255, green: 0, blue: 0)

/// The space between `left` and `right`, side by side in a slot.
private func space(_ left: [Item], _ right: [Item], _ engine: LinearLayout = engine) -> Double {
    space(in: engine.layout(Slot(items: Slot(items: left).colored(red).items + right))) { $0 == red }
}

private let templates: [Item] = [
    t(.squareRoot, "x"), t(.nthRoot, "x", "3"), t(.bar(.over), "x"), t(.box(.all), "x"), t(.fraction, "d", "dx"),
    t(.fraction, "dy", "dx"), t(.accent(.overRightArrow), "AB"), t(.matrix(rows: 2, columns: 2), "a", "b", "c", "d"),
    t(.labeledArrow(.right, .upper), "a"), t(.bigOperator(.sum, .underOver), "x", "i=1", "n"),
]

@Test(.timeLimit(.minutes(1)), arguments: [Embellishment.prime, .doublePrime, .triplePrime])
func aPrimeStaysClearOfTheHookOfItsLetter(_ mark: Embellishment) {
    for s in "fdgTVYWKNθλζξσ" {
        var row = engine.layout(Slot(items: letters(String(s), mark)))
        row.runs[0].color = red
        let gap = space(in: row) { $0 == red }
        #expect(gap > 0.35 && gap < 3, "\(s): \(gap)")
        // The prime is in the width of the letter, so what follows stays clear of it.
        #expect(Double(row.inkBounds.maxX) <= row.width, "\(s)")
    }
}

@Test(.timeLimit(.minutes(1))) func anItalicLetterStaysClearOfATemplateAfterIt() {
    for template in templates {
        #expect(space(letters("f"), [template]) > 0.35, "f before \(template)")
        for s in "djlTVYβθλ" { #expect(space(letters(String(s)), [template]) > 0.15, "\(s) before \(template)") }
    }
    // Also with a mark on it.
    #expect(space(letters("f", .hat), [t(.squareRoot, "x")]) > 0.35)
}

@Test(.timeLimit(.minutes(1))) func theTailOfALetterStaysClearOfATemplateBeforeIt() {
    let x = letters("x")
    for template in [[t(.fraction, "1", "2")], [t(.fraction, "d", "dx")], x + [t(.subscript, "i")], x + [t(.subscript, "j")],
                     x + [t(.subSuperscript, "i", "2")], [t(.leftSubSuperscript, "6", "14")], [t(.squareRoot, "x")]] {
        for s in "fjp" { #expect(space(template, letters(String(s))) > 0.35, "\(s) after \(template)") }
    }
    // The tail goes under a superscript, as before.
    let square = engine.layout(Slot(items: x + [t(.superscript, "2")] + letters("f")))
    #expect(square.runs[1].x == square.caretX[2])
}

@Test(.timeLimit(.minutes(1))) func aBoxIsAsWideAsTheInkInIt() {
    for s in ["f", "fg", "j", "V", "x", "gf"] {
        let r = engine.layout(Slot(items: [t(.box(.all), s)]))
        let line = engine.spacing.boxStrokeThickness * 12 / 100, gap = engine.spacing.boxGap * 12 / 100
        let ink = r.runs.map { CTLineGetBoundsWithOptions($0.line, .useGlyphPathBounds).offsetBy(dx: $0.x, dy: 0) }.reduce(CGRect.null) { $0.union($1) }
        #expect(Double(ink.minX) >= line + gap - 1e-6 && Double(ink.maxX) <= r.width - line - gap + 1e-6, "\(s): \(ink) in \(r.width)")
    }
}

/// The insertion point between the f and the root is after the space, and not in the hook.
@Test(.timeLimit(.minutes(1))) func theInsertionPointIsAfterTheHook() {
    let r = engine.layout(Slot(items: letters("f") + [t(.squareRoot, "x")]))
    #expect(abs(r.caretX[1] - Double(r.glyphs[0].bounds.minX)) < 1e-9 && r.caretX[1] > r.runs[0].advance + 0.8)
}

/// Only a letter that is near what is next to it moves by more than a hair (0.3 pt at 12 pt).
@Test(.timeLimit(.minutes(1))) func otherLettersStayWhereTheyAre() {
    var before = engine
    before.spacing.inkGap = 0
    func check(_ left: [Item], _ right: [Item], _ name: String) {
        let items = Slot(items: left + right)
        let moved = engine.layout(items).width - before.layout(items).width
        guard moved > 0.3 else { return }
        let space = space(left, right, before)
        #expect(space < 0.9 && moved < max(0.8, 0.6 - space), "\(name) moved by \(moved), the space was \(space)")
    }
    for s in "abcdeghijklmnopqrstuvwxzABCDEFGHIJKLMNOPQRSTUVWXZ123" {
        let c = letters(String(s))
        for template in templates { check(c, [template], "\(s) before \(template.template!.kind)") }
        for template in templates.prefix(6) where s != "p" { check([template], c, "\(s) after \(template.template!.kind)") }
        let fraction = Slot(items: c + [t(.fraction, "a", "b")] + c)
        #expect(engine.layout(fraction).width - before.layout(fraction).width < 0.1, "\(s) next to a fraction")
    }
}

// MARK: The bars of two letters (#571)

/// The free space between the bars of `left` and `right`, side by side.
private func spaceBetweenBars(_ left: [Item], _ right: [Item]) -> Double {
    var row = engine.layout(Slot(items: Slot(items: left).colored(red).items + right))
    row.runs = []
    return space(in: row, scale: 10) { $0 == red }
}

/// M and N, each with a bar, looked like one bar, which is the bar of the product.
@Test(.timeLimit(.minutes(1)), arguments: [(Embellishment.overBar, BarKind.over), (.underBar, .under)])
func theBarsOfTwoLettersDoNotRunTogether(_ mark: Embellishment, _ kind: BarKind) {
    let all = "MNATVYxyfjilθλφ12".map(String.init)
    for a in all {
        for b in all {
            let gap = spaceBetweenBars(letters(a, mark), letters(b, mark))
            #expect(gap > 0.35 && gap < 6 || gap == .infinity, "\(a)\(b): \(gap)") // infinity: at different heights
        }
    }
    #expect(spaceBetweenBars(letters("M", mark), letters("N", mark)) < 1.5)
    // The bar templates, and one of each.
    #expect(spaceBetweenBars([t(.bar(kind), "M")], [t(.bar(kind), "N")]) > 0.35)
    #expect(spaceBetweenBars(letters("f", mark), [t(.bar(kind), "N")]) > 0.35)
}

/// A bar is over its letter: not wider than the ink, and not much shorter.
@Test(.timeLimit(.minutes(1))) func aBarIsAsWideAsItsLetter() throws {
    for s in "MNATVxfgilθλ12" {
        for mark in [Embellishment.overBar, .underBar] {
            let r = engine.layout(Slot(items: letters(String(s), mark)))
            let letter = CTLineGetBoundsWithOptions(r.runs[0].line, .useGlyphPathBounds)
            let bar = try #require(r.rules.first).rect
            #expect(bar.width <= letter.width + 1e-6 && Double(bar.width) > 0.55 * Double(letter.width), "\(mark) of \(s): \(bar) over \(letter)")
            #expect(bar.minX > letter.minX - 1 && bar.maxX < letter.maxX + 1, "\(mark) of \(s): \(bar) over \(letter)")
        }
    }
    // It has the color of its letter.
    #expect(engine.layout(Slot(items: Slot(items: letters("x", .overBar)).colored(red).items)).rules.map(\.color) == [red])
}

/// Letters whose bars are not near stay where they are.
@Test(.timeLimit(.minutes(1))) func aBarDoesNotMoveTheNextLetter() {
    let bar = engine.layout(Slot(items: letters("M", .overBar) + letters("N"))), plain = engine.layout(Slot(items: letters("MN")))
    #expect(bar.runs.map(\.x) == plain.runs.map(\.x) && bar.width == plain.width)
    #expect(engine.layout(Slot(items: letters("MN", .overBar))).width == plain.width)
}

/// The space is 0.48 pt at 12 pt. A pixel of the picture is 0.1 pt, and one on each side can be lost.
private let leastOfArrows = 0.25

/// #586: the arrows and harpoons over or under two letters do not look like one long arrow.
@Test(.timeLimit(.minutes(1)), arguments: Embellishment.allCases.filter { $0.stretches && $0 != .overBar && $0 != .underBar })
func theArrowsOfTwoLettersDoNotRunTogether(_ mark: Embellishment) {
    let all = "XYMNvxifθλ".map(String.init)
    for a in all {
        for b in all {
            let gap = spaceBetweenBars(letters(a, mark), letters(b, mark))
            #expect(gap > leastOfArrows, "\(mark) \(a)\(b): \(gap)") // infinity: at different heights
        }
    }
    // An arrow next to a bar.
    #expect(spaceBetweenBars(letters("f", mark), letters("f", mark.placement == .over ? .overBar : .underBar)) > leastOfArrows)
    // About as long as a letter that is not narrow.
    for s in all.dropLast(4) {
        let r = engine.layout(Slot(items: letters(s, mark)))
        #expect(Double(r.glyphs[0].bounds.width) < 1.35 * Double(runWidth(r)), "\(mark) on \(s)")
    }
}

/// The same for the arrow templates.
@Test(.timeLimit(.minutes(1)), arguments: [AccentKind.overRightArrow, .overDoubleArrow, .underLeftArrow, .overRightHarpoon])
func theArrowTemplatesDoNotRunTogether(_ kind: AccentKind) {
    for (a, b) in [("X", "Y"), ("i", "j"), ("AB", "CD"), ("f", "f")] {
        #expect(spaceBetweenBars([t(.accent(kind), a)], [t(.accent(kind), b)]) > leastOfArrows, "\(kind) \(a) \(b)")
    }
}

private func runWidth(_ r: RowLayout) -> CGFloat { CTLineGetBoundsWithOptions(r.runs[0].line, .useGlyphPathBounds).width }

// MARK: Bra-ket (#587)

/// ⟨f|f⟩: each f touched its bracket and the bar.
@Test(.timeLimit(.minutes(1))) func theLettersOfABraKetStayClearOfItsSigns() {
    for (bra, ket) in [("f", "f"), ("j", "j"), ("θ", "λ"), ("V", "Y"), ("a", "b"), ("gf", "fg")] {
        let template = Template(.braKet, [Slot(items: letters(bra)).colored(red), Slot(items: letters(ket)).colored(red)])
        let r = engine.layout(Slot(items: [.template(template)]))
        let signs = r.glyphs.map(\.bounds).sorted { $0.minX < $1.minX }
        for run in r.runs {
            let ink = CTLineGetBoundsWithOptions(run.line, .useGlyphPathBounds).offsetBy(dx: run.x, dy: 0)
            let left = signs.last { $0.midX < ink.midX }!, right = signs.first { $0.midX > ink.midX }!
            let gap = engine.spacing.fenceGap * 12 / 100
            #expect(Double(ink.minX - left.maxX) >= gap - 1e-6 && Double(right.minX - ink.maxX) >= gap - 1e-6, "⟨\(bra)|\(ket)⟩")
        }
    }
    // Letters that stay in their box add only their width.
    func width(_ a: String, _ b: String) -> Double { engine.layout(Slot(items: [t(.braKet, a, b)])).width }
    let letter = { (s: String) in engine.layout(Slot(items: letters(s))).width }
    #expect(abs(width("n", "m") - width("n", "n") - letter("m") + letter("n")) < 1e-9)
}
