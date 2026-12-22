// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathCore

private func typed(_ text: String) -> EditorState {
    var s = EditorState()
    s.insert(text: text)
    return s
}

private func chars(_ s: EditorState) -> [Char] { s.currentSlot.items.compactMap(\.char) }

// MARK: Style on a selection

@Test func styleAppliesToTheSelectionOnlyAndIsOneUndoStep() {
    var s = typed("abc")
    s.apply(.selectLeft)
    s.apply(.selectLeft)
    #expect(s.selection == 1..<3)
    let ok = s.applyStyle(.style(.text))
    #expect(ok)
    #expect(chars(s).map(\.style) == [nil, .text, .text])
    #expect(s.selection == 1..<3) // the selection stays, like MathType
    s.undo()
    #expect(chars(s).map(\.style) == [nil, nil, nil])
}

@Test func styleReachesCharactersInsideSelectedTemplates() {
    var s = typed("x")
    s.apply(.insertTemplate(.superscript))
    s.insert(text: "n")
    s.apply(.moveRight) // out of the superscript
    s.apply(.selectLeft)
    s.apply(.selectLeft)
    #expect(s.selection == 0..<2)
    s.applyStyle(.style(.vectorMatrix))
    #expect(chars(s).map(\.style) == [.vectorMatrix])
    #expect(s.equation.root.items[1].template?.slots[0].items[0].char?.style == .vectorMatrix)
}

@Test func mathStyleClearsStyleAndFont() {
    var s = typed("ab")
    s.apply(.selectLeft)
    s.applyStyle(.other(FontChoice(family: "Courier", bold: true)))
    #expect(chars(s)[1].font == FontChoice(family: "Courier", bold: true))
    #expect(chars(s)[1].style == .text)
    s.applyStyle(.math)
    #expect(chars(s)[1] == Char("b"))
}

@Test func greekStyleTurnsSelectedLatinLettersGreek() {
    var s = typed("aB1")
    s.apply(.moveHome)
    s.apply(.selectRight)
    s.apply(.selectRight)
    s.apply(.selectRight)
    s.applyStyle(.greek)
    #expect(chars(s).map { String(Character($0.scalar)) } == ["α", "Β", "1"])
    #expect(chars(s).map(\.style) == [.lcGreek, .ucGreek, nil])
}

// MARK: Style at the insertion point

@Test func styleWithoutSelectionAppliesToTheNextTypedCharacters() {
    var s = typed("x")
    s.applyStyle(.style(.text))
    #expect(chars(s)[0].style == nil) // nothing typed is restyled
    s.insert(text: "if y")
    #expect(chars(s).map(\.style) == [nil, .text, .text, .text, .text])
    #expect(s.currentSlot.linearText == "xif y") // Text style types the space
}

@Test func mathStyleIgnoresTheSpaceBar() {
    var s = typed("a b")
    #expect(s.currentSlot.linearText == "ab")
    s.applyStyle(.style(.text))
    s.applyStyle(.math)
    s.insert(text: " ")
    #expect(s.currentSlot.linearText == "ab")
}

@Test func greekStyleTypesGreekLetters() {
    var s = EditorState()
    s.applyStyle(.greek)
    s.insert(text: "aW2")
    #expect(s.currentSlot.linearText == "αΩ2")
    #expect(chars(s).map(\.style) == [.lcGreek, .ucGreek, nil])
}

@Test func aMoveEndsTheMenuStyleAndTheLeftCharacterGivesTheStyle() {
    var s = typed("x")
    s.applyStyle(.greek)
    s.apply(.moveLeft)
    #expect(s.typingOverride == nil)
    s.apply(.moveRight)
    s.insert(text: "a") // Math again: Greek is not carried on
    #expect(chars(s)[1] == Char("a"))
    // A Text character carries its style to the next typed character.
    s.applyStyle(.style(.text))
    s.insert(text: "b")
    s.apply(.moveLeft)
    s.apply(.moveRight)
    #expect(s.typingAttributes.style == .style(.text))
    s.insert(text: " c")
    #expect(chars(s).suffix(2).map(\.style) == [.text, .text])
}

