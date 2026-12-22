// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathCore

private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }

private func matrixState(_ rows: Int, _ cols: Int) -> EditorState {
    // Each cell holds its own label, e.g. "a" "b" / "c" "d".
    var s = EditorState()
    s.apply(.insertTemplate(.matrix(rows: rows, columns: cols)))
    let letters = Array("abcdefghijklmnop")
    for k in 0..<(rows * cols) {
        s.insert(text: String(letters[k]))
        if k < rows * cols - 1 { s.apply(.nextSlot) }
    }
    return s
}

private func cells(_ s: EditorState) -> [String] {
    s.equation.root.items[0].template!.slots.map(\.linearText)
}

// MARK: Big operators

@Test func bigOperatorSlotsAreOperandLowerUpper() {
    #expect(TemplateKind.bigOperator(.sum, .underOver).slotSizes(in: .full) == [.full, .sub, .sub])
    #expect(TemplateKind.bigOperator(.sum, .sub).slotSizes(in: .full) == [.full, .sub])
    #expect(TemplateKind.bigOperator(.integral, .none).slotSizes(in: .full) == [.full])
    #expect(TemplateKind.bigOperator(.product, .subSup).slotSizes(in: .sub) == [.sub, .subSub, .subSub])
}

@Test func sumTabOrderIsOperandThenLimits() {
    var s = EditorState()
    s.apply(.insertTemplate(.bigOperator(.sum, .underOver)))
    #expect(s.cursor == Cursor(path: path((0, 0)), index: 0))
    s.insert(text: "i")
    s.apply(.nextSlot)
    s.insert(text: "k")
    s.apply(.nextSlot)
    s.insert(text: "n")
    #expect(s.equation.linearText == "∑_(k)^(n)(i)")
    #expect(s.cursor.path == path((0, 2)))
    // Down from the upper limit goes to the lower limit, Up from the operand to the upper.
    s.apply(.moveDown)
    #expect(s.cursor.path == path((0, 1)))
    s.setCursor(Cursor(path: path((0, 0)), index: 0))
    s.apply(.moveUp)
    #expect(s.cursor.path == path((0, 2)))
}

@Test func selectionGoesIntoTheOperandAndTheCaretToTheLowerLimit() {
    var s = EditorState()
    s.insert(text: "xy")
    s.apply(.selectLeft); s.apply(.selectLeft)
    s.apply(.insertTemplate(.bigOperator(.integral, .subSup)))
    #expect(s.equation.linearText == "∫_()^()(xy)")
    #expect(s.cursor.path == path((0, 1)))
}

// MARK: Matrices

@Test func matrixTabGoesThroughCellsRowByRow() {
    var s = EditorState()
    s.apply(.insertTemplate(.matrix(rows: 2, columns: 2)))
    var seen = [s.cursor.path]
    for _ in 0..<3 { s.apply(.nextSlot); seen.append(s.cursor.path) }
    #expect(seen == [path((0, 0)), path((0, 1)), path((0, 2)), path((0, 3))])
    s.apply(.moveUp)
    #expect(s.cursor.path == path((0, 1)))
    s.apply(.moveUp)
    #expect(s.cursor.path == path((0, 1)), "no row above")
}

