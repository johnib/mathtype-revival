// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
@testable import EditorUI

// #506: Change Matrix changes only what the user changed, and a dialog is one undo step.

/// A view with a 2 x 2 matrix: the columns Left and Right, the rows Top and Bottom.
@MainActor
private func mixedMatrix() -> EquationView {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    var t = Template(.matrix(rows: 2, columns: 2))
    t.alignments = [.left, .right]
    t.rowAlignments = [.top, .bottom]
    v.load(Equation(root: Slot(items: [.template(t)])))
    v.state.setCursor(Cursor(path: SlotPath([.init(item: 0, slot: 0)]), index: 0))
    return v
}

/// Runs Change Matrix through the real dialog, with `change` done in it before OK.
@MainActor
@discardableResult
private func changeMatrix(_ v: EquationView, _ change: @escaping (MatrixDialog) -> Void = { _ in }) -> Bool {
    v.matrixPrompt = { spec in
        let d = MatrixDialog(spec)
        change(d)
        return d.spec
    }
    return v.perform(EditorCommand.changeMatrix)
}

@MainActor
@Test(.noVisibleWindows) func changeMatrixWithNoChangeChangesNothing() {
    let v = mixedMatrix(), before = v.state
    var titles: [String?] = []
    #expect(!changeMatrix(v) { titles = [$0.alignmentPopup.titleOfSelectedItem, $0.rowAlignmentPopup.titleOfSelectedItem] })
    #expect(titles == ["Mixed", "Mixed"])
    #expect(v.state == before && !v.state.canUndo)
    // The same for equal alignments that are written out in the file.
    var t = Template(.matrix(rows: 1, columns: 2))
    t.alignments = [.center, .center]
    t.columnLines = [.none]
    v.load(Equation(root: Slot(items: [.template(t)])))
    v.state.setCursor(Cursor(path: SlotPath([.init(item: 0, slot: 0)]), index: 0))
    #expect(!changeMatrix(v) && !v.state.canUndo)
}

@MainActor
@Test(.noVisibleWindows) func aNewSizeKeepsMixedAlignments() {
    let v = mixedMatrix(), before = v.state.equation
    #expect(changeMatrix(v) { $0.columnsField.stringValue = "3"; $0.rowsField.stringValue = "3" })
    #expect(v.currentMatrix?.kind == .matrix(rows: 3, columns: 3))
    #expect(v.currentMatrix?.alignments == [.left, .right, .center], "a new column is centered")
    #expect(v.currentMatrix?.rowAlignments == [.top, .bottom, .baseline])
    v.undo(nil)
    #expect(v.state.equation == before)
}

@MainActor
@Test(.noVisibleWindows) func anAlignmentThatTheUserPicksGoesToAllColumnsOnly() {
    let v = mixedMatrix()
    #expect(changeMatrix(v) { $0.alignmentPopup.selectItem(withTitle: "Right") })
    #expect(v.currentMatrix?.alignments == [.right, .right] && v.currentMatrix?.rowAlignments == [.top, .bottom])
}

@MainActor
@Test(.noVisibleWindows) func aUseOfTheMatrixDialogIsOneUndoStep() {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    v.matrixPrompt = { _ in MatrixSpec(rows: 2, columns: 2, columnAlignment: .left, equalRowHeights: true) }
    #expect(v.perform(EditorCommand.matrixDialog))
    let made = v.state.equation
    #expect(v.currentMatrix?.alignments == [.left, .left] && v.currentMatrix?.equalRowHeights == true)
    // Change Matrix with a new size and a new alignment.
    v.matrixPrompt = { var s = $0; s.rows = 3; s.columnAlignment = .right; return s }
    #expect(v.perform(EditorCommand.changeMatrix))
    let changed = v.state.equation
    v.undo(nil)
    #expect(v.state.equation == made)
    v.undo(nil)
    #expect(v.state.equation.root.items.isEmpty && !v.state.canUndo)
    v.redo(nil)
    v.redo(nil)
    #expect(v.state.equation == changed && !v.state.canRedo)
}

// #564: the size in Change Matrix, key by key.

/// Types `text` in place of the value of `field`: the field has each beginning of it for a moment.
@MainActor
private func type(_ text: String, in field: NSTextField) {
    for n in 1...text.count {
        field.stringValue = String(text.prefix(n))
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
    }
}

/// A 3 x 3 matrix with lines, and an alignment of its own in each row and column.
@MainActor
private func matrixWithLines() -> EquationView {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    var t = Template(.matrix(rows: 3, columns: 3))
    t.alignments = [.left, .center, .right]
    t.rowAlignments = [.top, .baseline, .bottom]
    t.columnLines = [.dotted, .solid]
    t.rowLines = [.solid, .dashed]
    v.load(Equation(root: Slot(items: [.template(t)])))
    v.state.setCursor(Cursor(path: SlotPath([.init(item: 0, slot: 0)]), index: 0))
    return v
}

@MainActor
@Test(.noVisibleWindows) func aSizeWithTwoDigitsKeepsTheLinesAndAlignments() {
    let v = matrixWithLines()
    #expect(changeMatrix(v) { type("12", in: $0.rowsField); type("11", in: $0.columnsField) })
    let m = v.currentMatrix
    #expect(m?.kind == .matrix(rows: 12, columns: 11))
    #expect(m?.rowLines == [.solid, .dashed] + Array(repeating: .none, count: 9))
    #expect(m?.columnLines == [.dotted, .solid] + Array(repeating: .none, count: 8))
    #expect(m?.alignments.prefix(3) == [.left, .center, .right] && m?.rowAlignments.prefix(3) == [.top, .baseline, .bottom])
}

@MainActor
@Test(.noVisibleWindows) func thePreviewCutsTheLinesOnlyAtOK() {
    let v = matrixWithLines()
    var shown: [MatrixLine] = []
    changeMatrix(v) {
        type("2", in: $0.rowsField)
        shown = $0.linesPreview.rowLines
    }
    #expect(shown == [.solid], "the preview shows the lines of its size")
    #expect(v.currentMatrix?.rowLines == [.solid])
    // The next use starts from the matrix: a line that is gone does not come back.
    #expect(changeMatrix(v) { type("3", in: $0.rowsField) })
    #expect(v.currentMatrix?.rowLines == [.solid, .none])
    // Clear all lines also clears those that the preview does not show at that moment.
    let w = matrixWithLines()
    changeMatrix(w) {
        type("1", in: $0.rowsField)
        $0.clearLinesButton.performClick(nil)
        type("3", in: $0.rowsField)
    }
    #expect(w.currentMatrix?.rowLines == [] && w.currentMatrix?.columnLines == [])
}
