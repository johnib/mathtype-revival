// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import MathCore

private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }

/// Runs commands; `type` strings are typed character by character.
private enum Op { case type(String), cmd(EditCommand), tpl(TemplateKind) }

private func run(_ ops: [Op], on start: EditorState = EditorState()) -> EditorState {
    var s = start
    for op in ops {
        switch op {
        case .type(let t): s.insert(text: t)
        case .cmd(let c): s.apply(c)
        case .tpl(let k): s.apply(.insertTemplate(k))
        }
    }
    return s
}

/// x, Cmd+E, 2, Right, +, Cmd+F, 1, Tab, 2, Right, +, Cmd+R, y — the on-screen check.
private let demo: [Op] = [.type("x"), .tpl(.superscript), .type("2"), .cmd(.moveRight), .type("+"),
                          .tpl(.fraction), .type("1"), .cmd(.nextSlot), .type("2"), .cmd(.moveRight),
                          .type("+"), .tpl(.squareRoot), .type("y")]

// MARK: Model and slot order

@Test func demoSequenceBuildsNestedTemplates() {
    let s = run(demo)
    #expect(s.equation.linearText == "x^(2)+(1)/(2)+√(y)")
    #expect(s.cursor == Cursor(path: path((5, 0)), index: 1))
}

@Test func slotPathsAreDepthFirst() {
    // (a/b)^(c) + root3(x): root, fence, num, den, sup, radicand, index.
    var s = EditorState()
    s.apply(.insertTemplate(.parentheses))
    s.apply(.insertTemplate(.fraction))
    s.insert(text: "a")
    s.apply(.moveDown)
    s.insert(text: "b")
    s.apply(.moveRight); s.apply(.moveRight)
    #expect(s.cursor == Cursor(path: .root, index: 1))
    s.apply(.insertTemplate(.superscript))
    s.insert(text: "c")
    s.apply(.moveRight)
    s.insert(text: "+")
    s.apply(.insertTemplate(.nthRoot))
    s.insert(text: "x")
    let expected = [SlotPath.root, path((0, 0)), path((0, 0), (0, 0)), path((0, 0), (0, 1)),
                    path((1, 0)), path((3, 0)), path((3, 1))]
    #expect(s.equation.slotPaths == expected)
}

// MARK: Tab (#83): next slot of the current template, then out of it

@Test func tabFromASuperscriptInANumeratorStaysInTheNumerator() {
    // Cmd+F, p, Cmd+E 2, Tab, +1: MathType puts +1 after p² in the numerator.
    let s = run([.tpl(.fraction), .type("p"), .tpl(.superscript), .type("2"), .cmd(.nextSlot), .type("+1")])
    #expect(s.equation.linearText == "(p^(2)+1)/()")
    #expect(s.cursor.path == path((0, 0)))
}

@Test func tabOutOfParenthesesThenToTheDenominator() {
    // Cmd+F, Cmd+9 n+1 Tab, Cmd+9 n+2 Tab, Tab, 2: (n+1)(n+2)/2.
    let s = run([.tpl(.fraction), .tpl(.parentheses), .type("n+1"), .cmd(.nextSlot),
                 .tpl(.parentheses), .type("n+2"), .cmd(.nextSlot), .cmd(.nextSlot), .type("2")])
    #expect(s.equation.linearText == "((n+1)(n+2))/(2)")
}

@Test func tabInANumeratorAfterAScriptGoesToTheDenominator() {
    // Cmd+F, b, Cmd+E 2, Right, -4ac, Tab: the denominator, not back into b's superscript.
    let s = run([.tpl(.fraction), .type("b"), .tpl(.superscript), .type("2"), .cmd(.moveRight),
                 .type("-4ac"), .cmd(.nextSlot)])
    #expect(s.cursor == Cursor(path: path((0, 1)), index: 0))
}

@Test func tabInASummandGoesToTheLowerLimit() {
    // Sum, i, Cmd+E 2, Right, Tab: the lower limit, not back into i's superscript.
    let s = run([.tpl(.bigOperator(.sum, .underOver)), .type("i"), .tpl(.superscript), .type("2"),
                 .cmd(.moveRight), .cmd(.nextSlot), .type("i=1"), .cmd(.nextSlot), .type("n"),
                 .cmd(.nextSlot), .type("+1")])
    #expect(s.equation.linearText == "∑_(i=1)^(n)(i^(2))+1")
    #expect(s.cursor == Cursor(path: .root, index: 3))
}

