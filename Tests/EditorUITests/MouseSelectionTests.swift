// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathExport
@testable import EditorUI

// #500: select with the mouse and the keys, and copy the selection.

/// An editor with `equation`, and mouse events at its insertion points.
@MainActor
private struct Mouse {
    let c: EditorWindowController
    var v: EquationView { c.equationView }
    var state: EditorState { v.state }

    init(_ equation: Equation, _ name: String = #function) {
        let host = StandaloneHost(pasteboard: NSPasteboard(name: .init("mtr-test-\(UUID().uuidString)")))
        c = EditorWindowController(host: host, settings: EditorSettings(defaults: testDefaults(name)))
        v.load(equation)
    }

    /// The point in the view of an insertion point, in the middle of its slot.
    func point(_ p: Cursor) -> CGPoint {
        let f = v.row.frame(for: p.path)!, o = v.baselineOrigin
        return CGPoint(x: o.x + CGFloat(f.caretX[p.index]) * v.zoom, y: o.y + f.rect.midY * v.zoom)
    }

    func send(_ type: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1, _ flags: NSEvent.ModifierFlags = []) {
        let e = NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: flags, timestamp: 0,
                                   windowNumber: c.window!.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        switch type {
        case .leftMouseDown: v.mouseDown(with: e)
        case .leftMouseDragged: v.mouseDragged(with: e)
        default: v.mouseUp(with: e)
        }
    }

    func click(_ p: Cursor, clicks: Int = 1, _ flags: NSEvent.ModifierFlags = []) {
        let there = point(p)
        send(.leftMouseDown, there, clicks: clicks, flags)
        send(.leftMouseUp, there, clicks: clicks, flags)
    }
}

private func at(_ index: Int, _ steps: (Int, Int)...) -> Cursor {
    Cursor(path: SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }), index: index)
}

private let fraction = Equation(root: Slot(items: Slot(text: "ab").items
    + [.template(Template(.fraction, [Slot(text: "123"), Slot(text: "45")]))] + Slot(text: "c").items))

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aDragWithTheMouseSelects() {
    let m = Mouse(fraction)
    m.send(.leftMouseDown, m.point(at(0)))
    #expect(m.state.cursor == at(0) && m.state.selection == nil)
    m.send(.leftMouseDragged, m.point(at(1)))
    #expect(m.state.selection == 0..<1 && m.v.selectionRect != nil)
    m.send(.leftMouseDragged, m.point(at(1, (2, 0))))
    #expect(m.state.selection == 0..<3, "the fraction as a whole")
    m.send(.leftMouseDragged, m.point(at(2)))
    #expect(m.state.selection == 0..<2, "back out of it")
    m.send(.leftMouseUp, m.point(at(2)))
    m.send(.leftMouseDragged, m.point(at(4)))
    #expect(m.state.selection == 0..<2, "the drag is over")
    // Past the end of the equation, below it.
    m.send(.leftMouseDown, m.point(at(3)))
    m.send(.leftMouseDragged, CGPoint(x: 5000, y: -5000))
    #expect(m.state.selection == 3..<4)
}

/// A drag along a small slot that leaves it at the top or the bottom stays in it.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aDragInASmallSlotDoesNotNeedAStillHand() {
    let m = Mouse(Equation(root: Slot(items: Slot(text: "x").items + [.template(Template(.superscript, [Slot(text: "abcd", size: .sub)]))])))
    m.send(.leftMouseDown, m.point(at(0, (1, 0))))
    var below = m.point(at(2, (1, 0)))
    below.y -= CGFloat(m.v.row.frame(for: at(0, (1, 0)).path)!.rect.height) * m.v.zoom
    #expect(m.v.position(at: below).path.isRoot)
    m.send(.leftMouseDragged, below)
    #expect(m.state.selection == 0..<2 && m.state.cursor.path == at(0, (1, 0)).path)
    m.send(.leftMouseDragged, m.point(at(0)))
    #expect(m.state.selection == 0..<2 && m.state.cursor == at(0), "past its end: x and the superscript")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func shiftClickExtendsAndADoubleClickSelectsTheSlot() {
    let m = Mouse(fraction)
    m.click(at(1))
    m.click(at(4), .shift)
    #expect(m.state.selection == 1..<4)
    m.click(at(0), .shift)
    #expect(m.state.selection == 0..<1, "from the same start")
    m.click(at(1, (2, 0)))
    m.click(at(1, (2, 0)), clicks: 2)
    #expect(m.state.selection == 0..<3 && m.state.cursor.path == at(0, (2, 0)).path)
    m.click(at(1))
    #expect(m.state.selection == nil)
}

