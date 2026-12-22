// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Foundation
import Testing
import MathCore
@testable import MathLayout

// #512: right-to-left text is laid out as a line: the order of the letters on the screen, the insertion
// points and the hit test.

/// The fonts are looked up one time and on one thread (#108).
private let engine: LinearLayout = {
    FontTable.warmUp()
    return LinearLayout()
}()
private func close(_ a: Double, _ b: Double, _ tol: Double = 0.01) -> Bool { abs(a - b) <= tol }

private func text(_ s: String, _ change: (inout Char) -> Void = { _ in }) -> [Item] {
    s.unicodeScalars.map { u in
        var c = Char(u, style: .text)
        change(&c)
        return .char(c)
    }
}
private func math(_ s: String) -> [Item] { s.unicodeScalars.map { .char(Char($0)) } }
private func layout(_ items: [Item]) -> RowLayout { engine.layout(Slot(items: items)) }

/// Every drawn glyph: its x, its shape (font and glyph number) and the x where the next one goes.
private struct Drawn { var x: Double; var end: Double; var glyph: CGGlyph; var font: String }

private func drawn(_ r: RowLayout) -> [Drawn] {
    r.runs.flatMap { run in
        (CTLineGetGlyphRuns(run.line) as! [CTRun]).flatMap { part -> [Drawn] in
            let n = CTRunGetGlyphCount(part)
            var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n)
            var a = [CGSize](repeating: .zero, count: n)
            CTRunGetGlyphs(part, CFRange(), &g)
            CTRunGetPositions(part, CFRange(), &p)
            CTRunGetAdvances(part, CFRange(), &a)
            let font = (CTRunGetAttributes(part) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            return (0..<n).map {
                Drawn(x: run.x + Double(p[$0].x), end: run.x + Double(p[$0].x + a[$0].width), glyph: g[$0],
                      font: CTFontCopyPostScriptName(font) as String)
            }
        }
    }.sorted { $0.x < $1.x }
}

/// The character of each shape: "font glyph".
private let shapes: [String: Character] = {
    let known = "אבגדהוזחטיךכלםמןנסעףפץצקרשת abcdefxyz0123456789.,:;-()\"'=?>%".unicodeScalars
    var names: [String: Character] = [:]
    for font in ["TimesNewRomanPSMT", "TimesNewRomanPS-ItalicMT", "Times-Roman", "Times-Italic", "Symbol"] {
        let f = CTFontCreateWithName(font as CFString, 12, nil)
        for u in known {
            var c = Array(String(u).utf16), g = [CGGlyph](repeating: 0, count: c.count)
            if CTFontGetGlyphsForCharacters(f, &c, &g, c.count) { names["\(font) \(g[0])"] = Character(u) }
        }
    }
    return names
}()

/// The characters on the screen from left to right (for shapes with one character per glyph).
private func screenOrder(_ r: RowLayout) -> String {
    String(drawn(r).map { shapes["\($0.font) \($0.glyph)"] ?? "?" })
}

/// A visual string, left to right, as a list: the source text stays readable in any editor.
private func leftToRight(_ s: String...) -> String { s.joined() }

@Test(.timeLimit(.minutes(1))) func aHebrewWordReadsFromTheRight() {
    let r = layout(text("אבג"))
    #expect(screenOrder(r) == leftToRight("ג", "ב", "א"))
    // Also in the Math style, and as wide as its letters.
    #expect(screenOrder(layout(math("אבג"))) == leftToRight("ג", "ב", "א"))
    let letters = "אבג".unicodeScalars.map { layout(text(String($0))).width }
    #expect(close(r.width, letters.reduce(0, +)))
}