@Test func tabLeavesASubscriptRightAfterIt() {
    // Caret after x in x=(1)/(2), Cmd+L 1,2, Tab: back after x₁,₂, not into a later slot.
    var s = run([.type("x="), .tpl(.fraction), .type("1"), .cmd(.nextSlot), .type("2")])
    s.setCursor(Cursor(path: .root, index: 1))
    s.apply(.insertTemplate(.subscript))
    s.insert(text: "1,2")
    s.apply(.nextSlot)
    #expect(s.cursor == Cursor(path: .root, index: 2))
    s.insert(text: "y")
    #expect(s.equation.linearText == "x_(1,2)y=(1)/(2)")
}

@Test func tabInTheTopSlotCyclesToTheFirstSlot() {
    // Issue case 6: at the end of the main line Tab goes around through all the slots (M5 p.16):
    // to the end of the first slot of the equation, not to a later nested slot.
    var s = run([.type("x"), .tpl(.subscript), .type("i"), .cmd(.moveRight), .type("+"),
                 .tpl(.fraction), .type("1"), .cmd(.nextSlot), .type("2"), .cmd(.nextSlot), .type("y")])
    #expect(s.cursor == Cursor(path: .root, index: 5))
    s.apply(.nextSlot)
    #expect(s.cursor == Cursor(path: path((1, 0)), index: 1))
    // Shift+Tab from the top slot wraps the other way: the end of the last slot.
    s.setCursor(Cursor(path: .root, index: 0))
    s.apply(.previousSlot)
    #expect(s.cursor == Cursor(path: path((3, 1)), index: 1))
    // A full cycle: every slot, then the top slot just after each template, then around.
    s.setCursor(Cursor(path: .root, index: 5))
    var seen: [Cursor] = []
    for _ in 0..<6 { s.apply(.nextSlot); seen.append(s.cursor) }
    #expect(seen == [Cursor(path: path((1, 0)), index: 1), Cursor(path: .root, index: 2),
                     Cursor(path: path((3, 0)), index: 1), Cursor(path: path((3, 1)), index: 1),
                     Cursor(path: .root, index: 4), Cursor(path: path((1, 0)), index: 1)])
    // Shift+Tab walks the same stops backwards.
    var back: [Cursor] = []
    for _ in 0..<5 { s.apply(.previousSlot); back.append(s.cursor) }
    #expect(back == [Cursor(path: .root, index: 1), Cursor(path: path((3, 1)), index: 1),
                     Cursor(path: path((3, 0)), index: 1), Cursor(path: .root, index: 3),
                     Cursor(path: path((1, 0)), index: 1)])
    // No templates: nothing to go to.
    var plain = run([.type("x+1")])
    let moved = plain.apply(.nextSlot)
    #expect(!moved)
}

@Test func shiftTabMirrorsTab() {
    // From the denominator: the end of the numerator; from the numerator: just before the fraction.
    var s = run([.type("a"), .tpl(.fraction), .type("12"), .cmd(.nextSlot), .type("3")])
    s.apply(.previousSlot)
    #expect(s.cursor == Cursor(path: path((1, 0)), index: 2))
    s.apply(.previousSlot)
    #expect(s.cursor == Cursor(path: .root, index: 1))
    // Tab from the denominator: just after the fraction.
    s.setCursor(Cursor(path: path((1, 1)), index: 0))
    s.apply(.nextSlot)
    #expect(s.cursor == Cursor(path: .root, index: 2))
}

@Test func tabClearsTheSelection() {
    var s = run([.tpl(.fraction), .type("ab")])
    s.apply(.selectLeft)
    #expect(s.selection != nil)
    s.apply(.nextSlot)
    #expect(s.selection == nil)
    #expect(s.cursor == Cursor(path: path((0, 1)), index: 0))
}