/// #512: a drag over Hebrew letters selects the letters under it, from both ends of the word.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aDragOverHebrewSelectsTheLettersUnderIt() {
    let word = "\u{5D0}\u{5D1}\u{5D2}\u{5D3}".unicodeScalars.map { Item.char(Char($0, style: .text)) }
    let m = Mouse(Equation(root: Slot(items: Slot(text: "x").items + word + Slot(text: "y").items)))
    // The gaps of the word on the screen, from left to right: 1, 4, 3, 2, 5.
    func drag(_ gaps: Int..., flags: NSEvent.ModifierFlags = []) -> Range<Int>? {
        m.send(.leftMouseDown, m.point(at(gaps[0])), flags)
        for g in gaps.dropFirst() { m.send(.leftMouseDragged, m.point(at(g))) }
        m.send(.leftMouseUp, m.point(at(gaps.last!)))
        return m.state.selection
    }
    func highlight() -> [Int] { m.v.selectionRects.map { Int($0.minX.rounded()) } + m.v.selectionRects.map { Int($0.maxX.rounded()) } }
    func x(_ gap: Int) -> Int { Int(m.point(at(gap)).x.rounded()) }
    #expect(drag(5, 2) == 1..<2 && highlight() == [x(2), x(5)], "from the right end: the first letter")
    #expect(drag(5, 2, 3) == 1..<3 && highlight() == [x(3), x(5)])
    #expect(drag(5, 1) == 1..<5 && drag(1, 5) == 1..<5)
    #expect(drag(1, 4) == 4..<5 && highlight() == [x(1), x(4)], "from the left end: the last letter")
    #expect(drag(3, 1) == 3..<5 && highlight() == [x(1), x(3)])
    #expect(drag(3, 5) == 1..<3 && highlight() == [x(3), x(5)])
    #expect(drag(2, 4) == 2..<4)
    // With the math next to the word.
    #expect(drag(6, 5) == 5..<6 && drag(0, 1) == 0..<1)
    #expect(drag(6, 1) == 1..<6 && drag(0, 5) == 0..<5)
    // Shift+click, and then another one from the same start.
    m.click(at(5))
    #expect(m.state.cursor == at(5) && m.state.selection == nil)
    m.click(at(2), .shift)
    #expect(m.state.selection == 2..<5, "in Text style the insertion point shows at the left end (#523)")
    m.click(at(5))
    m.v.state.applyStyle(.math) // it shows at the right end
    m.click(at(2), .shift)
    #expect(m.state.selection == 1..<2)
    m.click(at(4), .shift)
    #expect(m.state.selection == 1..<4)
    m.click(at(1), .shift)
    #expect(m.state.selection == 1..<5)
    m.click(at(5), .shift)
    #expect(m.state.selection == nil)
}

/// The commands that AppKit gives for the keys with Shift, Option and Cmd.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func theSelectionAndDeleteKeysOfTheMacWork() {
    let m = Mouse(Equation(root: Slot(text: "ab+12")))
    func press(_ selector: Selector, at index: Int = 5) -> EditorState {
        m.v.state = EditorState(equation: Equation(root: Slot(text: "ab+12")))
        m.v.state.setCursor(index: index)
        m.v.doCommand(by: selector)
        return m.v.state
    }
    typealias R = NSResponder
    #expect(press(#selector(R.moveToBeginningOfLineAndModifySelection(_:))).selection == 0..<5)
    #expect(press(#selector(R.moveToLeftEndOfLineAndModifySelection(_:))).selection == 0..<5)
    #expect(press(#selector(R.moveToBeginningOfDocumentAndModifySelection(_:))).selection == 0..<5)
    #expect(press(#selector(R.moveToRightEndOfLineAndModifySelection(_:)), at: 1).selection == 1..<5)
    #expect(press(#selector(R.moveWordLeft(_:))).cursor.index == 3)
    #expect(press(#selector(R.moveWordRight(_:)), at: 0).cursor.index == 2)
    #expect(press(#selector(R.moveWordLeftAndModifySelection(_:))).selection == 3..<5)
    #expect(press(#selector(R.moveWordRightAndModifySelection(_:)), at: 0).selection == 0..<2)
    #expect(press(#selector(R.deleteWordBackward(_:))).equation.linearText == "ab+")
    #expect(press(#selector(R.deleteWordForward(_:)), at: 0).equation.linearText == "+12")
    #expect(press(#selector(R.deleteToBeginningOfLine(_:)), at: 3).equation.linearText == "12")
}