@Test(.timeLimit(.minutes(1))) func aWordBetweenMathItemsStaysInItsPlace() {
    let r = layout(math("x") + text("אבג") + math("y"))
    #expect(screenOrder(r) == leftToRight("x", "ג", "ב", "א", "y"))
    // Two words with math between them: the equation goes on from left to right.
    let two = layout(text("אב") + math("=") + text("גד"))
    #expect(screenOrder(two) == leftToRight("ב", "א", "=", "ד", "ג"))
    // Math letters and digits are no part of a word in the Math style.
    #expect(screenOrder(layout(math("אב12"))) == leftToRight("ב", "א", "1", "2"))
    #expect(screenOrder(layout(math("xאבy"))) == leftToRight("x", "ב", "א", "y"))
    // A template and a MathType space end the text too.
    let fraction = Item.template(Template(.fraction, [Slot(text: "1"), Slot(text: "2")]))
    let split = layout(text("אב") + [fraction] + text("גד"))
    #expect(screenOrder(split).filter { !"12".contains($0) } == leftToRight("ב", "א", "ד", "ג"))
    let space = [Item.char(Char(MathSpace.thin, style: .text))]
    #expect(screenOrder(layout(text("אב") + space + text("גד"))).filter { $0 != "?" } == leftToRight("ב", "א", "ד", "ג"))
}

/// The typed text, and what the screen shows from left to right.
private let lines: [(String, [String])] = [
    ("אב 12", ["1", "2", " ", "ב", "א"]), // a number keeps its order and goes on the left
    ("אב 12 גד", ["ד", "ג", " ", "1", "2", " ", "ב", "א"]),
    ("5 אב", ["ב", "א", " ", "5"]),
    ("אב, גד.", [".", "ד", "ג", " ", ",", "ב", "א"]),
    ("אב-גד?", ["?", "ד", "ג", "-", "ב", "א"]),
    ("אב (גד)", ["(", "ד", "ג", ")", " ", "ב", "א"]), // the brackets are mirrored
    ("(אב) גד", ["ד", "ג", " ", "(", "ב", "א", ")"]),
    ("\"אב\"", ["\"", "ב", "א", "\""]),
    ("אב'", ["'", "ב", "א"]),
    ("אב abc", ["a", "b", "c", " ", "ב", "א"]), // the first letter gives the direction of the text
    ("אב abc גד", ["ד", "ג", " ", "a", "b", "c", " ", "ב", "א"]),
    ("abc אב", ["a", "b", "c", " ", "ב", "א"]),
    ("abc אב.", ["a", "b", "c", " ", "ב", "א", "."]),
    ("abc אב def גד", ["a", "b", "c", " ", "ב", "א", " ", "d", "e", "f", " ", "ד", "ג"]),
    ("abc אב 12", ["a", "b", "c", " ", "1", "2", " ", "ב", "א"]),
    ("f(אב)", ["f", "(", "ב", "א", ")"]),
    // What joins the text to the equation follows the equation.
    (" אב ", [" ", "ב", "א", " "]),
    (", אב", [",", " ", "ב", "א"]),
    ("אב = ", ["ב", "א", " ", "=", " "]),
    ("אב: ", ["ב", "א", ":", " "]),
    ("(אב", ["(", "ב", "א"]),
    ("אב)", ["ב", "א", ")"]),
]

@Test(.timeLimit(.minutes(1)), arguments: lines)
func theUnicodeRulesInsideTheText(logical: String, screen: [String]) {
    #expect(screenOrder(layout(text(logical))) == screen.joined())
}

/// #512: a color, a size, a font or a nudge on one letter does not cut the word.
@Test(.timeLimit(.minutes(1))) func anotherLookOfOneLetterKeepsTheWord() throws {
    let plain = layout(text("אבג"))
    let red = EquationColor(red: 255, green: 0, blue: 0)
    var items = text("אבג")
    var c = try #require(items[1].char)
    c.color = red
    items[1] = .char(c)
    let colored = layout(items)
    #expect(colored.caretX == plain.caretX && colored.width == plain.width)
    #expect(pixels(colored).red > 0 && pixels(colored).black > 0 && pixels(plain).red == 0)
    let all = layout(text("אבג") { $0.color = red })
    #expect(pixels(all).red > 0 && pixels(all).black == 0)

    c.color = nil
    c.nudge = Nudge(dx: 0, dy: 20)
    items[1] = .char(c)
    let nudged = layout(items)
    #expect(nudged.caretX == plain.caretX && nudged.width == plain.width, "the insertion points stay")
    #expect(close(nudged.ascent, plain.ascent + 20))
    #expect(abs(Double(nudged.inkBounds.maxY - plain.inkBounds.maxY) - 20) < 0.5)

    c.nudge = nil
    c.pointSize = 24
    items[1] = .char(c)
    #expect(screenOrder(layout(items)) == leftToRight("ג", "ב", "א"))
}

