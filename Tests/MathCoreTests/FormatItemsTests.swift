// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathCore

// #219: nudge and Reset Nudge, Line Spacing, Fence Alignment, Inline Equation.

private func p(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }

private func selected(_ text: String) -> EditorState {
    var s = EditorState()
    s.insert(text: text)
    s.selectAll()
    return s
}

@Test func nudgeMovesTheSelectedItemsAndResetNudgeClearsIt() {
    var s = selected("ab")
    do { let ok = s.apply(.nudge(dx: 0.5, dy: 0)); #expect(ok) }
    do { let ok = s.apply(.nudge(dx: 0, dy: -1)); #expect(ok) }
    #expect(s.equation.root.items.allSatisfy { $0.char?.nudge == Nudge(dx: 0.5, dy: -1) })
    #expect(s.selection == 0..<2, "the selection stays")
    // Nested items too: a template moves as one.
    var t = EditorState()
    t.apply(.insertTemplate(.fraction))
    t.insert(text: "1")
    t.selectAll()
    t.apply(.nudge(dx: 1, dy: 1))
    #expect(t.equation.root.items[0].template?.nudge == Nudge(dx: 1, dy: 1))
    #expect(t.equation.root.items[0].template?.slots[0].items[0].char?.nudge == nil)
    // Reset Nudge: the selection's nudges, nested ones too.
    do { let ok = s.apply(.resetNudge); #expect(ok) }
    #expect(s.equation.root.items.allSatisfy { $0.char?.nudge == nil })
    do { let ok = s.apply(.resetNudge); #expect(!ok, "nothing to reset") }
    // No selection: nothing to nudge.
    var none = EditorState()
    none.insert(text: "x")
    do { let ok = none.apply(.nudge(dx: 1, dy: 0)); #expect(!ok) }
    // Undo puts the nudge back.
    do { let ok = s.undo(); #expect(ok) }
    #expect(s.equation.root.items[0].char?.nudge == Nudge(dx: 0.5, dy: -1))
}

@Test func lineSpacingSetsTheCurrentPileLine() {
    var s = EditorState()
    s.insert(text: "a")
    s.apply(.newLine)
    s.insert(text: "b")
    do { let ok = s.apply(.setLineSpacing(200)); #expect(ok) }
    let pile = s.equation.root.items[0].template!
    #expect(pile.slots.map(\.lineSpacing) == [nil, 200])
    do { let ok = s.apply(.setLineSpacing(200)); #expect(!ok, "no change") }
    do { let ok = s.apply(.setLineSpacing(nil)); #expect(ok) }
    #expect(s.equation.root.items[0].template!.slots[1].lineSpacing == nil)
    var plain = EditorState()
    do { let ok = plain.apply(.setLineSpacing(200)); #expect(!ok, "not in a pile") }
}

@Test func fenceAlignmentSetsAndRotatesTheFenceAroundTheInsertionPoint() {
    var s = EditorState()
    s.apply(.insertTemplate(.parentheses))
    s.insert(text: "x")
    #expect(s.equation.root.items[0].template?.fenceAlignment == nil)
    do { let ok = s.apply(.setFenceAlignment(.content)); #expect(ok) }
    #expect(s.equation.root.items[0].template?.fenceAlignment == .content)
    do { let ok = s.apply(.rotateFenceAlignment); #expect(ok) }
    #expect(s.equation.root.items[0].template?.fenceAlignment == .centered)
    do { let ok = s.apply(.rotateFenceAlignment); #expect(ok) }
    #expect(s.equation.root.items[0].template?.fenceAlignment == nil, "back to the first: stored as none")
    var plain = EditorState()
    do { let ok = plain.apply(.rotateFenceAlignment); #expect(!ok, "no fence") }
    // New fences take the defaults: pointy ones and the others apart.
    var d = EditorState()
    d.fenceDefaults = FenceDefaults(pointy: .centered, other: .content)
    d.apply(.insertTemplate(.fence(open: "\u{27E8}", close: "\u{27E9}")))
    d.apply(.moveRight)
    d.apply(.insertTemplate(.brackets))
    #expect(d.equation.root.items.map { $0.template?.fenceAlignment } == [.centered, .content])
    #expect(FenceAlignment.allCases.map(\.next) == [.content, .centered, .axis])
}

@Test func inlineEquationToggles() {
    var s = EditorState()
    #expect(s.equation.isInline)
    do { let ok = s.apply(.setInline(false)); #expect(ok) }
    #expect(!s.equation.isInline)
    do { let ok = s.apply(.setInline(false)); #expect(!ok) }
    do { let ok = s.undo(); #expect(ok) }
    #expect(s.equation.isInline)
}

@Test func newFormatFieldsRoundTripAndDefaultsAreNotWritten() throws {
    var t = Template(.parentheses, [Slot(text: "x")])
    t.fenceAlignment = .centered
    t.nudge = Nudge(dx: 1, dy: -0.5)
    var line = Slot(text: "b")
    line.lineSpacing = 200
    let pile = Template(.pile, [Slot(text: "a"), line])
    var eq = Equation(root: Slot(items: [.template(t), .char(Char("y", nudge: Nudge(dx: 0, dy: 2))), .template(pile)]))
    eq.isInline = false
    let data = try EquationCodec.encode(eq)
    #expect(try EquationCodec.decode(data) == eq)
    let json = String(decoding: data, as: UTF8.self)
    #expect(json.contains(#""inline":false"#) && json.contains(#""fenceAlign":"centered""#))
    #expect(json.contains(#""nudge":[1,-0.5]"#) && json.contains(#""lineSpacing":200"#))
    let plain = String(decoding: try EquationCodec.encode(Equation(root: Slot(text: "x"))), as: UTF8.self)
    for key in ["inline", "fenceAlign", "nudge", "lineSpacing"] { #expect(!plain.contains(key)) }
}

@Test func lineSpacingFindsThePileLineFromInsideATemplate() {
    var s = EditorState()
    s.insert(text: "a")
    s.apply(.newLine)
    s.apply(.insertTemplate(.fraction))
    do { let ok = s.apply(.setLineSpacing(300)); #expect(ok) }
    #expect(s.equation.root.items[0].template!.slots[1].lineSpacing == 300)
}
