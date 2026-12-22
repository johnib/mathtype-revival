// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathCore

// #164: Format > Align At = / Align At . / Align At Top / Center / Bottom, matrix row alignment.

private func p(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }

private func pileState(_ lines: String...) -> EditorState {
    var s = EditorState(equation: Equation(root: Slot(items: [.template(Template(.pile, lines.map { Slot(text: $0) }))])))
    s.setCursor(Cursor(path: p((0, 0)), index: 0))
    return s
}

private func matrix(_ s: EditorState) -> Template { s.equation.root.items[0].template! }

@Test func equalsSplitsBeforeTheFirstRelationOutsideTemplates() {
    #expect(Slot(text: "a+b=c=d").alignmentSplit(for: .equals) == 3)
    #expect(Slot(text: "x\u{2264}1").alignmentSplit(for: .equals) == 1, "any relation, ≤ too")
    #expect(Slot(text: "a+b").alignmentSplit(for: .equals) == 3, "none: the end of the line")
    // A relation inside a template does not count.
    let inner = Slot(items: [.template(Template(.parentheses, [Slot(text: "a=b")])), .char(Char("<")), .char(Char("c"))])
    #expect(inner.alignmentSplit(for: .equals) == 1)
    #expect(Slot(text: "3.14").alignmentSplit(for: .decimal) == 1)
    #expect(Slot(text: "314").alignmentSplit(for: .decimal) == 3, "no point: the end")
    #expect(Slot(text: "a=b").alignmentSplit(for: .left) == nil)
}

/// #542: the alignment mark is before the relation sign in a line with Align At =.
@Test func theAlignmentMarkIsTheSplitPoint() throws {
    let line = Slot(text: "x=1\u{2060}+b")
    #expect(line.alignmentSplit(for: .equals) == 3 && line.alignmentSplit(for: .decimal) == 6)
    let parts = try #require(line.alignmentParts(for: .equals))
    #expect(parts.before.linearText == "x=1" && parts.after.linearText == "+b", "the mark is in no part")
    #expect(Slot(text: "a=b").alignmentParts(for: .equals)?.after.linearText == "=b")
    #expect(Slot(text: "ab").alignmentParts(for: .equals)?.after.isEmpty == true && line.alignmentParts(for: .left) == nil)
}

