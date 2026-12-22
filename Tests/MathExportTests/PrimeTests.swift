// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import MathCore
import MathLayout
import Testing
@testable import MathExport

// #602: f′ typed with the apostrophe key, taken from the palette, read from TeX, and with a ' or a ′ of its own as in an
// equation from before: nobody can see a difference.

private func typed(_ text: String, _ style: StyleChoice = .math) -> Equation {
    var s = EditorState()
    s.applyStyle(style)
    s.insert(text: text)
    return s.equation
}

private func chars(_ s: String, _ style: Style? = nil) -> [Item] { s.unicodeScalars.map { .char(Char($0, style: style)) } }

/// `letters` with the marks on the last one, as from the palette.
private func marked(_ letters: String, _ marks: Embellishment..., then rest: String = "") -> Equation {
    var items = chars(letters)
    if case .char(var c)? = items.last { c.embellishments = marks; items[items.count - 1] = .char(c) }
    return Equation(root: Slot(items: items + chars(rest)))
}

private func read(_ tex: String) -> Equation {
    Equation(root: Slot(items: TeXReader.items(tex) ?? []))
}

private func png(_ e: Equation) throws -> Data { try PNGWriter.make(e, scale: 8) }

@Test(.timeLimit(.minutes(1)), arguments: [
    ("f", "'", Embellishment.prime), ("f", "''", .doublePrime), ("f", "'''", .triplePrime), ("x", "'", .prime), ("\u{3B8}", "''", .doublePrime),
    ("V", "'", .prime), ("2f", "'", .prime), ("sin", "'", .prime), ("(x)", "'", .prime), ("[a]", "''", .doublePrime), ("5", "'", .prime),
])
func eachWayToMakeAPrimeLooksTheSame(_ letters: String, _ keys: String, _ mark: Embellishment) throws {
    for rest in ["", "(x)", "+1", "x", "=y", "|"] {
        let palette = marked(letters, mark, then: rest), picture = try png(palette)
        let primes = String(repeating: "\u{2032}", count: keys.count)
        var ways = ["typed": typed(letters + keys + rest), "old '": Equation(root: Slot(items: chars(letters + keys + rest))),
                    "old \u{2032}": Equation(root: Slot(items: chars(letters + primes + rest)))]
        ways["one character"] = Equation(root: Slot(items: chars(letters + String(Character(mark.scalar!)) + rest)))
        if letters != "\u{3B8}" { ways["TeX"] = read((letters == "sin" ? "\\sin" : letters) + keys + (rest == "x" ? " x" : rest)) }
        for (name, way) in ways {
            #expect(try png(way) == picture, "\(name): \(letters)\(keys)\(rest)")
            #expect(MathMLWriter.mathML(way) == MathMLWriter.mathML(palette), "\(name)")
            #expect(LaTeXWriter.latex(way) == LaTeXWriter.latex(palette), "\(name)")
        }
        #expect(ways["typed"] == palette)
    }
}

/// With scripts, a root and a fence after the prime, or in a slot with its own size.
@Test(.timeLimit(.minutes(1))) func aPrimeOfItsOwnIsPartOfItsLetterForWhatFollows() throws {
    for t in [Template(.superscript, [Slot(text: "2", size: .sub)]), Template(.subSuperscript, [Slot(text: "i", size: .sub), Slot(text: "2", size: .sub)]),
              Template(.squareRoot, [Slot(text: "x")]), Template(.fraction, [Slot(text: "d"), Slot(text: "dx")]), Template(.parentheses, [Slot(text: "x")])] {
        let old = Equation(root: Slot(items: chars("f'") + [.template(t)] + chars("+1"))), new = Equation(root: Slot(items: marked("f", .prime).root.items + [.template(t)] + chars("+1")))
        #expect(try png(old) == png(new), "\(t.kind)")
        let inside = [old, new].map { e in Equation(root: Slot(items: [.template(Template(.fraction, [e.root, Slot(text: "2")]))])) }
        #expect(try png(inside[0]) == png(inside[1]), "\(t.kind) in a fraction")
    }
}

