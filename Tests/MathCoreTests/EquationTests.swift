// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathCore

private func text(_ s: EditorState) -> String {
    String(String.UnicodeScalarView(s.currentSlot.items.map { $0.char!.scalar }))
}

private func typed(_ s: String) -> EditorState {
    var st = EditorState()
    st.insert(text: s)
    return st
}

// MARK: Edit commands

@Test func insertAddsAtCursorAndAdvances() {
    var s = typed("ac")
    s.apply(.moveLeft)
    do { let ok = s.apply(.insert("b")); #expect(ok) }
    #expect(text(s) == "abc")
    #expect(s.cursor.index == 2)
}

@Test func spaceIsIgnoredInMathStyle() {
    let s = typed("sin x + 2y = 3")
    #expect(text(s) == "sinx+2y=3")
    #expect(s.cursor.index == 9)
}

@Test func backspaceDeletesLeftOfCursor() {
    var s = typed("abc")
    s.apply(.moveLeft)
    do { let ok = s.apply(.deleteBackward); #expect(ok) }
    #expect(text(s) == "ac")
    #expect(s.cursor.index == 1)
    s.apply(.moveHome)
    do { let ok = s.apply(.deleteBackward); #expect(!ok) }
    #expect(text(s) == "ac")
}

@Test func deleteRemovesRightOfCursor() {
    var s = typed("abc")
    s.apply(.moveHome)
    do { let ok = s.apply(.deleteForward); #expect(ok) }
    #expect(text(s) == "bc")
    #expect(s.cursor.index == 0)
    s.apply(.moveEnd)
    do { let ok = s.apply(.deleteForward); #expect(!ok) }
    #expect(text(s) == "bc")
}

@Test func arrowsStopAtSlotEdges() {
    var s = typed("ab")
    do { let ok = s.apply(.moveRight); #expect(!ok) }
    do { let ok = s.apply(.moveLeft); #expect(ok) }
    do { let ok = s.apply(.moveLeft); #expect(ok) }
    #expect(s.cursor.index == 0)
    do { let ok = s.apply(.moveLeft); #expect(!ok) }
    do { let ok = s.apply(.moveRight); #expect(ok) }
    #expect(s.cursor.index == 1)
}

@Test func homeAndEnd() {
    var s = typed("abcd")
    s.apply(.moveLeft)
    do { let ok = s.apply(.moveHome); #expect(ok) }
    #expect(s.cursor.index == 0)
    do { let ok = s.apply(.moveHome); #expect(!ok) }
    do { let ok = s.apply(.moveEnd); #expect(ok) }
    #expect(s.cursor.index == 4)
    do { let ok = s.apply(.moveEnd); #expect(!ok) }
}

@Test func setCursorClamps() {
    var s = typed("ab")
    s.setCursor(index: 99)
    #expect(s.cursor.index == 2)
    s.setCursor(index: -3)
    #expect(s.cursor.index == 0)
}

// MARK: Auto style

private func styles(_ s: String) -> [Style] { Slot(text: s).resolved().map(\.style) }

@Test func lettersAreVariableDigitsAreNumber() {
    #expect(styles("x2") == [.variable, .number])
    #expect(styles("+=") == [.symbol, .symbol])
    #expect(styles("(") == [.text])
    #expect(styles("\u{3B1}\u{3A9}") == [.lcGreek, .ucGreek])
}

@Test(arguments: ["sin", "cos", "tan", "log", "ln", "exp", "lim", "max", "min"])
func functionNamesBecomeFunction(name: String) {
    #expect(styles(name) == Array(repeating: .function, count: name.count))
    let r = Slot(text: name).resolved()
    #expect(r.last?.endsFunction == true)
    #expect(r.dropLast().allSatisfy { !$0.endsFunction })
}

@Test func functionNameInsideLetterRun() {
    #expect(styles("sinx") == [.function, .function, .function, .variable])
    #expect(styles("xsin") == [.variable, .function, .function, .function])
    #expect(styles("si") == [.variable, .variable])
    #expect(styles("sinh") == [.function, .function, .function, .function])
}

@Test func functionStyleFollowsEdits() {
    var s = typed("sn")
    s.apply(.moveLeft)
    s.apply(.insert("i"))
    #expect(s.currentSlot.resolved().map(\.style) == [.function, .function, .function])
    s.apply(.moveEnd)
    s.apply(.deleteBackward)
    #expect(s.currentSlot.resolved().map(\.style) == [.variable, .variable])
}

@Test func explicitStyleIsKeptAndBreaksFunctionNames() {
    let slot = Slot(items: [.char(Char("s")), .char(Char("i", style: .text)), .char(Char("n"))])
    #expect(slot.resolved().map(\.style) == [.variable, .text, .variable])
}

@Test func leadingBinaryOperatorIsUnary() {
    let r = Slot(text: "+x+y").resolved().map(\.mathClass)
    #expect(r == [.ordinary, .ordinary, .binary, .ordinary])
    #expect(Slot(text: "x=+y").resolved()[2].mathClass == .ordinary)
}

// MARK: Sizes

@Test func sizeTableDefaultsFromSpec() {
    let t = SizeTable()
    #expect(t.points(.full) == 12)
    #expect(abs(t.points(.sub) - 6.96) < 1e-9)
    #expect(abs(t.points(.subSub) - 5.04) < 1e-9)
    #expect(t.points(.symbol) == 18)
    #expect(t.points(.subSymbol) == 12)
}

// MARK: JSON

@Test func equationJSONRoundTrip() throws {
    var eq = Equation(root: Slot(text: "sin x+2y=3\u{3B1}"))
    eq.root.items.append(.char(Char("v", style: .vectorMatrix, size: .sub)))
    let data = try EquationCodec.encode(eq)
    #expect(try EquationCodec.decode(data) == eq)
}

@Test func jsonShapeIsStable() throws {
    let eq = Equation(root: Slot(items: [.char(Char("x")), .char(Char("2", style: .text))]))
    let json = String(decoding: try EquationCodec.encode(eq), as: UTF8.self)
    #expect(json == #"{"formatVersion":6,"root":{"items":[{"char":{"ch":"x"}},{"char":{"ch":"2","style":"text"}}],"size":"full"}}"#)
}

@Test func newerFormatVersionIsRejected() {
    let json = Data(#"{"formatVersion":99,"root":{"items":[],"size":"full"}}"#.utf8)
    #expect(throws: EquationCodec.Error.unsupportedVersion(99)) { try EquationCodec.decode(json) }
}

@Test func badCharIsRejected() {
    let json = Data(#"{"formatVersion":1,"root":{"items":[{"char":{"ch":"ab"}}],"size":"full"}}"#.utf8)
    #expect(throws: DecodingError.self) { try EquationCodec.decode(json) }
}

@Test func slotPathRootOnly() {
    let eq = Equation(root: Slot(text: "x"))
    #expect(eq.slot(at: .root) == eq.root)
    #expect(eq.slot(at: SlotPath([.init(item: 0, slot: 0)])) == nil)
}