@Test func addRowsAndColumnsAroundTheCurrentCell() {
    var s = matrixState(2, 2) // a b / c d, caret in d
    do { let ok = s.apply(.matrix(.addRowAbove)); #expect(ok) }
    #expect(s.equation.root.items[0].template!.kind == .matrix(rows: 3, columns: 2))
    #expect(cells(s) == ["a", "b", "", "", "c", "d"])
    #expect(s.cursor.path == path((0, 3)), "caret in the new row, same column")

    s = matrixState(2, 2)
    s.setCursor(Cursor(path: path((0, 0)), index: 1)) // in a
    s.apply(.matrix(.addRowBelow))
    #expect(cells(s) == ["a", "b", "", "", "c", "d"])
    #expect(s.cursor.path == path((0, 2)))

    s = matrixState(2, 2)
    s.setCursor(Cursor(path: path((0, 0)), index: 1))
    s.apply(.matrix(.addColumnLeft))
    #expect(s.equation.root.items[0].template!.kind == .matrix(rows: 2, columns: 3))
    #expect(cells(s) == ["", "a", "b", "", "c", "d"])
    #expect(s.cursor.path == path((0, 0)))

    s = matrixState(2, 2)
    s.setCursor(Cursor(path: path((0, 0)), index: 1))
    s.apply(.matrix(.addColumnRight))
    #expect(cells(s) == ["a", "", "b", "c", "", "d"])
    #expect(s.cursor.path == path((0, 1)))
}

@Test func deleteRowAndColumn() {
    var s = matrixState(3, 3) // a b c / d e f / g h i
    s.setCursor(Cursor(path: path((0, 4)), index: 1)) // e
    do { let ok = s.apply(.matrix(.deleteRow)); #expect(ok) }
    #expect(cells(s) == ["a", "b", "c", "g", "h", "i"])
    #expect(s.cursor.path == path((0, 4)), "same row index, same column")
    do { let ok = s.apply(.matrix(.deleteColumn)); #expect(ok) }
    #expect(cells(s) == ["a", "c", "g", "i"])
    #expect(s.equation.root.items[0].template!.kind == .matrix(rows: 2, columns: 2))
    // A matrix keeps at least one row and one column.
    var one = matrixState(1, 1)
    do { let ok = one.apply(.matrix(.deleteRow)); #expect(!ok) }
    do { let ok = one.apply(.matrix(.deleteColumn)); #expect(!ok) }
    // Undo puts the row back.
    do { let ok = s.undo(); #expect(ok) }
    #expect(cells(s) == ["a", "b", "c", "g", "h", "i"])
}

@Test func columnAlignmentsMoveWithTheirColumns() {
    var s = matrixState(1, 2)
    s.setCursor(Cursor(path: path((0, 1)), index: 1))
    do { let ok = s.apply(.align(.right)); #expect(ok) }
    #expect(s.equation.root.items[0].template!.alignments == [.center, .right])
    s.setCursor(Cursor(path: path((0, 0)), index: 1))
    s.apply(.matrix(.addColumnLeft))
    #expect(s.equation.root.items[0].template!.alignments == [.center, .center, .right])
    s.setCursor(Cursor(path: path((0, 2)), index: 1))
    s.apply(.matrix(.deleteColumn))
    #expect(s.equation.root.items[0].template!.alignments.isEmpty, "all default again")
}

@Test func matrixEditsOutsideAMatrixDoNothing() {
    var s = EditorState()
    s.insert(text: "x")
    do { let ok = s.apply(.matrix(.addRowBelow)); #expect(!ok) }
    #expect(s.currentMatrixSize == nil)
}

@Test func resizeMatrixKeepsTheTopLeftCells() {
    var s = matrixState(2, 2)
    #expect(s.currentMatrixSize! == (2, 2))
    do { let ok = s.apply(.resizeMatrix(rows: 3, columns: 1)); #expect(ok) }
    #expect(cells(s) == ["a", "c", ""])
    #expect(s.cursor.path == path((0, 1)), "caret in the cell nearest to the old one")
    do { let ok = s.apply(.resizeMatrix(rows: 3, columns: 1)); #expect(!ok, "same size") }
}

@Test func editsInANestedCellUseTheInnermostMatrix() {
    var s = EditorState()
    s.apply(.insertTemplate(.matrix(rows: 1, columns: 2)))
    s.apply(.insertTemplate(.fraction))
    s.insert(text: "1")
    #expect(s.currentMatrixSize! == (1, 2))
    s.apply(.matrix(.addRowBelow))
    #expect(s.equation.root.items[0].template!.kind == .matrix(rows: 2, columns: 2))
    #expect(s.cursor.path == path((0, 2)))
}

// MARK: Piles

@Test func returnMakesAPileAndSplitsLines() {
    var s = EditorState()
    s.insert(text: "ab")
    s.apply(.moveLeft)
    do { let ok = s.apply(.newLine); #expect(ok) }
    // The slot became one pile: "a" / "b"; the caret is at the start of line 2.
    let pile = s.equation.root.items[0].template!
    #expect(pile.kind == .pile)
    #expect(pile.slots.map(\.linearText) == ["a", "b"])
    #expect(s.cursor == Cursor(path: path((0, 1)), index: 0))
    // Return in a pile line adds a line after it.
    s.apply(.moveEnd)
    s.apply(.newLine)
    s.insert(text: "c")
    #expect(s.equation.linearText == "{a;b;c}")
    #expect(s.equation.root.items.count == 1, "no pile in a pile")
}

@Test func backspaceAtALineStartJoinsLines() {
    var s = EditorState()
    s.insert(text: "a")
    s.apply(.newLine); s.insert(text: "b")
    s.apply(.newLine); s.insert(text: "c")
    s.apply(.moveHome)
    do { let ok = s.apply(.deleteBackward); #expect(ok) }
    #expect(s.equation.linearText == "{a;bc}")
    #expect(s.cursor == Cursor(path: path((0, 1)), index: 1))
    // Joining the last two lines removes the pile.
    s.apply(.moveHome)
    s.apply(.deleteBackward)
    #expect(s.equation.linearText == "abc")
    #expect(s.cursor == Cursor(path: .root, index: 1))
}

@Test func returnInATemplateSlotMakesAPileThere() {
    var s = EditorState()
    s.apply(.insertTemplate(.fraction))
    s.insert(text: "x")
    s.apply(.newLine)
    s.insert(text: "y")
    #expect(s.equation.linearText == "({x;y})/()")
    do { let ok = s.undo(); #expect(ok) }
    do { let ok = s.undo(); #expect(ok) }
    #expect(s.equation.linearText == "(x)/()")
}

@Test func alignSetsThePileAlignment() {
    var s = EditorState()
    s.insert(text: "a")
    s.apply(.newLine)
    #expect(s.equation.root.items[0].template!.alignment() == .left)
    do { let ok = s.apply(.align(.center)); #expect(ok) }
    #expect(s.equation.root.items[0].template!.alignment() == .center)
    do { let ok = s.apply(.align(.center)); #expect(!ok, "no change") }
    var plain = EditorState()
    do { let ok = plain.apply(.align(.right)); #expect(!ok, "no pile or matrix") }
}

// MARK: Embellishments

@Test func embellishmentGoesOnTheCharacterLeftOfTheCaret() {
    var s = EditorState()
    s.insert(text: "xy")
    s.apply(.moveLeft)
    do { let ok = s.apply(.embellish(.prime)); #expect(ok) }
    #expect(s.equation.root.items[0].char?.embellishments == [.prime])
    #expect(s.equation.root.items[1].char?.embellishments == [])
    do { let ok = s.apply(.embellish(.dot)); #expect(ok) }
    #expect(s.equation.root.items[0].char?.embellishments == [.prime, .dot])
    #expect(s.equation.linearText == "x′{dot}y")
    do { let ok = s.apply(.removeEmbellishments); #expect(ok) }
    #expect(s.equation.root.items[0].char?.embellishments == [])
    do { let ok = s.apply(.removeEmbellishments); #expect(!ok, "nothing to remove") }
    s.apply(.moveHome)
    do { let ok = s.apply(.embellish(.hat)); #expect(!ok, "no character on the left") }
}

@Test func embellishmentOnASelectionMarksEachCharacter() {
    var s = EditorState()
    s.insert(text: "ab")
    s.apply(.selectLeft); s.apply(.selectLeft)
    do { let ok = s.apply(.embellish(.overBar)); #expect(ok) }
    #expect(s.equation.root.items.compactMap(\.char).map(\.embellishments) == [[.overBar], [.overBar]])
}

@Test func embellishmentDoesNotGoOnATemplate() {
    var s = EditorState()
    s.apply(.insertTemplate(.squareRoot))
    s.insert(text: "x")
    s.apply(.moveRight)
    do { let ok = s.apply(.embellish(.prime)); #expect(!ok) }
}

// MARK: JSON

private let everyM4Kind: [TemplateKind] = [
    .fence(open: "\u{27E8}", close: "\u{27E9}"), .fence(open: "{", close: nil), .fence(open: nil, close: "\u{2016}"),
    .bar(.overDouble), .bar(.strikeX), .accent(.overRightArrow), .accent(.underBrace),
    .labeledArrow(.harpoons, .both), .labeledArrow(.right, .upper), .matrix(rows: 2, columns: 3), .pile,
    .box([.top, .left]), .limit(.under), .limit(.over), .limit(.overUnder),
    .braKet, .reducedDiagonalFraction, .longDivision, .longDivisionWithQuotient,
    .leftSuperscript, .leftSubscript, .leftSubSuperscript,
] + OperatorLimits.allCases.map { TemplateKind.largeOperator($0) } + BigOperator.allCases.flatMap { op in Limits.allCases.map { TemplateKind.bigOperator(op, $0) } }

@Test func everyM4TemplateSurvivesTheJSONRoundTrip() throws {
    var root = Slot()
    for (k, kind) in everyM4Kind.enumerated() {
        var t = Template(kind)
        t.slots[0] = Slot(text: "x\(k)", size: t.slots[0].size)
        if kind == .pile { t.alignments = [.right] }
        if case .matrix = kind { t.alignments = [.left, .center, .right] }
        root.items.append(.template(t))
    }
    root.items.append(.char(Char("v", embellishments: [.rightArrow, .prime])))
    let eq = Equation(root: root)
    let data = try EquationCodec.encode(eq)
    #expect(try EquationCodec.decode(data) == eq)
    let json = String(decoding: data, as: UTF8.self)
    #expect(json.contains(#""formatVersion":6"#))
    #expect(json.contains(#"{"close":"‖","kind":"fence""#), "a missing side is not written")
    #expect(json.contains(#""emb":["rightArrow","prime"]"#))
}

@Test func version2TemplatesStillRead() throws {
    let json = Data(#"{"formatVersion":2,"root":{"items":[{"template":{"kind":"parentheses","slots":[{"items":[{"char":{"ch":"x"}}],"size":"full"}]}}],"size":"full"}}"#.utf8)
    let eq = try EquationCodec.decode(json)
    #expect(eq.root.items[0].template?.kind == .parentheses)
    #expect(eq.formatVersion == 2)
}

@Test func badM4TemplatesAreRejected() {
    let wrongCells = Data(#"{"formatVersion":3,"root":{"items":[{"template":{"kind":"matrix","rows":2,"columns":2,"slots":[{"items":[],"size":"full"}]}}],"size":"full"}}"#.utf8)
    #expect(throws: DecodingError.self) { try EquationCodec.decode(wrongCells) }
    let emptyPile = Data(#"{"formatVersion":3,"root":{"items":[{"template":{"kind":"pile","slots":[]}}],"size":"full"}}"#.utf8)
    #expect(throws: DecodingError.self) { try EquationCodec.decode(emptyPile) }
    let unknown = Data(#"{"formatVersion":3,"root":{"items":[{"template":{"kind":"hologram","slots":[]}}],"size":"full"}}"#.utf8)
    #expect(throws: DecodingError.self) { try EquationCodec.decode(unknown) }
    let noLimits = Data(#"{"formatVersion":3,"root":{"items":[{"template":{"kind":"bigOperator","operator":"sum","slots":[{"items":[],"size":"full"}]}}],"size":"full"}}"#.utf8)
    #expect(throws: DecodingError.self) { try EquationCodec.decode(noLimits) }
}
