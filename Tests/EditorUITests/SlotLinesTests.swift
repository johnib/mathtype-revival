// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

/// #561: the lines that Return makes in a slot fill it. The insertion point goes into one of them, and never beside
/// them, from each command. (The random edits of PropertyTests check the same.)
@MainActor
@Suite(.noVisibleWindows, .ownDefaults) struct SlotLinesTests {
    /// (a over b) over c, with the insertion point after c.
    private func fraction() -> EditorDriver {
        let e = EditorDriver()
        e.cmd("f"); e.type("a"); e.press(.enter); e.type("b"); e.press(.tab); e.type("c")
        #expect(e.text == "({a;b})/(c)")
        return e
    }

    @Test func upAndDownGoToTheNearestLine() {
        let e = fraction()
        e.press(.up); e.type("x")
        #expect(e.text == "({a;bx})/(c)", "from below: the last line")
        // From above: the first line, at the same x.
        let d = EditorDriver()
        d.cmd("f"); d.type("aaaa"); d.press(.tab); d.type("b"); d.press(.enter); d.type("cccc")
        d.press(.up, .up)
        #expect(d.state.cursor.path == EditorDriver.at(0, (0, 0)).path)
        d.press(.down); d.type("x")
        #expect(d.text == "(aaaa)/({bx;cccc})")
    }

    @Test func upInAMatrixGoesIntoTheCell() {
        let e = EditorDriver()
        e.view.perform(EditCommand.insertTemplate(.matrix(rows: 2, columns: 1)))
        e.type("a"); e.press(.enter); e.type("b"); e.press(.tab); e.type("c"); e.press(.up); e.type("x")
        #expect(e.text.contains("{a;bx}"), "\(e.text)")
    }

    @Test func tabFromTheMainLineGoesToTheLastLine() {
        let e = fraction()
        e.press(.tab, .tab); e.type("x")
        #expect(e.text == "({a;bx})/(c)")
    }

    @Test func aTemplateAroundTwoLines() {
        let e = EditorDriver()
        e.type("a"); e.press(.enter); e.type("b"); e.cmd("a"); e.cmd("9"); e.type("x")
        #expect(e.text == "({a;bx})")
    }

    @Test func aPasteOfTwoLinesIntoAnEmptyRoot() {
        let e = EditorDriver()
        e.cmd("r")
        #expect(e.view.insert(items: [.template(Template(.pile, [Slot(text: "a"), Slot(text: "b")]))]))
        e.type("x")
        #expect(e.text == "√({a;bx})")
        e.view.undo(nil); e.view.undo(nil); e.view.redo(nil); e.type("y")
        #expect(e.text == "√({a;by})")
    }

    /// The lines can be all that is left in the slot.
    @Test func aDeleteOfWhatIsBesideTheLines() {
        let lines = Item.template(Template(.pile, [Slot(text: "a"), Slot(text: "b")]))
        let e = EditorDriver(Equation(root: Slot(items: [.template(Template(.squareRoot, [Slot(items: [lines] + Slot(text: "c").items)]))])))
        e.press(.left, .back); e.type("x")
        #expect(e.text == "√({a;bx})")
    }

    /// With Shift the lines are selected as a whole. The selection has its ends beside them, and an arrow key ends it.
    @Test func theLinesCanBeSelectedAsAWhole() {
        let e = EditorDriver()
        e.cmd("r"); e.type("a"); e.press(.enter); e.type("b")
        e.press(.right, modifiers: .shift)
        #expect(e.state.selection == 0..<1 && e.state.cursor.path == EditorDriver.at(1, (0, 0)).path)
        e.press(.right); e.type("x")
        #expect(e.text == "√({a;bx})")
    }