// MARK: Sizes

@Test func sizeRoleAppliesToSelectedCharactersAndTemplateSlots() {
    var s = typed("a")
    s.apply(.insertTemplate(.superscript))
    s.insert(text: "2")
    s.apply(.moveRight)
    s.apply(.selectLeft)
    s.apply(.selectLeft)
    s.applySize(.role(.sub))
    #expect(chars(s)[0].size == .sub)
    // The superscript of a Subscript-size base is Sub-subscript.
    #expect(s.equation.root.items[1].template?.slots[0].size == .subSub)
}

/// #563: Size > Full after Other 24, Larger or a size of one letter: the letters in a fraction and in a script too.
@Test func aNamedSizeResetsTheCharactersInTemplates() {
    var small = Char("c", size: .sub)
    small.sizeSteps = 2
    let fraction = Template(.fraction, [Slot(text: "b"), Slot(items: [.char(small), .template(Template(.superscript, [Slot(text: "2")]))])])
    let plain = Equation(root: Slot(items: Slot(text: "a").items + [.template(fraction)]))
    /// The point size of each character, in the order of reading.
    func points(_ slot: Slot) -> [Double] {
        slot.items.flatMap { item in
            switch item {
            case .char(let c): [SizeTable().points(for: c, in: slot.size)]
            case .template(let t): t.slots.flatMap(points)
            }
        }
    }
    let changes: [(inout EditorState) -> Void] = [
        { _ in }, { $0.applySize(.other(24)) }, { $0.stepSize(by: 3) }, { $0.applySize(.role(.subSub)) },
    ]
    for (n, change) in changes.enumerated() {
        var s = EditorState(equation: plain)
        s.selectAll()
        change(&s)
        s.applySize(.role(.full))
        #expect(points(s.equation.root) == [12, 12, 12, 6.96], "change \(n)")
        s.applySize(.role(.sub))
        #expect(points(s.equation.root) == [6.96, 6.96, 6.96, 5.04], "change \(n)")
    }
}

@Test func sizeWithoutSelectionAppliesToTheNextTypedCharacters() {
    var s = typed("a")
    s.applySize(.role(.user1))
    s.insert(text: "b")
    #expect(chars(s).map(\.size) == [nil, .user1])
    s.applySize(.other(20))
    s.insert(text: "c")
    #expect(chars(s)[2].pointSize == 20)
    #expect(SizeTable().points(for: chars(s)[2], in: .full) == 20)
}

@Test func smallerAndLargerStepByTheIncrement() {
    var s = typed("ab")
    s.apply(.selectLeft)
    s.stepSize(by: -1)
    s.stepSize(by: -1)
    let t = SizeTable()
    #expect(chars(s)[1].sizeSteps == -2)
    #expect(t.points(for: chars(s)[1], in: .full) == 10)
    #expect(t.points(for: chars(s)[0], in: .full) == 12)
    s.stepSize(by: 1)
    #expect(t.points(for: chars(s)[1], in: .full) == 11)
    // A 2 pt increment, from Define Sizes.
    #expect(SizeTable(increment: 2).points(for: chars(s)[1], in: .full) == 10)
    s.resetSizeSteps()
    #expect(chars(s)[1].sizeSteps == 0)
}

@Test func largerWithoutSelectionAppliesToTheNextTypedCharacters() {
    var s = EditorState()
    s.stepSize(by: 1)
    s.insert(text: "x")
    #expect(SizeTable().points(for: chars(s)[0], in: .full) == 13)
    // Many Smaller steps stop at the 1 pt floor.
    #expect(SizeTable().points(for: Char("x", sizeSteps: -40), in: .full) == SizeTable.minimumPoints)
}

