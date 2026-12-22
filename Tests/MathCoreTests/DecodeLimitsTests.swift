// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathCore

/// Untrusted payloads must fail to decode, not crash or hang (#73).
private typealias L = EquationCodec.Limits

private func decode(_ eq: Equation) throws -> Equation {
    try EquationCodec.decode(try EquationCodec.encode(eq))
}

private func matrixJSON(rows: Int, columns: Int, slots: Int = 0) -> Data {
    let s = Array(repeating: #"{"items":[],"size":"full"}"#, count: slots).joined(separator: ",")
    return Data(#"{"formatVersion":4,"root":{"size":"full","items":[{"template":{"kind":"matrix","rows":\#(rows),"columns":\#(columns),"slots":[\#(s)]}}]}}"#.utf8)
}

/// A matrix whose rows * columns overflows Int must be rejected, not crash the decoder.
@Test func matrixSizeOverflowIsRejectedNotACrash() {
    let json = #"{"formatVersion":4,"root":{"size":"full","items":[{"template":{"kind":"matrix","rows":4611686018427387904,"columns":4,"slots":[]}}]}}"#
    #expect(throws: (any Error).self) { try EquationCodec.decode(Data(json.utf8)) }
}

@Test func matrixSlotCountDoesNotOverflow() {
    #expect(!TemplateKind.matrix(rows: Int.max, columns: 2).accepts(slotCount: 0))
    #expect(!TemplateKind.matrix(rows: -1, columns: -1).accepts(slotCount: 1))
    #expect(TemplateKind.matrix(rows: Int.max, columns: 2).slotCount == 0)
}

@Test func matrixAtTheSideLimitDecodes() throws {
    let n = L.maxMatrixSide
    let eq = try EquationCodec.decode(matrixJSON(rows: n, columns: n, slots: n * n))
    #expect(eq.root.items.first?.template?.kind == .matrix(rows: n, columns: n))
}

@Test(arguments: [(L.maxMatrixSide + 1, 1), (1, L.maxMatrixSide + 1), (0, 1), (1, 0), (-1, -1)])
func matrixOutsideTheSideLimitIsRejected(rows: Int, columns: Int) {
    let slots = max(0, rows) * max(0, columns)
    #expect(throws: DecodingError.self) { try EquationCodec.decode(matrixJSON(rows: rows, columns: columns, slots: slots)) }
}

/// `depth` square roots inside each other.
private func nested(_ depth: Int) -> Equation {
    var slot = Slot(text: "x")
    for _ in 0..<depth { slot = Slot(items: [.template(Template(.squareRoot, [slot]))]) }
    return Equation(root: slot)
}

@Test func nestingAtTheDepthLimitDecodes() throws {
    #expect(try decode(nested(L.maxDepth)) == nested(L.maxDepth))
}

@Test func nestingOverTheDepthLimitIsRejected() {
    #expect(throws: EquationCodec.Error.self) { try decode(nested(L.maxDepth + 1)) }
}

/// Deep JSON is rejected before the decoder recurses into it.
@Test func deepJSONIsRejectedBeforeDecoding() {
    let deep = String(repeating: "[", count: 200_000) + String(repeating: "]", count: 200_000)
    #expect(throws: EquationCodec.Error.tooLarge("nesting")) { try EquationCodec.decode(Data(deep.utf8)) }
}

@Test func bracketsInsideStringsDoNotCountAsNesting() {
    #expect(EquationCodec.jsonDepth(Data(#"{"a":"[[[[{{{\"[[["}"#.utf8)) == 1)
}

/// `n` characters in the root slot: n items plus the root slot.
private func chars(_ n: Int) -> Equation {
    Equation(root: Slot(items: Array(repeating: .char(Char("x")), count: n)))
}

@Test func itemsAtTheLimitDecode() throws {
    #expect(try decode(chars(L.maxItems - 1)).root.items.count == L.maxItems - 1)
}

@Test func itemsOverTheLimitAreRejected() {
    #expect(throws: EquationCodec.Error.self) { try decode(chars(L.maxItems)) }
}

/// Each matrix slot counts, so a 64 x 64 matrix of 64 x 64 matrices is over the limit.
@Test func slotsCountTowardTheItemLimit() throws {
    let n = L.maxMatrixSide
    let inner = Template(.matrix(rows: n, columns: n), Array(repeating: Slot(), count: n * n))
    let cells = Array(repeating: Slot(items: [.template(inner)]), count: 16)
    let outer = Template(.matrix(rows: 4, columns: 4), cells)
    let eq = Equation(root: Slot(items: [.template(outer)]))
    #expect(throws: EquationCodec.Error.self) { try decode(eq) }
}

private func padded(_ eq: Equation, to bytes: Int) throws -> Data {
    var data = try EquationCodec.encode(eq)
    data.append(Data(repeating: UInt8(ascii: " "), count: bytes - data.count))
    return data
}

@Test func payloadAtTheByteLimitDecodes() throws {
    let eq = Equation(root: Slot(text: "x"))
    #expect(try EquationCodec.decode(padded(eq, to: L.maxPayloadBytes)) == eq)
}

@Test func payloadOverTheByteLimitIsRejected() throws {
    let data = try padded(Equation(root: Slot(text: "x")), to: L.maxPayloadBytes + 1)
    #expect(throws: EquationCodec.Error.tooLarge("\(L.maxPayloadBytes + 1) bytes")) { try EquationCodec.decode(data) }
}

/// 96 levels overflow a test thread's stack inside JSONDecoder (#73).
@Test func deepTemplateNestingIsRejectedBeforeTheDecoderRecurses() {
    var s = #"{"items":[{"char":{"ch":"x"}}],"size":"full"}"#
    for _ in 0..<96 { s = #"{"items":[{"template":{"kind":"squareRoot","slots":[\#(s)]}}],"size":"full"}"# }
    let data = Data(#"{"formatVersion":4,"root":\#(s)}"#.utf8)
    #expect(throws: EquationCodec.Error.tooLarge("nesting")) { try EquationCodec.decode(data) }
}

// MARK: The editor keeps every equation inside the limits, so it can be edited again (#73).

/// Lets a mutating call sit inside `#expect`.
private func r(_ ok: Bool) -> Bool { ok }

/// Template nesting depth of `slot`.
private func depth(_ slot: Slot) -> Int {
    slot.items.compactMap(\.template).map { 1 + ($0.slots.map(depth).max() ?? 0) }.max() ?? 0
}

@MainActor
@Test func editorRefusesATemplatePastTheDepthLimit() throws {
    var s = EditorState()
    for _ in 0..<L.maxDepth { #expect(r(s.apply(.insertTemplate(.fraction)))) }
    #expect(depth(s.equation.root) == L.maxDepth)
    let before = s
    #expect(!r(s.apply(.insertTemplate(.fraction))))
    #expect(s == before)
    #expect(depth(s.equation.root) == L.maxDepth)
    #expect(try decode(s.equation) == s.equation) // on the main thread
}

@Test func editorRefusesAPasteOverTheItemLimit() {
    var s = EditorState()
    #expect(!r(s.insert(items: Array(repeating: .char(Char("x")), count: L.maxItems))))
    #expect(s.equation.root.items.isEmpty)
    #expect(r(s.insert(items: Array(repeating: .char(Char("x")), count: L.maxItems - 1))))
    #expect(!r(s.apply(.insert("y"))))
    #expect(s.equation.root.items.count == L.maxItems - 1)
}

@Test func editorRefusesAMatrixRowPastTheSideLimit() {
    var s = EditorState()
    #expect(r(s.apply(.insertTemplate(.matrix(rows: L.maxMatrixSide - 1, columns: 1)))))
    #expect(r(s.apply(.matrix(.addRowBelow))))
    #expect(s.currentMatrixSize?.rows == L.maxMatrixSide)
    #expect(!r(s.apply(.matrix(.addRowBelow))))
    #expect(!r(s.apply(.resizeMatrix(rows: L.maxMatrixSide + 1, columns: 1))))
    #expect(s.currentMatrixSize?.rows == L.maxMatrixSide)
}

/// Few items, many bytes: a long font family name on each character.
@Test func fitsCountsBytesNotOnlyItems() throws {
    var c = Char("x")
    c.font = FontChoice(family: String(repeating: "F", count: 500))
    let eq = Equation(root: Slot(items: Array(repeating: .char(c), count: 3_000)))
    #expect(try EquationCodec.encode(eq).count > L.maxPayloadBytes)
    #expect(!EquationCodec.fits(eq))
    #expect(EquationCodec.fits(chars(L.maxItems - 1)))
}

// #510: a number over a limit becomes the largest one: the equation opens, and nothing traps.

private func decodeChar(_ json: String) throws -> Char? {
    try EquationCodec.decode(Data(#"{"formatVersion":6,"root":{"size":"full","items":[{"char":{"ch":"x",\#(json)}}]}}"#.utf8))
        .root.items.first?.char
}

@Test func sizesOverTheLimitsAreTheLargestOnes() throws {
    #expect(try decodeChar(#""pointSize":1e300"#)?.pointSize == 1000)
    let small = try #require(try decodeChar(#""pointSize":-1e300"#))
    #expect(SizeTable().points(for: small, in: .full) == 1)
    #expect(try decodeChar(#""pointSize":10.5"#)?.pointSize == 10.5)
    #expect(try decodeChar(#""sizeSteps":9223372036854775807"#)?.sizeSteps == 10_000)
    #expect(try decodeChar(#""sizeSteps":-9223372036854775808"#)?.sizeSteps == -10_000)
    let pile = #"{"formatVersion":6,"root":{"size":"full","items":[{"template":{"kind":"pile","slots":[{"size":"full","items":[]},{"size":"full","items":[],"lineSpacing":1e300}]}}]}}"#
    #expect(try EquationCodec.decode(Data(pile.utf8)).root.items.first?.template?.slots.map(\.lineSpacing) == [nil, 10_000])
}

@MainActor
@Test func largerStopsAtTheLastStep() throws {
    var s = EditorState(equation: chars(1))
    #expect(r(s.selectAll()))
    var c = Char("x")
    c.sizeSteps = Int.max
    // An equation that did not come from the reader.
    s = EditorState(equation: Equation(root: Slot(items: [.char(c)])))
    #expect(SizeTable().points(for: c, in: .full) == SizeTable.maximumPoints)
    s = EditorState(equation: chars(1))
    #expect(r(s.selectAll()))
    for _ in 0..<3 { #expect(r(s.stepSize(by: 10_000 - 1))) }
    #expect(s.equation.root.items.first?.char?.sizeSteps == 10_000)
    #expect(try decode(s.equation) == s.equation)
}

/// A nudge stops where the reader stops, so the equation can be opened again.
@Test func aNudgeStopsAtTheLimitOfTheReader() throws {
    var s = EditorState(equation: chars(1))
    #expect(r(s.selectAll()))
    for _ in 0..<3 { #expect(r(s.apply(.nudge(dx: 9_000, dy: -9_000)))) }
    #expect(s.equation.root.items.first?.char?.nudge == Nudge(dx: 9_999, dy: -9_999))
    #expect(try decode(s.equation) == s.equation)
}

/// A long run of letters: the search for a function name looks only at the length of a name.
@Test func functionNamesInALongRunAreFound() {
    let run = String(repeating: "abxsinycosh", count: 20)
    let found = Slot(text: run).resolved()
    #expect(found.filter(\.endsFunction).count == 40)
    #expect(found.enumerated().filter { $0.element.style == .function }.map(\.offset).prefix(7) == [3, 4, 5, 7, 8, 9, 10])
}