// MARK: Copy

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func copyTakesTheSelectionElseTheWholeEquation() throws {
    let m = Mouse(fraction)
    let pb = m.c.host.copyPasteboard
    func copied() -> Equation? { pb.data(forType: .pdf).flatMap(PDFReader.read)?.equation }
    m.v.copy(nil)
    #expect(copied()?.root == fraction.root)
    m.v.state.select(from: at(1), to: at(3))
    m.v.copy(nil)
    let picture = try #require(copied())
    #expect(picture.linearText == "b(123)/(45)")
    m.c.copyAsLaTeX(nil)
    #expect(pb.string(forType: .string) == "b\\frac{123}{45}")
    m.c.copyAsMathML(nil)
    #expect(pb.string(forType: .string) == MathMLWriter.mathML(try #require(m.state.selectedEquation)))
    #expect(m.state.selection == 1..<3, "a copy changes nothing")
    // The same form as Cut.
    m.v.cut(nil)
    #expect(copied() == picture)
    m.v.paste(nil)
    m.v.paste(nil)
    #expect(m.state.equation.linearText == "ab(123)/(45)b(123)/(45)c")
}

// #556: the mouse during TeX entry.

/// An editor with `equation`, the insertion point at `cursor`, and `tex` typed there.
@MainActor
private func typingTeX(_ tex: String, at cursor: Cursor, in equation: Equation = fraction, _ name: String = #function) -> Mouse {
    let m = Mouse(equation, name)
    m.v.workspacePreferences.allowTeXEntry = true
    m.v.state.setCursor(cursor)
    type(m.v, tex)
    return m
}

@MainActor
private func type(_ v: EquationView, _ s: String) {
    for ch in s { v.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
}

/// The TeX goes in where it was typed, and the insertion point to the place that the user saw and clicked, although the
/// letters after the TeX move. The TeX is an undo step of its own.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aClickEndsTheTeXEntryFirst() {
    // Clicks before the TeX, at its place, after it, in the fraction after it, and in the slot of the TeX.
    let cases: [(typedAt: Cursor, click: Cursor, expected: Cursor)] = [
        (at(1), at(0), at(0)), (at(1), at(1), at(4)), (at(1), at(2), at(5)), (at(1), at(4), at(7)),
        (at(1), at(1, (2, 1)), at(1, (5, 1))), (at(4), at(1, (2, 0)), at(1, (2, 0))),
        (at(1, (2, 0)), at(3, (2, 0)), at(6, (2, 0))), (at(1, (2, 0)), at(1, (2, 1)), at(1, (2, 1))), (at(1, (2, 0)), at(4), at(4)),
    ]
    for (typedAt, click, expected) in cases {
        let m = typingTeX("\\alpha+\\beta", at: typedAt)
        m.click(click)
        #expect(m.v.texEntry == nil && m.state.cursor == expected && m.state.selection == nil, "\(typedAt) \(click): \(m.state.cursor)")
        #expect(m.state.equation.slot(at: typedAt.path)?.linearText.contains("α+β") == true)
        type(m.v, "z")
        m.v.undo(nil)
        #expect(m.state.equation.slot(at: typedAt.path)?.linearText.contains("α+β") == true && !m.state.equation.linearText.contains("z"))
        m.v.undo(nil)
        #expect(m.state.equation == fraction, "two steps")
    }
}

/// The TeX takes the place of a selection, as with Return.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aClickEndsATeXEntryOverASelection() {
    for (click, expected) in [(at(0), at(0)), (at(1), at(1)), (at(1, (2, 0)), at(3)), (at(3), at(3)), (at(4), at(4))] {
        let m = Mouse(fraction)
        m.v.workspacePreferences.allowTeXEntry = true
        m.v.state.select(from: at(1), to: at(3)) // b and the fraction
        type(m.v, "\\alpha\\beta")
        m.click(click)
        #expect(m.state.equation.linearText == "aαβc" && m.state.cursor == expected, "\(click): \(m.state.cursor)")
    }
}

/// TeX that cannot go in stays, with the insertion point and the selection as they were, and the status bar says why.
@MainActor
@Test(.noVisibleWindows, .ownDefaults, arguments: [("\\frac{a", "not complete"), ("\\foo", "\\foo is not known"),
                                                    ("\\color{purple}x", "The color purple is not known")])
