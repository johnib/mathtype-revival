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
        let d = EditorDriver(Equation(root: Slot(items: [.template(Template(.pile, [Slot(text: "a"), Slot(text: "b")]))])))
        d.click(CGPoint(x: d.view.viewRect(d.view.row.slots[0].rect).maxX + 50, y: d.view.viewRect(d.view.row.slots[0].rect).midY))
        #expect(d.state.cursor == EditorDriver.at(1))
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