@Test func userSizesHaveTheDefineSizesDefaults() {
    let t = SizeTable()
    #expect(t.points(.user1) == 9)
    #expect(t.points(.user2) == 18)
    #expect(t.increment == 1)
}

// MARK: Expressions and the codec

@Test func insertItemsPutsAnExpressionAtTheCaretSizedForTheSlot() {
    var s = EditorState()
    s.apply(.insertTemplate(.superscript))
    let half = Item.template(Template(.fraction, [Slot(text: "1"), Slot(text: "2")]))
    let ok = s.insert(items: [half])
    #expect(ok)
    let sup = s.equation.root.items[0].template!
    #expect(sup.slots[0].items[0].template?.slots.map(\.size) == [.sub, .sub])
    #expect(s.cursor.index == 1)
    s.undo()
    #expect(s.equation.root.items[0].template?.slots[0].isEmpty == true)
}

@Test func newCharFieldsRoundTripThroughJSON() throws {
    var eq = Equation()
    eq.root.items = [.char(Char("x", style: .user1, size: .user2, pointSize: 14, sizeSteps: -1,
                                font: FontChoice(family: "Courier", italic: true)))]
    let back = try EquationCodec.decode(EquationCodec.encode(eq))
    #expect(back == eq)
    // Old files without the fields still read.
    let old = Data(#"{"formatVersion":2,"root":{"items":[{"char":{"ch":"x"}}],"size":"full"}}"#.utf8)
    #expect(try EquationCodec.decode(old).root.items[0].char == Char("x"))
}

// MARK: Minus (#82)

@Test func typedHyphenIsAMinusInTheMathStyleOnly() {
    var s = typed("b-4")
    #expect(chars(s).map(\.scalar) == ["b", "\u{2212}", "4"])
    let r = s.currentSlot.resolved()
    #expect(r[1].style == .symbol)
    #expect(r[1].mathClass == .binary)
    // =-c: a unary minus after a relation.
    s = typed("=-c")
    #expect(chars(s)[1].scalar == "\u{2212}")
    #expect(s.currentSlot.resolved()[1].mathClass == .ordinary)
    // Text style keeps the hyphen.
    s = EditorState()
    s.applyStyle(.style(.text))
    s.insert(text: "a-b")
    #expect(chars(s).map(\.scalar) == ["a", "-", "b"])
}

@Test func savedMathStyleHyphenActsAsAMinus() {
    // Equations saved before #82 keep their "-"; it resolves like a minus and is drawn as one.
    let slot = Slot(text: "b-4")
    #expect(slot.resolved()[1] == ResolvedChar(style: .symbol, mathClass: .binary))
    #expect(AutoStyle.displayScalar(Char("-")) == "\u{2212}")
    #expect(AutoStyle.displayScalar(Char("-", style: .text)) == "-")
}

// #116: a MathType space is not a style context.
@Test(arguments: MathSpace.all)
func lettersAfterAMathSpaceKeepTheMathStyle(space: Unicode.Scalar) {
    var s = typed("e")
    s.apply(.insertChar(Char(space, style: .text))) // Ctrl+Space, Cmd+K 2, Spaces palette
    #expect(s.typingAttributes.style == .math)
    s.insert(text: "dx")
    #expect(chars(s).suffix(2) == [Char("d"), Char("x")])
    // After a move too.
    s.apply(.moveLeft)
    s.apply(.moveRight)
    s.apply(.insertChar(Char(space, style: .text)))
    s.insert(text: "q")
    #expect(chars(s).last == Char("q"))
    // At the start of a slot.
    var t = EditorState()
    t.apply(.insertChar(Char(space, style: .text)))
    t.insert(text: "a")
    #expect(chars(t).last == Char("a"))
}

@Test func lettersAfterAMathSpaceKeepATextStyle() {
    var s = EditorState()
    s.applyStyle(.style(.text))
    s.insert(text: "ab")
    s.apply(.insertChar(Char(MathSpace.thin, style: .text)))
    s.insert(text: "c")
    #expect(chars(s).last?.style == .text)
}
