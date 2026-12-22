// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #512: right-to-left text in the editor. The keys go in the typed order, also with Shift; the highlight can
// have two pieces.

@MainActor
private func view(_ items: [Item]) -> EquationView {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    v.load(Equation(root: Slot(items: items)))
    return v
}
private func text(_ s: String) -> [Item] { s.unicodeScalars.map { .char(Char($0, style: .text)) } }

@MainActor
@Test(.noVisibleWindows) func theArrowKeysGoThroughHebrewInTheTypedOrder() {
    let v = view([.char(Char("x"))] + text("אבג"))
    v.doCommand(by: #selector(NSResponder.scrollToBeginningOfDocument(_:)))
    var xs = [v.caretRect.minX]
    for i in 1...4 {
        v.doCommand(by: #selector(NSResponder.moveRight(_:)))
        #expect(v.state.cursor.index == i)
        xs.append(v.caretRect.minX)
    }
    #expect(zip(xs, xs.dropFirst()).allSatisfy { $0 != $1 }, "each press shows")
    #expect(xs[2] > xs[3] && xs[3] > xs[1], "in the word the insertion point goes to the left")
    #expect(xs[4] == xs[1], "after the word it is at its left end, where the next letter of the text goes (#523)")
    v.state.applyStyle(.math)
    #expect(v.caretRect.minX > xs.max()!, "in the Math style at its right, where the next math goes")
}

@MainActor
@Test(.noVisibleWindows) func theHighlightFollowsTheSelectedLetters() throws {
    let v = view([.char(Char("x"))] + text("אבג"))
    v.doCommand(by: #selector(NSResponder.scrollToBeginningOfDocument(_:)))
    v.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
    #expect(v.selectionRects.count == 1)
    let x = try #require(v.selectionRects.first)
    v.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
    #expect(v.state.selection == 0..<2)
    let two = v.selectionRects
    #expect(two.count == 2 && two.first == x, "x and alef, which is at the right end")
    #expect(two.last!.minX > x.maxX && v.selectionRect == two[0].union(two[1]))
    v.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
    v.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
    #expect(v.selectionRects.count == 1 && v.selectionRects.first == v.selectionRect)
    v.doCommand(by: #selector(NSResponder.moveLeft(_:)))
    #expect(v.selectionRects.isEmpty && v.selectionRect == nil)
}

@MainActor
@Test(.noVisibleWindows) func aClickInHebrewTextPutsTheInsertionPointThere() {
    let v = view(text("אבג") + [.char(Char("x"))])
    for i in v.row.caretX.indices {
        let p = v.viewRect(CGRect(x: v.row.caretX[i], y: 1, width: 0, height: 0)).origin
        #expect(v.position(at: p) == Cursor(index: i))
    }
}