    /// A click beside a short line goes to its end, in a slot and in the main line.
    @Test(arguments: [true, false]) func aClickBesideAShortLine(inARoot: Bool) {
        let lines = Template(.pile, [Slot(text: "a"), Slot(text: "bbbbbb"), Slot(text: "c")])
        let slot = Slot(items: [.template(lines)])
        let e = EditorDriver(Equation(root: inARoot ? Slot(items: [.template(Template(.squareRoot, [slot]))]) : slot))
        func path(_ line: Int) -> SlotPath { SlotPath((inARoot ? [.init(item: 0, slot: 0)] : []) + [.init(item: 0, slot: line)]) }
        let right = e.view.row.frame(for: path(1))!.rect.maxX
        for line in [0, 2] {
            let y = Double(e.view.row.frame(for: path(line))!.rect.midY)
            e.click(e.point(x: Double(right) - 1, y: y))
            #expect(e.state.cursor == Cursor(path: path(line), index: 1), "line \(line)")
        }
    }

    /// The main line itself has places beside its lines, for what comes before and after them.
    @Test func theMainLineGoesOnAfterItsLines() {
        let e = EditorDriver()
        e.type("a"); e.press(.enter); e.type("b"); e.press(.right); e.type("c")
        #expect(e.text == "{a;b}c")
        e.press(.left, .left)
        #expect(e.state.cursor == EditorDriver.at(1, (0, 1)), "and back into the last line")
        e.press(.left, .left, .left, .left)
        #expect(e.state.cursor == EditorDriver.at(0), "before the first line")
        e.type("d"); e.press(.right); e.type("x")
        #expect(e.text == "d{xa;b}c")
    }

    /// #593: a click around the lines of the main line goes to the nearest line, at each side and in the corners.
    @Test func aClickAroundTheLinesGoesToTheNearestLine() {
        let e = EditorDriver()
        e.type("ab"); e.press(.enter); e.type("e")
        let all = e.view.viewRect(e.view.row.slots[0].rect)
        for line in [0, 1] {
            let r = e.view.viewRect(e.view.row.frame(for: SlotPath([.init(item: 0, slot: line)]))!.rect)
            let end = EditorDriver.at(line == 0 ? 2 : 1, (0, line)), start = EditorDriver.at(0, (0, line))
            let outside = line == 0 ? all.maxY + 40 : all.minY - 40
            for (x, y, place) in [(all.maxX + 3, r.midY, end), (all.maxX + 300, r.midY, end), (all.maxX + 50, outside, end),
                                  (r.maxX, outside, end), (r.minX, outside, start), (all.minX - 10, r.midY, start), (all.minX - 10, outside, start)] {
                e.click(CGPoint(x: x, y: y))
                #expect(e.state.cursor == place && e.state.selection == nil, "line \(line), \(x) \(y)")
            }
        }
        e.click(CGPoint(x: all.maxX + 50, y: e.point(EditorDriver.at(0, (0, 0))).y)); e.type("x")
        #expect(e.text == "{abx;e}")
    }

    /// Shift+click and a drag use the same place: in one line, or all the lines from one line to another.
    @Test func aSelectionFromBesideTheLines() {
        let e = EditorDriver()
        e.type("ab"); e.press(.enter); e.type("cd")
        let right = e.view.viewRect(e.view.row.slots[0].rect).maxX + 50
        func beside(_ line: Int) -> CGPoint { CGPoint(x: right, y: e.point(EditorDriver.at(0, (0, line))).y) }
        let start = e.point(EditorDriver.at(0, (0, 0))), first = EditorDriver.at(2, (0, 0))
        e.click(start); e.click(beside(0), .shift)
        #expect(e.state.selection == 0..<2 && e.state.cursor == first)
        e.click(beside(1), .shift)
        #expect(e.state.selection == 0..<1 && e.state.cursor.path.isRoot, "both lines")
        e.drag(from: start, to: beside(0))
        #expect(e.state.selection == 0..<2 && e.state.cursor == first)
        e.drag(from: beside(0), to: start)
        #expect(e.state.selection == 0..<2 && e.state.cursor == EditorDriver.at(0, (0, 0)))
        e.drag(from: beside(1), to: beside(0))
        #expect(e.state.selection == 0..<1 && e.state.cursor.path.isRoot, "both lines")
    }