@Test func slotSizesFollowTheParent() {
    #expect(TemplateKind.fraction.slotSizes(in: .full) == [.full, .full])
    #expect(TemplateKind.reducedFraction.slotSizes(in: .full) == [.sub, .sub])
    #expect(TemplateKind.superscript.slotSizes(in: .full) == [.sub])
    #expect(TemplateKind.superscript.slotSizes(in: .sub) == [.subSub])
    #expect(TemplateKind.superscript.slotSizes(in: .subSub) == [.subSub]) // floor
    #expect(TemplateKind.nthRoot.slotSizes(in: .full) == [.full, .sub])
    // A superscript inside a superscript is Sub-sub.
    let s = run([.type("x"), .tpl(.superscript), .type("y"), .tpl(.superscript), .type("z")])
    #expect(s.equation.slot(at: path((1, 0)))?.size == .sub)
    #expect(s.equation.slot(at: path((1, 0), (1, 0)))?.size == .subSub)
}

@Test func slotLookupRejectsBadPaths() {
    let s = run(demo)
    #expect(s.equation.slot(at: path((0, 0))) == nil) // item 0 is a char
    #expect(s.equation.slot(at: path((3, 2))) == nil) // a fraction has 2 slots
    #expect(s.equation.slot(at: path((9, 0))) == nil)
    #expect(s.equation.slot(at: path((3, 1)))?.linearText == "2")
}

// MARK: Cursor

@Test func leftAndRightWalkEveryInsertionPoint() {
    let s0 = run([.type("a"), .tpl(.fraction), .type("1"), .cmd(.nextSlot), .type("2"), .cmd(.moveRight), .type("b")])
    #expect(s0.equation.linearText == "a(1)/(2)b")
    let expected: [Cursor] = [
        Cursor(path: .root, index: 0), Cursor(path: .root, index: 1),
        Cursor(path: path((1, 0)), index: 0), Cursor(path: path((1, 0)), index: 1),
        Cursor(path: path((1, 1)), index: 0), Cursor(path: path((1, 1)), index: 1),
        Cursor(path: .root, index: 2), Cursor(path: .root, index: 3),
    ]
    var s = s0
    s.setCursor(Cursor(path: .root, index: 0))
    var forward = [s.cursor]
    while s.apply(.moveRight) { forward.append(s.cursor) }
    #expect(forward == expected)
    var backward = [s.cursor]
    while s.apply(.moveLeft) { backward.append(s.cursor) }
    #expect(backward == expected.reversed())
}