/// The red and the black pixels of a layout drawn at 4x.
private func pixels(_ r: RowLayout) -> (red: Int, black: Int) {
    let w = Int(r.width * 4) + 40, h = 200
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.scaleBy(x: 4, y: 4)
    Renderer.draw(r, in: ctx, at: CGPoint(x: 5, y: 15))
    let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
    var red = 0, black = 0
    for i in 0..<(w * h) where p[4 * i + 1] < 80 { if p[4 * i] > 180 { red += 1 } else if p[4 * i] < 80 { black += 1 } }
    return (red, black)
}

/// #512: the shape of an Arabic letter depends on its neighbors, and lam and alef are one shape.
@Test(.timeLimit(.minutes(1))) func arabicLettersJoin() {
    let word = drawn(layout(text("بيت")))
    let alone = ["ب", "ي", "ت"].map { drawn(layout(text($0)))[0].glyph }
    #expect(word.count == 3)
    #expect(Set(word.map(\.glyph)).isDisjoint(with: alone), "no letter has the shape that it has alone")
    #expect(drawn(layout(text("لا"))).count == 1)
    let r = layout(text("لا"))
    #expect(r.caretX.count == 3 && r.caretX[1] > r.caretX[0] && r.caretX[1] < r.caretX[2])
    // A color on one letter does not break the word.
    var items = text("بيت")
    items[1] = .char(Char("\u{64A}", style: .text, color: EquationColor(red: 255, green: 0, blue: 0)))
    #expect(Set(drawn(layout(items)).map(\.glyph)) == Set(word.map(\.glyph)))
    #expect(pixels(layout(items)).red > 0 && pixels(layout(items)).black > 0)
}

/// #512: a vowel point is drawn on its letter and takes no width.
@Test(.timeLimit(.minutes(1)), arguments: ["\u{5B8}", "\u{5B7}", "\u{5BC}\u{5B8}"]) func vowelPointsSitOnTheirLetter(points: String) {
    for style in [Style.text, nil] {
        let word = { (s: String) in layout(s.unicodeScalars.map { .char(Char($0, style: style)) }) }
        let plain = word("אב"), pointed = word("א" + points + "ב")
        #expect(close(pointed.width, plain.width))
        #expect(pointed.inkBounds.minY < plain.inkBounds.minY || points == "\u{5BC}")
        #expect(close(word("א" + points).width, word("א").width))
        // The insertion point inside the letter is where the one before the letter is, and no click finds it.
        #expect(pointed.caretX[1] == pointed.caretX[0])
        let after = 1 + points.unicodeScalars.count
        #expect(close(pointed.caretX[after], plain.caretX[1]))
        #expect(pointed.hitTest(x: pointed.caretX[0]) == 0 && pointed.hitTest(x: pointed.caretX[after]) == after)
    }
}

