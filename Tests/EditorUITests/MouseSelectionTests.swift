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
        send(.leftMouseDown, point(p), clicks: clicks, flags)
        send(.leftMouseUp, point(p), clicks: clicks, flags)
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
