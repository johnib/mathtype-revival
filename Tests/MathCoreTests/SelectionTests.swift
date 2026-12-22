// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Testing
import MathCore

// #500: selection by a drag and by keys, words, and the selection as an equation.

/// `ab(1/2)c`, with the insertion point at the end. The fraction is item 2.
private func sample() -> EditorState {
    let fraction = Template(.fraction, [Slot(text: "123"), Slot(text: "45")])
    return EditorState(equation: Equation(root: Slot(items: Slot(text: "ab").items + [.template(fraction)] + Slot(text: "c").items)))
}

private func at(_ index: Int, _ steps: (Int, Int)...) -> Cursor {
    Cursor(path: SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }), index: index)
}

/// Runs a command; true when it did something.
private func did(_ s: inout EditorState, _ c: EditCommand) -> Bool { s.apply(c) }

@Test func aDragInOneSlotSelectsBetweenTheTwoPoints() {
    var s = sample()
    s.select(from: at(0), to: at(2))
    #expect(s.selection == 0..<2 && s.cursor == at(2))
    s.select(from: at(2, (2, 0)), to: at(0, (2, 0)))
    #expect(s.selection == 0..<2 && s.cursor == at(0, (2, 0)), "to the left: the insertion point is on the left")
    s.select(from: at(1), to: at(1))
    #expect(s.selection == nil && s.cursor == at(1))
}

@Test func aDragOverATemplateSelectsAllOfIt() {
    var s = sample()
    for (from, to, range, cursor) in [
        (at(1), at(1, (2, 0)), 1..<3, 3),           // from the left into it
        (at(4), at(1, (2, 1)), 2..<4, 2),           // from the right into it
        (at(1, (2, 0)), at(4), 2..<4, 4),           // out of it to the right
        (at(1, (2, 0)), at(0), 0..<3, 0),           // out of it to the left
        (at(1, (2, 0)), at(1, (2, 1)), 2..<3, 3),   // from one of its slots to the other
    ] {
        s.select(from: from, to: to)
        #expect(s.selection == range && s.cursor == at(cursor))
    }
    let ok = s.select(from: at(0), to: at(0, (0, 0)))
    #expect(!ok && s.selection == 2..<3, "no such slot: no change")
}

/// Shift+arrow goes on from a drag, as from any selection.
@Test func shiftArrowExtendsADrag() {
    var s = sample()
    s.select(from: at(0), to: at(1))
    #expect(did(&s, .selectRight) && s.selection == 0..<2)
    #expect(did(&s, .selectRight) && s.selection == 0..<3)
}

@Test func selectSlotAndSelectToItsEnds() {
    var s = sample()
    s.setCursor(at(1, (2, 0)))
    #expect(did(&s, .selectHome) && s.selection == 0..<1)
    #expect(did(&s, .selectEnd) && s.selection == 1..<3, "the fixed end stays")
    #expect(did(&s, .selectSlot) && s.selection == 0..<3 && s.cursor.path == at(0, (2, 0)).path)
    var empty = EditorState()
    #expect(!did(&empty, .selectSlot))
}

/// M5 p.17: Cmd+Shift+arrow jumps over a template; it does not go into its first slot.
@Test func skipGoesOverATemplate() {
    var s = sample()
    s.setCursor(at(2))
    #expect(did(&s, .skipRight) && s.cursor == at(3))
    #expect(did(&s, .skipLeft) && s.cursor == at(2))
    #expect(did(&s, .skipLeft) && s.cursor == at(1))
    s.setCursor(at(3, (2, 0)))
    #expect(did(&s, .skipRight) && s.cursor == at(0, (2, 1)), "at the end of a slot as Right")
}

@Test func selectVerticallyTakesTheTemplate() {
    var s = sample()
    s.setCursor(at(1, (2, 1)))
    #expect(!did(&s, .selectDown))
    #expect(did(&s, .selectUp) && s.selection == 2..<3 && s.cursor.path.isRoot)
}

@Test func wordsAreLettersNumbersAndSingleItems() {
    var s = EditorState(equation: Equation(root: Slot(text: "sinx+12.5")))
    var stops: [Int] = []
    while did(&s, .moveWordLeft) { stops.append(s.cursor.index) }
    #expect(stops == [5, 4, 0])
    stops = []
    while did(&s, .moveWordRight) { stops.append(s.cursor.index) }
    #expect(stops == [4, 5, 9])
    #expect(did(&s, .selectWordLeft) && did(&s, .selectWordLeft) && s.selection == 4..<9)
    var t = sample()
    t.setCursor(at(0))
    #expect(did(&t, .moveWordRight) && t.cursor == at(2))
    #expect(did(&t, .moveWordRight) && t.cursor == at(3), "a template is one word")
}

@Test func deleteAWordAndToTheStartOfTheSlot() {
    var s = EditorState(equation: Equation(root: Slot(text: "ab+12")))
    #expect(did(&s, .deleteWordBackward) && s.equation.linearText == "ab+")
    s.setCursor(index: 0)
    #expect(did(&s, .deleteWordForward) && s.equation.linearText == "+")
    s.undo(); s.undo()
    #expect(s.equation.linearText == "ab+12", "one undo step each")
    #expect(did(&s, .deleteToSlotStart) && s.equation.root.items.isEmpty)
    // A template that has content is selected first, as with Delete.
    var t = sample()
    t.setCursor(at(3))
    #expect(did(&t, .deleteWordBackward) && t.selection == 2..<3 && t.equation == sample().equation)
    #expect(did(&t, .deleteWordBackward) && t.equation.linearText == "abc")
}

/// For Copy and Cut: the sizes are those of the top slot, not of the slot it came from.
@Test func theSelectionAsAnEquation() {
    var inner = Template(.fraction, in: .sub)
    inner.slots = inner.slots.map { Slot(text: "1", size: $0.size) }
    var e = Equation(root: Slot(items: [.template(Template(.superscript, [Slot(items: [.template(inner)], size: .sub)]))]))
    e.isInline = false
    var s = EditorState(equation: e)
    #expect(s.selectedEquation == nil)
    s.select(from: at(0, (0, 0)), to: at(1, (0, 0)))
    let selected = s.selectedEquation
    #expect(selected?.root.items.first?.template?.slots.map(\.size) == Template(.fraction, in: .full).slots.map(\.size))
    #expect(selected?.isInline == false && selected?.linearText == "(1)/(1)")
}
