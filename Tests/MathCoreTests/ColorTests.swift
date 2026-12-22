// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathCore

// #164: Format > Color on characters and templates.

private let red = EquationColor(red: 255, green: 0, blue: 0)

@Test func colorHexRoundTrips() {
    #expect(red.hex == "#FF0000")
    #expect(EquationColor(hex: "#0a0B0c") == EquationColor(red: 10, green: 11, blue: 12))
    #expect(EquationColor(hex: "#12345") == nil && EquationColor(hex: "#GG0000") == nil)
}

@Test func colorIsWrittenOnlyWhenSet() throws {
    var t = Template(.fraction, [Slot(text: "a"), Slot(text: "b")])
    t.color = red
    let eq = Equation(root: Slot(items: [.char(Char("x", color: red)), .char(Char("y")), .template(t)]))
    let data = try EquationCodec.encode(eq)
    #expect(try EquationCodec.decode(data) == eq)
    let json = String(decoding: data, as: UTF8.self)
    #expect(json.contains(##"{"ch":"x","color":"#FF0000"}"##))
    #expect(json.contains(#"{"ch":"y"}"#))
    #expect(json.contains(##""color":"#FF0000","kind":"fraction""##))
    let bad = Data(#"{"formatVersion":5,"root":{"size":"full","items":[{"char":{"ch":"x","color":"red"}}]}}"#.utf8)
    #expect(throws: (any Error).self) { try EquationCodec.decode(bad) }
}

@Test func colorAppliesToTheSelectionAndNestedItems() {
    var s = EditorState()
    s.insert(text: "a")
    s.apply(.insertTemplate(.fraction))
    s.insert(text: "b")
    s.setCursor(Cursor(index: 2))
    s.selectAll()
    do { let ok = s.applyColor(red); #expect(ok) }
    let items = s.equation.root.items
    #expect(items[0].char?.color == red)
    let t = items[1].template!
    #expect(t.color == red && t.slots[0].items[0].char?.color == red)
    #expect(s.currentColors == [red])
    // Black is no color.
    do { let ok = s.applyColor(.black); #expect(ok) }
    #expect(s.equation.root.items[0].char?.color == nil && s.equation.root.items[1].template?.color == nil)
    do { let ok = s.undo(); #expect(ok) }
    #expect(s.equation.root.items[0].char?.color == red)
}

@Test func typingColorCarriesOnAndIntoNewTemplates() {
    var s = EditorState()
    s.applyColor(red)
    s.insert(text: "xy")
    #expect(s.equation.root.items.allSatisfy { $0.char?.color == red })
    #expect(s.currentColors == [red])
    s.apply(.insertTemplate(.fraction))
    s.insert(text: "1")
    let t = s.equation.root.items[2].template!
    #expect(t.color == red, "the fraction bar")
    #expect(t.slots[0].items[0].char?.color == red, "typed in the new template")
}

// #504: the color for new text stays until the user picks another one.

private let blue = EquationColor(red: 0, green: 0, blue: 255)

/// The colors of the characters and templates, outer ones first: `x:red`.
private func colors(_ s: EditorState) -> [EquationColor?] {
    func walk(_ slot: Slot) -> [EquationColor?] {
        slot.items.flatMap { item -> [EquationColor?] in
            switch item {
            case .char(let c): [c.color]
            case .template(let t): [t.color] + t.slots.flatMap(walk)
            }
        }
    }
    return walk(s.equation.root)
}

@Test func theTypingColorGoesOnInTheNextSlotAndAfterTheTemplate() {
    var s = EditorState()
    s.applyColor(red)
    s.apply(.insertTemplate(.fraction))
    for text in ["a", "b", "c"] { s.insert(text: text); s.apply(.nextSlot) }
    #expect(s.equation.linearText == "(a)/(b)c")
    #expect(colors(s) == [red, red, red, red])
}

@Test func theTypingColorStaysAfterAClickAMoveASelectionAndUndo() {
    var s = EditorState(equation: Equation(root: Slot(text: "ab")))
    s.applyColor(red)
    s.setCursor(Cursor(index: 1)) // a click, between two black characters
    s.insert(text: "1")
    s.apply(.moveHome)
    s.insert(text: "2")
    s.selectAll()
    s.apply(.moveRight)
    s.insert(text: "3")
    s.undo()
    s.insert(text: "4")
    #expect(s.equation.linearText == "2a1b4")
    #expect(colors(s) == [red, nil, red, nil, red])
    // Until the user changes it: black too is a color.
    s.applyColor(.black)
    s.insert(text: "5")
    #expect(s.currentColors == [nil])
    s.applyColor(blue)
    s.insert(text: "6")
    #expect(colors(s).suffix(2) == [nil, blue])
}

/// A color for a selection is not the color for new text.
@Test func aColorForASelectionDoesNotChangeTheTypingColor() {
    var s = EditorState(equation: Equation(root: Slot(text: "ab")))
    s.applyColor(red)
    s.apply(.selectLeft)
    s.applyColor(blue)
    s.apply(.moveRight)
    s.insert(text: "c")
    #expect(colors(s) == [nil, blue, red])
}

/// No color was picked (an equation that was opened): new text gets the color of what is next to it.
@Test func withNoColorPickedNewTextTakesTheColorAroundIt() {
    let fraction = Template(.fraction, [Slot(text: "1"), Slot()])
    var s = EditorState(equation: Equation(root: Slot(items: Slot(items: [.template(fraction)]).colored(red).items)))
    s.insert(text: "a") // after the red fraction
    s.setCursor(Cursor(path: SlotPath([.init(item: 0, slot: 1)]), index: 0)) // in its empty denominator
    s.insert(text: "2")
    s.setCursor(Cursor(index: 0))
    s.insert(text: "b") // at the start of the equation: nothing on the left
    #expect(s.equation.linearText == "b(1)/(2)a")
    #expect(colors(s) == [nil, red, red, red, red])
}

/// Greek letters, palette symbols, one-shot letters and spaces come as ready characters.
@Test func aReadyCharacterGetsTheTypingColorAndSize() {
    var s = EditorState()
    s.applyColor(red)
    s.applySize(.other(24))
    s.insert(text: "x")
    s.apply(.insertChar(Char("α", style: .lcGreek)))
    s.apply(.insertChar(Char("∞", style: .symbol)))
    s.stepSize(by: 1)
    s.apply(.insertChar(Char("v", style: .vectorMatrix)))
    let c = s.equation.root.items.compactMap(\.char)
    #expect(c.map(\.color) == [red, red, red, red])
    #expect(c.map(\.pointSize) == [24, 24, 24, 24] && c.map(\.sizeSteps) == [0, 0, 0, 1])
    #expect(c.map(\.style) == [nil, .lcGreek, .symbol, .vectorMatrix], "it keeps its own style")
    // A character that brings a color or a size keeps it.
    s.apply(.insertChar(Char("y", size: .sub, color: blue)))
    #expect(s.equation.root.items.last?.char == Char("y", size: .sub, color: blue))
}

/// Style and size go into a new template, also with a color.
@Test func aNewTemplateDoesNotEndTheStyleAndTheSizeOfAColoredText() {
    var s = EditorState()
    s.applyColor(red)
    s.applyStyle(.style(.text))
    s.applySize(.other(20))
    s.apply(.insertTemplate(.fraction))
    s.insert(text: "a")
    #expect(s.equation.root.items[0].template?.slots[0].items[0].char == Char("a", style: .text, pointSize: 20, color: red))
}

/// A template around a selection is a new template.
@Test func aTemplateAroundASelectionTakesThePickedColor() {
    var s = EditorState(equation: Equation(root: Slot(text: "a")))
    s.applyColor(red)
    s.selectAll()
    s.apply(.insertTemplate(.squareRoot))
    #expect(colors(s) == [red, nil])
}

@Test func itemsTakeTheTypingColorOnlyWhenTheyAreNewText() {
    var s = EditorState()
    s.applyColor(red)
    let half = Item.template(Template(.fraction, [Slot(text: "1"), Slot(text: "2")]))
    s.insert(items: [half], inTypingColor: true)
    s.insert(items: [half])
    #expect(colors(s) == [red, red, red, nil, nil, nil])
}