/// After a template the prime is a character. All ways to it are the same too, and it does not touch what is before it.
@Test(.timeLimit(.minutes(1))) func aPrimeAfterATemplate() throws {
    for t in [Template(.subscript, [Slot(text: "f", size: .sub)]), Template(.parentheses, [Slot(text: "x")]), Template(.fraction, [Slot(text: "a"), Slot(text: "f")])] {
        var s = EditorState(equation: Equation(root: Slot(items: chars("g") + [.template(t)])))
        s.insert(text: "''")
        #expect(s.equation.root.items.count == 3, "one character")
        s.insert(text: "+1")
        let latex = LaTeXWriter.latex(s.equation)
        #expect(try png(read(latex)) == png(s.equation) && read(latex) == s.equation, "\(latex)")
        var old = s.equation
        old.root.items.replaceSubrange(2...2, with: chars("''"))
        #expect(try png(old) == png(s.equation))
        #expect(MathMLWriter.mathML(old) == MathMLWriter.mathML(s.equation))
        #expect(MathMLWriter.mathML(old).contains("<mo>\u{2033}</mo></msup><mo>+</mo>"), "\(MathMLWriter.mathML(old))")
    }
}

@Test func theApostropheKeyInEachStyle() {
    for (style, letter) in [(StyleChoice.style(.variable), Style.variable), (.style(.function), .function), (.style(.vectorMatrix), .vectorMatrix)] {
        #expect(typed("ab'", style).root.items.last == .char(Char("b", style: letter, embellishments: [.prime])), "\(style)")
    }
    #expect(typed("a'", .greek).root.items == [.char(Char("\u{3B1}", style: .lcGreek, embellishments: [.prime]))])
    for style in [Style.text, .user1, .user2] { #expect(typed("a'", .style(style)).root.items == chars("a'", style), "\(style)") }
    #expect(typed("'x").root.items == chars("\u{2032}x"), "no letter before it")
    // A Text apostrophe draws as before.
    #expect(try! png(Equation(root: Slot(items: chars("f'", .text)))) != png(Equation(root: Slot(items: chars("f", .text) + chars("'")))))
}

/// The round trip: TeX entry reads back what a person typed.
@Test(arguments: ["f'(x)", "f''+g'''", "x'y'", "(a+b)'", "2'"]) func theLaTeXOfATypedPrimeReadsBack(_ text: String) {
    let e = typed(text)
    #expect(LaTeXWriter.latex(e) == text && read(text) == e)
}

/// Backspace takes one prime, each way it came, and then the letter. Undo takes the typing back as one step.
@Test func backspaceTakesOnePrime() {
    for start in [typed("xf'''"), marked("xf", .triplePrime), read("xf'''")] {
        var s = EditorState(equation: start), seen: [String] = []
        for _ in 0..<5 { s.apply(.deleteBackward); seen.append(s.equation.linearText) }
        #expect(seen == ["xf″", "xf′", "xf", "x", ""])
        s.undo()
        #expect(s.equation.linearText == "x")
    }
    var s = EditorState(equation: Equation(root: Slot(items: [.template(Template(.parentheses, [Slot(text: "x")]))])))
    s.insert(text: "''")
    for n in [1, 0] {
        s.apply(.deleteBackward)
        #expect(s.equation.root.items.dropFirst().compactMap(\.char?.allPrimes) == (n == 0 ? [] : [n]))
    }
    var t = EditorState()
    t.insert(text: "f'")
    t.undo()
    #expect(t.equation.root.isEmpty)
    // Typed over a selection: on the letter before it.
    var u = EditorState(equation: Equation(root: Slot(text: "fab")))
    u.select(from: Cursor(index: 1), to: Cursor(index: 3))
    u.insert(text: "'")
    #expect(u.equation == marked("f", .prime) && u.cursor.index == 1)
}

/// In an old equation the insertion point has its places before, between and after the primes, in this order.
@Test func theInsertionPointsOfPrimesOfTheirOwn() {
    let layout = LinearLayout()
    let old = layout.layout(Slot(items: chars("xf''(x)'") + [.template(Template(.fraction, [Slot(text: "a"), Slot(text: "b")]))] + chars("'y")))
    #expect(old.caretX.count == 12 && zip(old.caretX, old.caretX.dropFirst()).allSatisfy { $0 < $1 }, "\(old.caretX)")
    let palette = layout.layout(marked("xf", .doublePrime, then: "(x)"))
    #expect(old.caretX[4] == palette.caretX[2] && old.caretX[2] > palette.caretX[1])
    // The slots of a template after a prime keep their paths, and a click finds them.
    #expect(old.slots.map(\.path) == [.root, SlotPath([.init(item: 8, slot: 0)]), SlotPath([.init(item: 8, slot: 1)])])
    for i in old.caretX.indices { #expect(old.hitTest(x: old.caretX[i]) == i) }
}