/// #512: the ends of the text are the ends for the equation (left to right); inside the text, the insertion
/// point follows the letter before it.
@Test(.timeLimit(.minutes(1))) func theInsertionPointsOfAWord() {
    let w = "אבגד".unicodeScalars.map { layout(text(String($0))).width }
    let r = layout(math("x") + text("אבגד") + math("y"))
    let x = layout(math("x")).width, end = x + w.reduce(0, +)
    let expected = [0, x, end - w[0], end - w[0] - w[1], end - w[0] - w[1] - w[2], end, r.width]
    #expect(r.caretX.count == expected.count)
    for (a, b) in zip(r.caretX, expected) { #expect(close(a, b)) }

    // A number inside the text goes from left to right.
    let n = layout(text("אב 12"))
    #expect(n.caretX[4] > 0 && n.caretX[4] < n.caretX[3] && n.caretX[3] < n.caretX[2] && n.caretX[2] < n.caretX[1])
}

@Test(.timeLimit(.minutes(1)), arguments: ["אבגד", "אב 12", "אב 12 גד", "אב, גד.", "אב abc", "אב abc גד", "abc אב", "5 אב (גד)",
                     "بيت لا", "سلام 12", " אב "])
func aClickFindsEveryInsertionPoint(s: String) throws {
    for items in [text(s), math("x") + text(s) + math("y")] {
        let r = layout(items)
        #expect(r.caretX.count == items.count + 1)
        #expect(r.caretX.first == 0 && r.caretX.last == r.width)
        for i in r.caretX.indices {
            #expect(r.hitTest(x: r.caretX[i]) == i, "\(s): \(i)")
            #expect(r.hitTest(CGPoint(x: r.caretX[i], y: 1)) == Cursor(index: i))
        }
    }
}

/// #512: marks sit on their own letter, and a prime has its place at the right of it.
@Test(.timeLimit(.minutes(1))) func marksSitOnTheirLetterInAWord() throws {
    let plain = layout(text("אבג"))
    var items = text("אבג")
    items[1] = .char(Char("ב", style: .text, embellishments: [.dot]))
    let dotted = layout(items)
    #expect(dotted.caretX == plain.caretX)
    let dot = try #require(dotted.glyphs.first).bounds
    #expect(Double(dot.midX) > plain.caretX[2] && Double(dot.midX) < plain.caretX[1])
    #expect(dot.minY > plain.inkBounds.maxY - 1)

    items[1] = .char(Char("ב", style: .text, embellishments: [.prime]))
    let primed = layout(items)
    let prime = primed.runs.first { $0.style == .extraMath }
    let p = try #require(prime)
    #expect(primed.runs.count == 2 && close(primed.width, plain.width + p.advance))
    #expect(p.x > primed.caretX[2] && close(p.x + p.advance, primed.caretX[1]))
    #expect(screenOrder(layout(text("אבג"))) == leftToRight("ג", "ב", "א"))
}

@Test(.timeLimit(.minutes(1))) func theTextHasTheHeightOfItsLetters() {
    let word = layout(text("אבג"))
    for u in "אבג".unicodeScalars {
        let one = layout(text(String(u)))
        #expect(word.ascent >= one.ascent - 1e-9 && word.descent >= one.descent - 1e-9)
    }
    #expect(close(word.ascent, layout(text("א")).ascent) && close(word.descent, layout(text("א")).descent))
}

/// Define Spacing > Character width (#157) is after each letter; Arabic letters still join.
@Test(.timeLimit(.minutes(1))) func theCharacterWidthSpacingInAWord() {
    var wide = LinearLayout()
    wide.spacing.characterWidth = 10
    for s in ["אבג", "بيت"] {
        let plain = layout(text(s)), r = wide.layout(Slot(items: text(s)))
        #expect(close(r.width, plain.width + 3 * 1.2))
        for i in r.caretX.indices { #expect(r.hitTest(x: r.caretX[i]) == i) }
        let shapes = Set(drawn(r).map(\.glyph))
        #expect(shapes.isSuperset(of: drawn(plain).map(\.glyph)))
    }
}

/// An invisible direction mark takes no place from the letter next to it.
@Test(.timeLimit(.minutes(1))) func directionMarksHaveNoWidth() {
    let plain = layout(text("אב")).caretX
    let after = layout(text("אב\u{200F}")).caretX, before = layout(text("\u{200F}אב")).caretX
    #expect(after.count == 4 && close(after[1], plain[1]) && close(after[3], plain[2]))
    #expect(before.count == 4 && close(before[2], plain[1]) && close(before[3], plain[2]))
}

/// Scripts next to a word take the letter that they touch: the first letter for a script on the right.
@Test(.timeLimit(.minutes(1))) func scriptsNextToAWord() throws {
    let sub = Item.template(Template(.subscript, [Slot(text: "2", size: .sub)]))
    let slot = SlotPath([.init(item: 2, slot: 0)])
    let low = try #require(layout(text("ןא") + [sub]).frame(for: slot)).origin // nun with a long tail is at the right
    let high = try #require(layout(text("אן") + [sub]).frame(for: slot)).origin
    #expect(low.y < high.y)
}

/// Text with no right-to-left letters does not go through the new code.
@Test(.timeLimit(.minutes(1))) func otherTextKeepsOneRunPerCharacter() {
    for s in ["abc, def = 12.", "(x) \u{2135} é", "e\u{301}x"] {
        #expect(layout(text(s)).runs.count == s.unicodeScalars.count)
        #expect(layout(math(s)).runs.count == s.unicodeScalars.count)
    }
}

/// #512: the highlight of a selection that starts or ends inside the text.
@Test(.timeLimit(.minutes(1))) func theHighlightInRightToLeftText() throws {
    func pieces(_ r: RowLayout, _ items: Range<Int>) -> [ClosedRange<Double>] { r.slots[0].pieces(of: items) }
    func same(_ a: [ClosedRange<Double>], _ b: [ClosedRange<Double>]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { close($0.lowerBound, $1.lowerBound) && close($0.upperBound, $1.upperBound) }
    }
    // x, then alef bet gimel dalet, then y.
    let r = layout(math("x") + text("אבגד") + math("y")), c = r.caretX
    #expect(same(pieces(r, 1..<2), [c[2]...c[5]]), "the first letter is at the right end")
    #expect(same(pieces(r, 2..<4), [c[4]...c[2]]))
    #expect(same(pieces(r, 4..<5), [c[1]...c[4]]), "the last letter is at the left end")
    #expect(same(pieces(r, 1..<5), [c[1]...c[5]]) && same(pieces(r, 0..<6), [0...c[6]]))
    #expect(same(pieces(r, 0..<2), [0...c[1], c[2]...c[5]]), "x and the first letter: two pieces")
    #expect(same(pieces(r, 4..<6), [c[1]...c[4], c[5]...c[6]]))
    #expect(pieces(r, 2..<2).isEmpty)
    // A number in the text: bet, the space and the 1 are two pieces of one selection.
    let n = layout(text("אב 12"))
    #expect(pieces(n, 1..<4).count == 2)
    // In a slot of a template, in the coordinates of the equation.
    let fraction = Template(.fraction, [Slot(items: text("אב")), Slot(text: "2")])
    let f = layout(math("x") + [.template(fraction)])
    let top = try #require(f.frame(for: SlotPath([.init(item: 1, slot: 0)])))
    #expect(same(top.pieces(of: 0..<1), [top.caretX[1]...top.caretX[2]]) && top.caretX[0] > c[1])
    // Text with no right-to-left letters: always one piece, from gap to gap.
    let plain = layout(text("ab, c") + math("+d"))
    for i in 0..<7 {
        for j in (i + 1)...7 { #expect(pieces(plain, i..<j) == [plain.caretX[i]...plain.caretX[j]]) }
    }
}

/// #512: many mixed texts. Each letter has its own place, the places fill the line, and a click finds each gap.
@Test(.timeLimit(.minutes(1))) func mixedTextsKeepTheirPlaces() {
    let pool = Array("אבגשלם بتلسمي012 ,.:-=()\"'%ab\u{5B8}\u{5BC}\u{64E}\u{651}\u{200F}\u{200E}\u{200B}\u{1F600}".unicodeScalars)
    var seed: UInt64 = 512
    func next(_ n: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((seed >> 33) % UInt64(n))
    }
    for _ in 0..<1500 {
        let items: [Item] = (0..<(1 + next(9))).map { _ in
            var c = Char(pool[next(pool.count)], style: next(6) == 0 ? nil : .text)
            if next(12) == 0 { c.embellishments = [Embellishment.allCases[next(Embellishment.allCases.count)]] }
            if next(12) == 0 { c.nudge = Nudge(dx: 1, dy: -1) }
            if next(12) == 0 { c.pointSize = 20 }
            return .char(c)
        }
        let slot = Slot(items: items), r = engine.layout(slot)
        let note = slot.linearText.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " ")
        #expect(r.caretX.count == items.count + 1 && r.caretX.first == 0 && r.caretX.last == r.width, "\(note)")
        #expect(r.caretX.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= r.width + 1e-6 }, "\(note)")
        #expect(!r.inkBounds.isInfinite && !r.inkBounds.isNull && r.ascent.isFinite && r.descent.isFinite, "\(note)")
        for x in r.caretX { #expect(r.caretX[r.hitTest(x: x)] == x, "\(note)") }
        for (range, spans) in r.slots[0].lines {
            #expect(spans.count == range.count && range.count > 1, "\(note)")
            // Side by side, they fill the line.
            let line = r.slots[0].pieces(of: range)
            var x = line[0].lowerBound
            for s in spans.filter({ $0.lowerBound < $0.upperBound }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
                #expect(close(s.lowerBound, x), "\(note)")
                x = s.upperBound
            }
        }
    }
}