    /// The items beside the lines keep their places: `x{a;bbbb}=c`, also in a root.
    @Test(arguments: [false, true]) func aClickNearAnItemBesideTheLines(inARoot: Bool) {
        let lines = Item.template(Template(.pile, [Slot(text: "a"), Slot(text: "bbbb")]))
        let slot = Slot(items: Slot(text: "x").items + [lines] + Slot(text: "=c").items)
        let e = EditorDriver(Equation(root: inARoot ? Slot(items: [.template(Template(.squareRoot, [slot]))]) : slot))
        let outer: [SlotPath.Step] = inARoot ? [.init(item: 0, slot: 0)] : []
        func at(_ index: Int, line: Int? = nil) -> Cursor {
            Cursor(path: SlotPath(outer + (line.map { [.init(item: 1, slot: $0)] } ?? [])), index: index)
        }
        let x = e.view.row.frame(for: SlotPath(outer))!.caretX
        func click(_ x: Double, line: Int) -> Cursor {
            e.click(e.point(x: x, y: Double(e.view.row.frame(for: at(0, line: line).path)!.rect.midY)))
            return e.state.cursor
        }
        for line in [0, 1] {
            #expect(click(x[0] + 1, line: line) == at(0) && click(x[1] - 1, line: line) == at(1), "at the x")
            #expect(click(x[1] + 1, line: line) == at(0, line: line), "at the left end of the lines")
            #expect(click(x[2] - 1, line: line) == at(line == 0 ? 1 : 4, line: line), "at their right end")
            #expect(click(x[2] + 1, line: line) == at(2) && click(x[3] - 1, line: line) == at(3), "at the =")
            #expect(click(x[4], line: line) == at(4), "after the c")
        }
    }

    /// VoiceOver puts the insertion point at a place in the words: into a line too. The place that it then reads leads
    /// back to the same insertion point.
    @Test func voiceOverGoesIntoTheLines() {
        let lines = Item.template(Template(.pile, [Slot(text: "ab"), Slot(text: "c")]))
        let e = EditorDriver(Equation(root: Slot(items: Slot(text: "x").items + [.template(Template(.fraction, [Slot(items: [lines]), Slot(text: "d")]))])))
        let words = e.view.accessibilityNumberOfCharacters(), slot = EditorDriver.at(0, (1, 0)).path
        var reached: Set<Cursor> = []
        for place in 0...words {
            e.view.setAccessibilitySelectedTextRange(NSRange(location: place, length: 0))
            let cursor = e.state.cursor
            #expect(cursor.path != slot, "\(place): beside the lines")
            reached.insert(cursor)
            e.view.setAccessibilitySelectedTextRange(e.view.accessibilitySelectedTextRange())
            #expect(e.state.cursor == cursor, "\(place)")
        }
        #expect(reached.isSuperset(of: (0...2).map { EditorDriver.at($0, (1, 0), (0, 0)) } + (0...1).map { EditorDriver.at($0, (1, 0), (0, 1)) }))
        // Up from the denominator: VoiceOver gets the place in the last line.
        e.view.setAccessibilitySelectedTextRange(NSRange(location: words, length: 0))
        e.press(.left, .up)
        #expect(e.state.cursor.path == EditorDriver.at(0, (1, 0), (0, 1)).path)
        let at = e.view.accessibilitySelectedTextRange()
        #expect(e.view.accessibilityString(for: NSRange(location: at.location, length: 1)) == (e.state.cursor.index == 0 ? "c" : ","))
        // The lines as a whole.
        e.press(.left, modifiers: .shift); e.press(.left, modifiers: .shift)
        #expect(e.state.cursor.path == slot && e.view.accessibilitySelectedText() == "2 lines, line 1, a b, line 2, c, end lines")
    }
}
