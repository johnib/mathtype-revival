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