@Test func alignAtEqualsAndDecimalSetThePileAlignment() {
    var s = pileState("a=b", "cc=d")
    do { let ok = s.apply(.align(.equals)); #expect(ok) }
    #expect(matrix(s).alignment() == .equals)
    do { let ok = s.apply(.align(.decimal)); #expect(ok) }
    #expect(matrix(s).alignment() == .decimal)
}

@Test func verticalAlignSetsTheInnermostPileOrMatrix() {
    var s = pileState("a", "b")
    #expect(matrix(s).verticalAlignment == .center)
    do { let ok = s.apply(.verticalAlign(.top)); #expect(ok) }
    #expect(matrix(s).verticalAlignment == .top)
    do { let ok = s.apply(.verticalAlign(.top)); #expect(!ok, "no change") }
    do { let ok = s.undo(); #expect(ok) }
    #expect(matrix(s).verticalAlignment == .center)
    var m = EditorState()
    m.apply(.insertTemplate(.matrix(rows: 2, columns: 2)))
    do { let ok = m.apply(.verticalAlign(.bottom)); #expect(ok) }
    #expect(matrix(m).verticalAlignment == .bottom)
    var plain = EditorState()
    do { let ok = plain.apply(.verticalAlign(.top)); #expect(!ok, "no pile or matrix") }
}

@Test func rowAlignmentsMoveWithTheirRows() {
    var s = EditorState()
    s.apply(.insertTemplate(.matrix(rows: 2, columns: 1)))
    do { let ok = s.apply(.setRowAlignment(.top)); #expect(ok) }
    #expect(matrix(s).rowAlignments == [.top, .top])
    s.setCursor(Cursor(path: p((0, 0)), index: 0))
    s.apply(.matrix(.addRowAbove))
    #expect(matrix(s).rowAlignments == [.baseline, .top, .top])
    s.apply(.matrix(.deleteRow))
    #expect(matrix(s).rowAlignments == [.top, .top])
    s.apply(.resizeMatrix(rows: 3, columns: 1))
    #expect(matrix(s).rowAlignments == [.top, .top, .baseline])
    do { let ok = s.apply(.setRowAlignment(.baseline)); #expect(ok) }
    #expect(matrix(s).rowAlignments.isEmpty, "all default again")
}

@Test func newAlignmentsRoundTripAndDefaultsAreNotWritten() throws {
    let t = Template(.matrix(rows: 2, columns: 2), (0..<4).map { _ in Slot(text: "1.5") },
                     alignments: [.decimal, .equals], verticalAlignment: .top, rowAlignments: [.bottom, .top])
    let eq = Equation(root: Slot(items: [.template(t)]))
    let data = try EquationCodec.encode(eq)
    #expect(try EquationCodec.decode(data) == eq)
    let json = String(decoding: data, as: UTF8.self)
    #expect(json.contains(#""valign":"top""#) && json.contains(#""rowAlign":["bottom","top"]"#))
    #expect(json.contains(#""align":["decimal","equals"]"#))
    let plain = try EquationCodec.encode(Equation(root: Slot(items: [.template(Template(.pile))])))
    #expect(!String(decoding: plain, as: UTF8.self).contains("valign"))
    #expect(!String(decoding: plain, as: UTF8.self).contains("rowAlign"))
    // A version 4 file still reads, with the defaults.
    let v4 = Data(#"{"formatVersion":4,"root":{"size":"full","items":[{"template":{"kind":"pile","slots":[{"size":"full","items":[]}]}}]}}"#.utf8)
    let old = try EquationCodec.decode(v4).root.items[0].template!
    #expect(old.verticalAlignment == .center && old.rowAlignments.isEmpty)
    #expect(Equation.currentFormatVersion == 6)
}

// MARK: #164: Matrix dialog, equal widths / heights, partition lines

@Test func partitionLinesMoveWithTheirRowsAndColumns() {
    var t = Template(.matrix(rows: 2, columns: 2), (0..<4).map { _ in Slot() })
    t.columnLines = [.solid]
    t.rowLines = [.dashed]
    var s = EditorState(equation: Equation(root: Slot(items: [.template(t)])))
    s.setCursor(Cursor(path: p((0, 0)), index: 0))
    s.apply(.matrix(.addColumnLeft))
    #expect(matrix(s).columnLines == [.none, .solid], "the new boundary has no line")
    s.apply(.matrix(.addRowBelow))
    #expect(matrix(s).rowLines == [.dashed, .none], "the line stays under row 0; the new boundary has none")
    s.apply(.matrix(.deleteColumn))
    #expect(matrix(s).columnLines == [.solid])
    s.apply(.resizeMatrix(rows: 1, columns: 2))
    #expect(matrix(s).rowLines.isEmpty && matrix(s).columnLines == [.solid])
    s.apply(.resizeMatrix(rows: 1, columns: 1))
    #expect(matrix(s).columnLines.isEmpty, "no boundary: no line")
}

@Test func matrixLineCyclesAndNormalizes() {
    #expect(MatrixLine.none.next == .solid && MatrixLine.solid.next == .dashed)
    #expect(MatrixLine.dashed.next == .dotted && MatrixLine.dotted.next == MatrixLine.none)
    #expect(Template.normalized([.none, .none], count: 2) == [])
    #expect(Template.normalized([.solid], count: 3) == [.solid, .none, .none])
    #expect(Template.normalized([.solid, .dashed, .dotted], count: 1) == [.solid])
}

@Test func matrixFormatRoundTripsAndDefaultsAreNotWritten() throws {
    var t = Template(.matrix(rows: 2, columns: 2), (0..<4).map { _ in Slot(text: "1") })
    t.equalColumnWidths = true
    t.equalRowHeights = true
    t.columnLines = [.dotted]
    t.rowLines = [.solid]
    let eq = Equation(root: Slot(items: [.template(t)]))
    let data = try EquationCodec.encode(eq)
    #expect(try EquationCodec.decode(data) == eq)
    let json = String(decoding: data, as: UTF8.self)
    #expect(json.contains(#""equalColumns":true"#) && json.contains(#""equalRows":true"#))
    #expect(json.contains(#""columnLines":["dotted"]"#) && json.contains(#""rowLines":["solid"]"#))
    let plain = String(decoding: try EquationCodec.encode(Equation(root: Slot(items: [.template(Template(.matrix(rows: 2, columns: 2)))]))), as: UTF8.self)
    for key in ["equalColumns", "equalRows", "columnLines", "rowLines"] { #expect(!plain.contains(key)) }
}