@Test func upAndDownMoveBetweenNumeratorAndDenominator() {
    var s = run([.tpl(.fraction), .type("12")])
    do { let ok = s.apply(.moveUp); #expect(!ok) } // already in the numerator
    do { let ok = s.apply(.moveDown); #expect(ok) }
    #expect(s.cursor.path == path((0, 1)))
    do { let ok = s.apply(.moveDown); #expect(!ok) }
    do { let ok = s.apply(.moveUp); #expect(ok) }
    #expect(s.cursor == Cursor(path: path((0, 0)), index: 2))
    // From a slot nested in the numerator, Up/Down use the nearest fraction around it.
    s.apply(.insertTemplate(.parentheses))
    do { let ok = s.apply(.moveDown); #expect(ok) }
    #expect(s.cursor.path == path((0, 1)))
}

@Test func upAndDownInScriptsAndRoots() {
    var s = run([.type("x"), .tpl(.subSuperscript), .type("i")])
    #expect(s.cursor.path == path((1, 0))) // subscript first (MTEF order)
    do { let ok = s.apply(.moveUp); #expect(ok) }
    #expect(s.cursor.path == path((1, 1)))
    do { let ok = s.apply(.moveDown); #expect(ok) }
    #expect(s.cursor.path == path((1, 0)))
    var r = run([.tpl(.nthRoot), .type("x")])
    do { let ok = r.apply(.moveUp); #expect(ok) }
    #expect(r.cursor.path == path((0, 1)))
}

// MARK: Selection

@Test func shiftArrowsSelectInsideASlotThenGrowToTheTemplate() {
    var s = run([.type("a"), .tpl(.fraction), .type("12")])
    s.apply(.selectLeft)
    #expect(s.cursor.path == path((1, 0)))
    #expect(s.selection == 1..<2)
    s.apply(.selectLeft)
    #expect(s.selection == 0..<2)
    // At the slot edge the selection becomes the whole fraction, in the root.
    s.apply(.selectLeft)
    #expect(s.cursor.path == .root)
    #expect(s.selection == 1..<2)
    s.apply(.selectLeft)
    #expect(s.selection == 0..<2)
    do { let ok = s.apply(.selectLeft); #expect(!ok) } // root edge
    s.apply(.selectRight)
    #expect(s.selection == 1..<2)
}

@Test func shiftRightAtTheSlotEndSelectsTheTemplate() {
    var s = run([.tpl(.squareRoot), .type("x")])
    s.apply(.selectRight)
    #expect(s.cursor.path == .root)
    #expect(s.selection == 0..<1)
}

@Test func typingReplacesTheSelection() {
    var s = run([.type("abc")])
    s.apply(.selectLeft); s.apply(.selectLeft)
    s.insert(text: "z")
    #expect(s.equation.linearText == "az")
    #expect(s.selection == nil)
}

@Test func templateTakesTheSelectionIntoItsFirstSlot() {
    var s = run([.type("x+1")])
    s.apply(.selectLeft); s.apply(.selectLeft); s.apply(.selectLeft)
    s.apply(.insertTemplate(.fraction))
    #expect(s.equation.linearText == "(x+1)/()")
    // Typing goes on in the denominator.
    #expect(s.cursor == Cursor(path: path((0, 1)), index: 0))
    // A one-slot template: the cursor ends after the selection, in the slot.
    var r = run([.type("ab")])
    r.apply(.selectLeft)
    r.apply(.insertTemplate(.superscript))
    #expect(r.equation.linearText == "a^(b)")
    #expect(r.cursor == Cursor(path: path((1, 0)), index: 1))
    #expect(r.equation.slot(at: path((1, 0)))?.size == .sub)
}

@Test func selectedTemplateMovesIntoANewTemplateAndIsResized() {
    // Select a full fraction and press Cmd+E: the fraction moves into the superscript at Sub size.
    var s = run([.type("x"), .tpl(.fraction), .type("1")])
    s.apply(.selectRight); s.apply(.selectRight) // grow out of the numerator: the fraction is selected
    #expect(s.selection == 1..<2)
    s.apply(.insertTemplate(.superscript))
    #expect(s.equation.linearText == "x^((1)/())")
    #expect(s.equation.slot(at: path((1, 0), (0, 0)))?.size == .sub)
}

// MARK: Delete

@Test func backspaceSelectsAFilledTemplateThenDeletesIt() {
    var s = run([.type("a"), .tpl(.fraction), .type("1"), .cmd(.nextSlot), .type("2"), .cmd(.moveRight)])
    #expect(s.cursor == Cursor(path: .root, index: 2))
    s.apply(.deleteBackward)
    #expect(s.selection == 1..<2)
    #expect(s.equation.linearText == "a(1)/(2)")
    s.apply(.deleteBackward)
    #expect(s.equation.linearText == "a")
}

@Test func backspaceInAnEmptyTemplateRemovesIt() {
    var s = run([.type("a"), .tpl(.squareRoot)])
    do { let ok = s.apply(.deleteBackward); #expect(ok) }
    #expect(s.equation.linearText == "a")
    #expect(s.cursor == Cursor(path: .root, index: 1))
}

// MARK: Undo

@Test func everyEditIsUndoableAndRedoable() {
    var s = EditorState()
    var history: [Equation] = [s.equation]
    let edits: [EditCommand] = [.insert("x"), .insertTemplate(.superscript), .insert("2"), .moveRight,
                                .insertTemplate(.fraction), .insert("1"), .nextSlot, .insert("2"),
                                .deleteBackward, .moveRight, .moveRight, .selectLeft, .deleteBackward]
    for e in edits {
        let before = s.equation
        s.apply(e)
        if s.equation != before { history.append(s.equation) }
    }
    #expect(history.count == 9) // the moves are not undo steps
    // Typed characters in different slots are separate steps here (moves split them).
    for expected in history.reversed().dropFirst() {
        do { let ok = s.undo(); #expect(ok) }
        #expect(s.equation == expected)
    }
    do { let ok = s.undo(); #expect(!ok) }
    for expected in history.dropFirst() {
        do { let ok = s.redo(); #expect(ok) }
        #expect(s.equation == expected)
    }
    do { let ok = s.redo(); #expect(!ok) }
}

@Test func undoRestoresTheCursorAndTypingIsOneStep() {
    var s = run([.type("ab")])
    s.apply(.insertTemplate(.fraction))
    s.insert(text: "123")
    s.undo()
    #expect(s.equation.linearText == "ab()/()")
    #expect(s.cursor == Cursor(path: path((2, 0)), index: 0))
    s.undo()
    #expect(s.equation.linearText == "ab")
    #expect(s.cursor == Cursor(path: .root, index: 2))
    s.redo()
    #expect(s.cursor == Cursor(path: path((2, 0)), index: 0))
}

@Test func aNewEditClearsRedo() {
    var s = run([.type("a")])
    s.undo()
    #expect(s.canRedo)
    s.insert(text: "b")
    #expect(!s.canRedo)
    #expect(s.equation.linearText == "b")
}

// MARK: JSON

@Test func nestedTemplatesJSONRoundTrip() throws {
    let s = run(demo + [.cmd(.moveRight), .tpl(.parentheses), .tpl(.reducedFraction), .type("a"),
                        .tpl(.subSuperscript), .type("i"), .cmd(.moveUp), .type("2"),
                        .cmd(.moveDown), .cmd(.nextSlot), .tpl(.nthRoot), .type("b"), .cmd(.nextSlot), .type("3"),
                        .cmd(.nextSlot), .cmd(.moveRight), .tpl(.absoluteValue), .tpl(.diagonalFraction),
                        .tpl(.slashFraction), .tpl(.brackets), .tpl(.braces), .tpl(.subscript),
                        // #69 kinds, each in the first slot of the one before.
                        .tpl(.reducedDiagonalFraction), .tpl(.leftSuperscript), .tpl(.leftSubscript),
                        .tpl(.leftSubSuperscript), .tpl(.longDivision), .tpl(.longDivisionWithQuotient), .tpl(.braKet)])
    let data = try EquationCodec.encode(s.equation)
    let back = try EquationCodec.decode(data)
    #expect(back == s.equation)
    #expect(back.linearText.contains("root(3)(b)"))
    for kind in TemplateKind.simpleKinds + TemplateKind.moreSimpleKinds {
        #expect(String(decoding: data, as: UTF8.self).contains("\"\(kind.name)\""), "\(kind)")
    }
}

@Test func templateWithWrongSlotCountIsRejected() {
    let json = Data(#"{"formatVersion":2,"root":{"items":[{"template":{"kind":"fraction","slots":[{"items":[],"size":"full"}]}}],"size":"full"}}"#.utf8)
    #expect(throws: DecodingError.self) { try EquationCodec.decode(json) }
}

@Test func version1JSONStillReads() throws {
    let json = Data(#"{"formatVersion":1,"root":{"items":[{"char":{"ch":"x"}}],"size":"full"}}"#.utf8)
    #expect(try EquationCodec.decode(json).linearText == "x")
}

// MARK: Styled insert (#36)

@Test func insertWithStyleKeepsTheStyleAndIsUndoable() {
    var s = EditorState()
    s.insert(text: "ℝ", style: .extraMath)
    #expect(s.currentSlot.items[0].char == Char("ℝ", style: .extraMath))
    #expect(s.currentSlot.resolved()[0].style == .extraMath)
    s.insert(text: "x")
    #expect(s.currentSlot.items[1].char?.style == nil)
    // A Math space is not kept; a styled Text space is.
    s.insert(text: " ")
    s.insert(text: " ", style: .text)
    #expect(s.currentSlot.items.count == 3)
    s.undo()
    #expect(s.currentSlot.items.isEmpty)
}

// MARK: Left / Right through every template kind (#101)

/// The slots in the order they appear from left to right (written out here, not taken
/// from the code under test): the index of a root sits left of its radicand, and the
/// limits of a big operator sit at the operator, left of the operand.
private func leftToRight(_ kind: TemplateKind, count: Int) -> [Int] {
    switch kind {
    case .nthRoot: return [1, 0]
    case .bigOperator(_, let l) where l.limitCount > 0: return Array(1...l.limitCount) + [0]
    default: return Array(0..<count)
    }
}

@Test(arguments: TemplateKind.allCases)
func rightAndLeftWalkTheSlotsLeftToRightAndLeave(kind: TemplateKind) {
    // a T b, every slot of T holding one character.
    var t = Template(kind)
    for k in t.slots.indices { t.slots[k].items = [.char(Char("z"))] }
    let eq = Equation(root: Slot(items: [.char(Char("a")), .template(t), .char(Char("b"))]))
    var expected = [Cursor(path: .root, index: 0), Cursor(path: .root, index: 1)]
    for k in leftToRight(kind, count: t.slots.count) {
        expected += [Cursor(path: path((1, k)), index: 0), Cursor(path: path((1, k)), index: 1)]
    }
    expected += [Cursor(path: .root, index: 2), Cursor(path: .root, index: 3)]

    var s = EditorState(equation: eq)
    s.setCursor(Cursor(path: .root, index: 0))
    var forward = [s.cursor]
    while s.apply(.moveRight) { forward.append(s.cursor) }
    #expect(forward == expected, "\(kind)")
    var backward = [s.cursor]
    while s.apply(.moveLeft) { backward.append(s.cursor) }
    #expect(backward == expected.reversed(), "\(kind)")
}

@Test func rightAtTheEndOfASummandLeavesTheSum() {
    // Issue #101: e^x = Σ x^n, Right out of the superscript, Right: after the Σ, not the lower limit.
    var s = run([.type("e"), .tpl(.superscript), .type("x"), .cmd(.moveRight), .type("="),
                 .tpl(.bigOperator(.sum, .underOver)), .type("x"), .tpl(.superscript), .type("n"),
                 .cmd(.moveRight), .cmd(.moveRight), .type("=1")])
    #expect(s.equation.linearText == "e^(x)=∑_()^()(x^(n))=1")
    s.apply(.moveHome)
    #expect(s.cursor.path == .root)
}

// MARK: A pile made by Return fills its slot (#424)

/// Cmd+9, a, Return, b, Tab, c: as in MathType 6 the slot is the pile, so Tab from its last
/// line leaves the parentheses: (a over b) then c. It used to leave only the pile, and c went
/// inside the parentheses after it.
@Test func tabFromTheLastPileLineLeavesTheParentheses() {
    let s = run([.tpl(.parentheses), .type("a"), .cmd(.newLine), .type("b"), .cmd(.nextSlot), .type("c")])
    #expect(s.equation.linearText == "({a;b})c")
}

/// Right at the end of the last line does the same: c and d after the parentheses.
@Test func rightFromTheEndOfTheLastPileLineLeavesTheParentheses() {
    let s = run([.tpl(.parentheses), .type("a"), .cmd(.newLine), .type("b"), .cmd(.moveRight), .type("c"),
                 .cmd(.moveRight), .type("d")])
    #expect(s.equation.linearText == "({a;b})cd")
}

/// A pile in a numerator: Tab from its last line goes on to the denominator.
@Test func tabFromAPileInANumeratorGoesToTheDenominator() {
    let s = run([.tpl(.fraction), .type("a"), .cmd(.newLine), .type("b"), .cmd(.nextSlot), .type("c")])
    #expect(s.equation.linearText == "({a;b})/(c)")
}

/// Shift+Tab and Left from the start of the first line mirror it: before the parentheses.
@Test func shiftTabAndLeftFromTheFirstPileLineLeaveThePileSlot() {
    let start: [Op] = [.type("x"), .tpl(.parentheses), .type("a"), .cmd(.newLine), .type("b"), .cmd(.moveUp), .cmd(.moveHome)]
    let back = run(start + [.cmd(.previousSlot), .type("y")])
    #expect(back.equation.linearText == "xy({a;b})")
    let left = run(start + [.cmd(.moveLeft), .type("y")])
    #expect(left.equation.linearText == "xy({a;b})")
}

/// Arrows go into the pile's lines, not to a stop beside the pile: Right from before the
/// parentheses is at the start of line 1, Left from after them at the end of the last line.
@Test func arrowsEnterAPileSlotAtItsLines() {
    let built = run([.tpl(.parentheses), .type("a"), .cmd(.newLine), .type("b"), .cmd(.nextSlot)])
    var s = built
    s.apply(.moveLeft)
    s.insert(text: "c")
    #expect(s.equation.linearText == "({a;bc})")
    s = built
    s.apply(.moveHome)
    s.apply(.moveRight)
    s.insert(text: "d")
    #expect(s.equation.linearText == "({da;b})")
}