func aClickKeepsTeXThatCannotBeRead(_ tex: String, _ says: String) {
    let m = typingTeX(tex, at: at(1))
    let before = m.state
    for (clicks, flags) in [(1, []), (2, []), (1, .shift)] as [(Int, NSEvent.ModifierFlags)] {
        m.send(.leftMouseDown, m.point(at(0)), clicks: clicks, flags)
        m.send(.leftMouseDragged, m.point(at(4)))
        m.send(.leftMouseUp, m.point(at(4)))
        #expect(m.v.texEntry == tex && m.state == before)
        #expect(m.c.statusLabel.stringValue.contains(says))
    }
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func shiftClickAndDoubleClickInATeXEntryUseThePlaceThatWasClicked() {
    let wide = "\\alpha+\\beta+\\gamma+\\delta"
    // From the end of the TeX to the click.
    let shift = typingTeX(wide, at: at(1))
    shift.click(at(2), .shift)
    #expect(shift.state.selection == 8..<9)
    let back = typingTeX(wide, at: at(1))
    back.click(at(0), .shift)
    #expect(back.state.selection == 0..<8, "the TeX and the letter before it")
    // A double-click in the fraction: with the first click the fraction moves away from the mouse.
    let double = typingTeX(wide, at: at(1))
    let p = double.point(at(1, (2, 1)))
    double.send(.leftMouseDown, p)
    double.send(.leftMouseUp, p)
    #expect(double.v.position(at: p).path.isRoot, "the fraction is not there any more")
    double.send(.leftMouseDown, p, clicks: 2)
    #expect(double.state.cursor.path == at(0, (9, 1)).path && double.state.selection == 0..<2)
    // The next click is a usual one.
    double.click(at(0))
    double.click(at(0), clicks: 2)
    #expect(double.state.cursor.path.isRoot && double.state.selection == 0..<11)
}

/// The letters move under the mouse, so a hand that is not still must not select. A real drag does, up to the mouse.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aDragFromAClickInATeXEntry() {
    let m = typingTeX("\\alpha+\\beta+\\gamma", at: at(1))
    var p = m.point(at(4))
    m.send(.leftMouseDown, p)
    let clicked = m.state.cursor
    #expect(clicked == at(9) && m.v.position(at: p) != clicked)
    p.x += 1
    m.send(.leftMouseDragged, p)
    #expect(m.state.cursor == clicked && m.state.selection == nil)
    m.send(.leftMouseDragged, m.point(at(2)))
    #expect(m.state.selection == 2..<9)
    m.send(.leftMouseDragged, p)
    #expect(m.state.selection?.upperBound == 9, "back near the click it is still a drag")
    m.send(.leftMouseUp, p)
    // TeX that begins while the button is down.
    m.send(.leftMouseDown, m.point(at(3)))
    type(m.v, "\\pi")
    m.send(.leftMouseDragged, m.point(at(0)))
    #expect(m.v.texEntry == "\\pi" && m.state.cursor == at(3))
}

/// The other things to press while a TeX entry is open do not move the insertion point.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func keysRulerAndDialogsKeepThePlaceOfATeXEntry() throws {
    let m = typingTeX("\\alpha", at: at(1)), v = m.v
    let before = m.state
    for key in [#selector(NSResponder.moveLeft(_:)), #selector(NSResponder.moveRight(_:)), #selector(NSResponder.moveUp(_:)),
                #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveToEndOfLine(_:)), #selector(NSResponder.moveWordLeft(_:)),
                #selector(NSResponder.moveLeftAndModifySelection(_:)), #selector(NSResponder.insertBacktab(_:)),
                #selector(NSResponder.deleteForward(_:))] { v.doCommand(by: key) }
    let ruler = try #require(m.c.ruler)
    ruler.click(at: CGPoint(x: 200, y: 25))
    #expect(ruler.tabStops.count == 1)
    for open in [m.c.defineStyles, m.c.defineSizes, m.c.defineSpacing] {
        open(nil)
        try #require(m.c.openDialog).pressOK()
    }
    m.c.settings.loadFactory()
    m.c.loadPreferencesForNewEquations(nil)
    #expect(v.texEntry == "\\alpha" && v.state == before)
    // Tab puts the TeX in, as Return.
    v.doCommand(by: #selector(NSResponder.insertTab(_:)))
    #expect(m.state.equation.linearText.hasPrefix("aαb") && m.state.cursor == at(2))
}

/// In right-to-left text the insertion point goes where the same click puts it with no TeX entry.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aClickInHebrewTextEndsTheTeXEntryFirst() {
    let word = "\u{5D0}\u{5D1}\u{5D2}".unicodeScalars.map { Item.char(Char($0, style: .text)) }
    let equation = Equation(root: Slot(items: Slot(text: "x").items + word + Slot(text: "y").items))
    for gap in 0...5 {
        let plain = Mouse(equation), tex = typingTeX("\\alpha+\\beta", at: at(0), in: equation)
        plain.v.state.setCursor(at(0))
        plain.click(at(gap))
        tex.click(at(gap))
        #expect(tex.state.cursor == at(plain.state.cursor.index + 3) && tex.state.selection == nil, "\(gap)")
    }
}
