// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathLayout
@testable import EditorUI

// The 15 template palette items that were pending before #69.

@MainActor
private func view() -> EquationView { EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 120)) }

@MainActor
private func type(_ v: EquationView, _ s: String) {
    v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
}

private func item(_ name: String) throws -> PaletteItem {
    try #require(PaletteCatalog.templatePalettes.flatMap(\.items).first { $0.name == name }, "no item \(name)")
}

@MainActor
@Test(.noVisibleWindows, arguments: [
    ("Bra-ket", TemplateKind.braKet),
    ("Reduced-size diagonal fraction", .reducedDiagonalFraction),
    ("Long division", .longDivision),
    ("Long division with quotient", .longDivisionWithQuotient),
    ("Left superscript", .leftSuperscript),
    ("Left subscript", .leftSubscript),
    ("Left subscript and superscript", .leftSubSuperscript),
    ("Big operator, superscript limit", .largeOperator(.sup)),
    ("Big operator, subscript limit", .largeOperator(.sub)),
    ("Big operator, subscript and superscript limits", .largeOperator(.subSup)),
    ("Big operator, upper limit", .largeOperator(.over)),
    ("Big operator, lower limit", .largeOperator(.under)),
    ("Big operator, upper and lower limits", .largeOperator(.overUnder)),
])
func formerlyPendingPaletteItemInsertsItsTemplate(name: String, kind: TemplateKind) throws {
    let v = view()
    #expect(PaletteRouter.perform(try item(name).action, on: v))
    let t = try #require(v.state.equation.root.items.first?.template)
    #expect(t.kind == kind)
    #expect(v.state.cursor.path == SlotPath([.init(item: 0, slot: 0)]), "the caret goes into the first slot")
    // It lays out and draws its empty slots.
    #expect(v.row.slots.count == 1 + kind.slotCount)
}

@MainActor
@Test(.noVisibleWindows) func variableRowAndColumnAskForTheLength() throws {
    let v = view()
    var asked: [Bool] = []
    v.vectorLengthPrompt = { row, start in asked.append(row); #expect(start == 3); return row ? 5 : 2 }
    #expect(PaletteRouter.perform(try item("Variable-size row").action, on: v))
    #expect(v.state.equation.root.items.last?.template?.kind == .matrix(rows: 1, columns: 5))
    v.state = EditorState()
    #expect(PaletteRouter.perform(try item("Variable-size column").action, on: v))
    #expect(v.state.equation.root.items.last?.template?.kind == .matrix(rows: 2, columns: 1))
    #expect(asked == [true, false])
    // Cancel inserts nothing.
    v.vectorLengthPrompt = { _, _ in nil }
    let before = v.state
    #expect(!PaletteRouter.perform(try item("Variable-size row").action, on: v))
    #expect(v.state == before)
}

@Test(.noVisibleWindows) func vectorDialogParsesItsField() {
    #expect(MatrixDialog.parse(length: " 4 ") == 4)
    #expect(MatrixDialog.parse(length: "0") == nil)
    #expect(MatrixDialog.parse(length: "x") == nil)
    #expect(MatrixDialog.parse(length: "33") == nil)
}

@MainActor
@Test(.noVisibleWindows) func carbonFourteenWithLeftScripts() throws {
    let v = view()
    #expect(PaletteRouter.perform(try item("Left subscript and superscript").action, on: v))
    type(v, "6")
    v.perform(EditorCommand.nextSlot)
    type(v, "14")
    v.doCommand(by: #selector(NSResponder.moveRight(_:)))
    type(v, "C")
    #expect(v.accessibilityValue() as? String == "pre_(6)^(14)C")
    let sup = try #require(v.row.frame(for: SlotPath([.init(item: 0, slot: 1)])))
    let c = try #require(v.row.frame(for: .root)).caretX[1]
    #expect(sup.origin.x + sup.width <= c + 0.01, "the scripts end before C")
}

@MainActor
@Test(.noVisibleWindows) func genericOperatorTakesAnyCharacterAtTheSymbolSize() throws {
    let v = view()
    #expect(PaletteRouter.perform(try item("Big operator, upper and lower limits").action, on: v))
    type(v, "\u{2295}")
    #expect(v.state.equation.root.items[0].template?.slots[0].size == .symbol)
    v.perform(EditorCommand.nextSlot); type(v, "i")
    v.perform(EditorCommand.nextSlot); type(v, "n")
    #expect(v.accessibilityValue() as? String == "op(⊕)__(i)^^(n)")
}

@Test(.noVisibleWindows) func longDivisionAndGenericOperatorShortcutsHavePaletteItems() {
    let commands = Set(PaletteCatalog.templatePalettes.flatMap(\.items).compactMap(\.action.command))
    for kind in [TemplateKind.longDivision, .longDivisionWithQuotient, .largeOperator(.overUnder),
                 .largeOperator(.over), .largeOperator(.under)] {
        #expect(KeyBindingTable.standard.bindings.contains { $0.command == .template(kind) })
        #expect(commands.contains(.template(kind)))
    }
}
