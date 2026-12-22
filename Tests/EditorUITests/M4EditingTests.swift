// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
import MathCore
import MathLayout
@testable import EditorUI

@MainActor
private func editor() -> (EditorWindowController, EquationView) {
    let c = EditorWindowController()
    c.window?.makeFirstResponder(c.equationView)
    return (c, c.equationView)
}

@MainActor
private func press(_ v: EquationView, _ events: NSEvent...) {
    for e in events where !v.performKeyEquivalent(with: e) { v.keyDown(with: e) }
}

@MainActor
private func type(_ v: EquationView, _ s: String) {
    v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
}

private func path(_ steps: (Int, Int)...) -> SlotPath { SlotPath(steps.map { .init(item: $0.0, slot: $0.1) }) }
@MainActor private var ctrlM: NSEvent { Keys.letter("m", .control) }

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func controlM2BuildsA2x2MatrixAndTabWalksItsCells() {
    let (_, v) = editor()
    press(v, ctrlM, Keys.digit("2"))
    #expect(v.state.equation.root.items.first?.template?.kind == .matrix(rows: 2, columns: 2))
    for (k, s) in ["a", "b", "c", "d"].enumerated() {
        #expect(v.state.cursor.path == path((0, k)))
        type(v, s)
        press(v, Keys.tab())
    }
    #expect(v.accessibilityValue() as? String == "[a,b;c,d]")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func formatMatrixShortcutsEditTheMatrix() {
    let (_, v) = editor()
    press(v, ctrlM, Keys.digit("2"))
    type(v, "a")
    press(v, ctrlM, Keys.letter("b")) // add row below
    #expect(v.state.equation.root.items[0].template?.kind == .matrix(rows: 3, columns: 2))
    press(v, ctrlM, Keys.letter("r")) // add column right
    #expect(v.state.equation.root.items[0].template?.kind == .matrix(rows: 3, columns: 3))
    press(v, ctrlM, Keys.letter("d", .control)) // delete column
    press(v, ctrlM, Keys.letter("d")) // delete row
    #expect(v.state.equation.root.items[0].template?.kind == .matrix(rows: 2, columns: 2))
    press(v, ctrlM, Keys.letter("a"), ctrlM, Keys.letter("l")) // row above, column left
    #expect(v.state.equation.root.items[0].template?.kind == .matrix(rows: 3, columns: 3))
    #expect(v.accessibilityValue() as? String == "[a,,;,,;,,]")
    #expect(v.state.cursor.path == path((0, 4)), "new row 1, new column 1")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func matrixDialogInsertsTheChosenSizeAndCancelDoesNothing() {
    let (_, v) = editor()
    var asked: [(Int, Int)] = []
    v.matrixPrompt = { asked.append(($0.rows, $0.columns)); return MatrixSpec(rows: 3, columns: 4) }
    press(v, ctrlM, Keys.letter("n"))
    #expect(v.state.equation.root.items.first?.template?.kind == .matrix(rows: 3, columns: 4))
    // Change Matrix starts from the current size.
    v.matrixPrompt = { asked.append(($0.rows, $0.columns)); return MatrixSpec(rows: 1, columns: 2) }
    press(v, ctrlM, Keys.letter("c"))
    #expect(v.state.equation.root.items.first?.template?.kind == .matrix(rows: 1, columns: 2))
    #expect(asked.map { [$0.0, $0.1] } == [[2, 2], [3, 4]])
    v.matrixPrompt = { _ in nil }
    let before = v.state
    press(v, ctrlM, Keys.letter("n"))
    #expect(v.state == before)
}

@Test(.noVisibleWindows, .ownDefaults) func matrixDialogParsesItsFields() {
    #expect(MatrixDialog.parse(rows: " 3", columns: "4 ")! == (3, 4))
    #expect(MatrixDialog.parse(rows: "0", columns: "2") == nil)
    #expect(MatrixDialog.parse(rows: "2", columns: "x") == nil)
    #expect(MatrixDialog.parse(rows: "33", columns: "2") == nil)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func sumIntegralAndMatrixFromTheKeyboard() {
    let (_, v) = editor()
    press(v, Keys.letter("t", .command), Keys.letter("s"))
    type(v, "i"); press(v, Keys.tab()); type(v, "i=1"); press(v, Keys.tab()); type(v, "n")
    press(v, Keys.tab()) // out of the sum; Right would go on into the summand (#101)
    type(v, "+")
    press(v, Keys.letter("i", .command))
    type(v, "x"); press(v, Keys.tab()); type(v, "0"); press(v, Keys.tab()); type(v, "1")
    #expect(v.accessibilityValue() as? String == "∑_(i=1)^(n)(i)+∫_(0)^(1)(x)")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func returnMakesAPile() {
    let (_, v) = editor()
    type(v, "a")
    v.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    type(v, "b")
    #expect(v.accessibilityValue() as? String == "{a;b}")
    // The second line is drawn below the first.
    let l0 = v.row.frame(for: path((0, 0)))!, l1 = v.row.frame(for: path((0, 1)))!
    #expect(l1.origin.y < l0.origin.y)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func formatMenuHasAlignmentAndMatrixItems() throws {
    let format = try #require(MainMenu.make().item(withTitle: "Format")?.submenu)
    let left = try #require(format.item(withTitle: "Align Left"))
    #expect(left.keyEquivalent == "l" && left.keyEquivalentModifierMask == [.command, .shift])
    let matrix = try #require(format.item(withTitle: "Matrix")?.submenu)
    let titles = matrix.items.filter { !$0.isSeparatorItem }.map(\.title)
    #expect(titles == MainMenu.matrixItems.map(\.0))
    #expect(titles.first == "Add Row Above    ^M,A")
    // Matrix items are enabled only in a matrix; delete row needs two rows.
    let (_, v) = editor()
    let addRow = try #require(matrix.items.first { $0.action == #selector(EquationView.addRowBelow(_:)) })
    let deleteRow = try #require(matrix.items.first { $0.action == #selector(EquationView.deleteRow(_:)) })
    #expect(!v.validateMenuItem(addRow))
    press(v, ctrlM, Keys.digit("2"))
    #expect(v.validateMenuItem(addRow) && v.validateMenuItem(deleteRow))
    v.deleteRow(nil)
    #expect(!v.validateMenuItem(deleteRow))
    v.alignRight(nil)
    #expect(v.state.equation.root.items[0].template?.alignment(column: 0) == .right)
}

/// Every template palette item that is not pending inserts a template.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func everyWiredTemplateItemInsertsItsTemplate() {
    var count = 0
    for item in PaletteCatalog.templatePalettes.flatMap(\.items) {
        guard let command = item.action.command else { continue }
        let view = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        view.matrixPrompt = { _ in MatrixSpec(rows: 2, columns: 3) }
        view.vectorLengthPrompt = { _, _ in 3 }
        #expect(PaletteRouter.perform(item.action, on: view), "\(item.name)")
        let kind = view.state.equation.root.items.first?.template?.kind
        #expect(kind != nil, "\(item.name)")
        if let expected = EquationView.templateKind(for: command) { #expect(kind == expected, "\(item.name)") }
        count += 1
    }
    #expect(count >= 150)
}

/// Template palettes still pending: the templates M4 does not cover.
@Test(.noVisibleWindows, .ownDefaults) func onlyTheseTemplateItemsArePending() {
    let pending = PaletteCatalog.templatePalettes.flatMap(\.items).compactMap { item -> String? in
        if case .pending(let id) = item.action { return id }
        return nil
    }
    #expect(pending == [])
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func embellishmentPaletteMarksTheCharacter() throws {
    let palette = try #require(PaletteCatalog.symbolPalettes.first { $0.id == "embellishments" })
    #expect(palette.items.allSatisfy { $0.action.command != nil }, "no pending embellishments")
    let view = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    type(view, "v")
    let vec = try #require(palette.items.first { $0.name == "Right arrow" })
    #expect(PaletteRouter.perform(vec.action, on: view))
    #expect(view.state.equation.root.items[0].char?.embellishments == [.rightArrow])
    #expect(view.row.glyphs.count == 1, "the arrow is drawn")
    let remove = palette.items[0]
    #expect(PaletteRouter.perform(remove.action, on: view))
    #expect(view.state.equation.root.items[0].char?.embellishments == [])
}

@Test(.noVisibleWindows, .ownDefaults) func contourIntegralIconsMatchTheirNames() throws {
    let items = PaletteCatalog.templatePalettes.flatMap(\.items)
    let cw = try #require(items.first { $0.name == "Clockwise contour integral, no limits" })
    let ccw = try #require(items.first { $0.name == "Counter-clockwise contour integral, no limits" })
    // U+2232 is CLOCKWISE CONTOUR INTEGRAL, U+2233 ANTICLOCKWISE CONTOUR INTEGRAL.
    #expect(cw.action.command == .template(.bigOperator(.clockwiseIntegral, .none)))
    #expect(BigOperator.clockwiseIntegral.scalar == "\u{2232}")
    #expect(ccw.action.command == .template(.bigOperator(.counterClockwiseIntegral, .none)))
    #expect(BigOperator.counterClockwiseIntegral.scalar == "\u{2233}")
    #expect("\(cw.icon)".contains("∲") && "\(ccw.icon)".contains("∳"))
}

/// #44: the tab cells that need M4 templates insert their expressions.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func m4TabCellsInsertTheirExpressions() {
    let expected: [(String, String)] = [
        ("limit", "(lim)__(x→∞)"),
        ("xDoubleDot", "x{dot2}"), ("xTripleDot", "x{dot3}"),
        ("sumX", "∑_(i=1)^(n)(x_(i))"),
        ("sumDev", "∑(x_(i)−x{overBar})^(2)"),
        ("xBarUpper", "X{overBar}"), ("yBarUpper", "Y{overBar}"), ("xBar", "x{overBar}"),
        ("matrix2", "([a_(11),a_(12);a_(21),a_(22)])"),
        ("identity2", "([1,0;0,1])"),
        ("segmentAB", "over(AB)"), ("rayAB", "overRightArrow(AB)"),
    ]
    for (id, text) in expected {
        let v = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        #expect(PaletteRouter.perform(.expression(id), on: v), "\(id)")
        #expect(v.state.equation.linearText == text, "\(id)")
    }
    let m3 = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    PaletteRouter.perform(.expression("matrix3"), on: m3)
    #expect(m3.state.equation.root.items[0].template?.slots[0].items.first?.template?.kind == .matrix(rows: 3, columns: 3))
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func underScriptShortcutPutsLimUnderAFunctionName() {
    let (_, v) = editor()
    press(v, Keys.letter("t", .command), Keys.letter("l", .control))
    #expect(v.state.equation.root.items.first?.template?.kind == .limit(.under))
    type(v, "lim"); press(v, Keys.tab()); type(v, "n")
    #expect(v.accessibilityValue() as? String == "(lim)__(n)")
    // The under-script is centered under the base and below it.
    let base = v.row.frame(for: path((0, 0)))!, under = v.row.frame(for: path((0, 1)))!
    #expect(abs((base.origin.x + base.width / 2) - (under.origin.x + under.width / 2)) < 0.01)
    #expect(under.origin.y < -base.descent + 0.01 || under.origin.y < 0)
    #expect(under.size == .sub)
}

@MainActor
private func m4Settings(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

/// #67: Format > Align and Format > Matrix follow the #57 targeting: they work while the
/// editor window is not key (opened behind another app or a system dialog).
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func formatMatrixItemsWorkWhenEditorWindowIsNotKey() throws {
    let app = NSApplication.shared
    let saved = app.mainMenu
    defer { app.mainMenu = saved }
    app.mainMenu = MainMenu.make()
    let c = EditorWindowController(host: StandaloneHost(), settings: m4Settings())
    #expect(app.keyWindow !== c.window)
    c.equationView.perform(EditorCommand.matrix(rows: 2, columns: 2))
    let format = try #require(app.mainMenu?.item(withTitle: "Format")?.submenu)
    let matrix = try #require(format.item(withTitle: "Matrix")?.submenu)
    let addRow = try #require(matrix.items.first { $0.action == #selector(EquationView.addRowBelow(_:)) })
    #expect(addRow.target === c)
    matrix.update()
    #expect(addRow.isEnabled)
    app.sendAction(addRow.action!, to: addRow.target, from: addRow)
    #expect(c.equationView.state.equation.root.items[0].template?.kind == .matrix(rows: 3, columns: 2))
    let right = try #require(format.items.first { $0.action == #selector(EquationView.alignRight(_:)) })
    #expect(right.target === c)
    app.sendAction(right.action!, to: right.target, from: right)
    #expect(c.equationView.state.equation.root.items[0].template?.alignment(column: 0) == .right)
}

/// #44: the best-guess Sets, Trig and Geometry cells insert their expressions.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func bestGuessTabCellsInsertTheirExpressions() {
    let expected: [(String, String)] = [
        ("unionFamily", "⋃_(i=1)^(n)(A_(i))"), ("intersectionFamily", "⋂_(i=1)^(n)(A_(i))"),
        ("arcsin", "sin^(−1)x"), ("lineAB", "overDoubleArrow(AB)"), ("arcAB", "arc(AB)"),
    ]
    for (id, text) in expected {
        let v = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        #expect(PaletteRouter.perform(.expression(id), on: v), "\(id)")
        #expect(v.state.equation.linearText == text, "\(id)")
    }
}

/// #164: Format > Align At = / . and Align At Top / Center / Bottom, in the 6.x menu order.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func formatMenuHasAlignAtItemsInThe6xOrder() throws {
    let format = try #require(MainMenu.make().item(withTitle: "Format")?.submenu)
    let titles = format.items.map { $0.isSeparatorItem ? "-" : $0.title }
    let expected = ["Align Left", "Align Center", "Align Right", "Align At =", "Align At .", "-",
                    "Align At Top", "Align At Center", "Align At Bottom", "-", "Color", "Line Spacing…", "Matrix"]
    #expect(Array(titles.prefix(expected.count)) == expected)

    let (_, v) = editor()
    type(v, "a=b")
    v.perform(EditCommand.newLine)
    type(v, "cc=d")
    func item(_ title: String) throws -> NSMenuItem { try #require(format.item(withTitle: title)) }
    // Center has the mark: the default.
    #expect(v.validateMenuItem(try item("Align At Center")))
    #expect(try item("Align At Center").state == .on && item("Align At Top").state == .off)
    v.alignAtEquals(nil)
    #expect(v.state.equation.root.items[0].template?.alignment() == .equals)
    v.alignAtDecimal(nil)
    #expect(v.state.equation.root.items[0].template?.alignment() == .decimal)
    v.alignAtTop(nil)
    #expect(v.state.equation.root.items[0].template?.verticalAlignment == .top)
    _ = v.validateMenuItem(try item("Align At Top"))
    _ = v.validateMenuItem(try item("Align At Center"))
    #expect(try item("Align At Top").state == .on && item("Align At Center").state == .off)
    v.alignAtBottom(nil)
    #expect(v.state.equation.root.items[0].template?.verticalAlignment == .bottom)
    v.alignAtCenter(nil)
    #expect(v.state.equation.root.items[0].template?.verticalAlignment == .center)
    // The menu items reach the view through the controller when the window is not key (#67).
    #expect(EditorWindowController.viewActions.contains(#selector(EquationView.alignAtTop(_:))))
    #expect(EditorWindowController.viewActions.contains(#selector(EquationView.alignAtEquals(_:))))
}

/// #164: Format > Color: the basic colors and Other…, with a mark on the current color, and
/// the status bar's Color area.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func formatColorMenuColorsTheSelectionAndTheNextCharacters() throws {
    let format = try #require(MainMenu.make().item(withTitle: "Format")?.submenu)
    let color = try #require(format.item(withTitle: "Color")?.submenu)
    #expect(color.items.map { $0.isSeparatorItem ? "-" : $0.title }
            == ["Black", "Red", "Green", "Blue", "Cyan", "Magenta", "Yellow", "-", "Other…", "Edit Color Menu…"])
    // Color comes after Align At Bottom and before Matrix, as in the 6.x menu.
    let titles = format.items.map(\.title)
    #expect(titles.firstIndex(of: "Color")! > titles.firstIndex(of: "Align At Bottom")!)
    #expect(titles.firstIndex(of: "Color")! < titles.firstIndex(of: "Matrix")!)
    #expect(EditorWindowController.viewActions.contains(#selector(EquationView.setColorFromMenu(_:))))

    let (c, v) = editor()
    func item(_ t: String) -> NSMenuItem { color.item(withTitle: t)! }
    _ = v.validateMenuItem(item("Black"))
    #expect(item("Black").state == .on)
    #expect(c.statusText.hasSuffix("Color: ■ Black"))
    v.setColorFromMenu(item("Red"))
    type(v, "x")
    let red = EquationColor(red: 255, green: 0, blue: 0)
    #expect(v.state.equation.root.items[0].char?.color == red)
    _ = v.validateMenuItem(item("Red"))
    _ = v.validateMenuItem(item("Black"))
    #expect(item("Red").state == .on && item("Black").state == .off)
    #expect(c.statusText.hasSuffix("Color: ■ Red"))
    // Other…: the prompt starts from the current color; its answer colors the selection.
    var asked: EquationColor??
    v.colorPrompt = { asked = $0; return EquationColor(red: 1, green: 2, blue: 3) }
    v.selectAll(nil)
    v.otherColor(nil)
    #expect(asked == .some(red))
    #expect(v.state.equation.root.items[0].char?.color == EquationColor(red: 1, green: 2, blue: 3))
    #expect(c.statusText.hasSuffix("Color: ■ #010203"))
    // The swatch is drawn in the color.
    c.updateStatus()
    let s = c.statusLabel.attributedStringValue
    let i = (s.string as NSString).range(of: StatusText.swatch).location
    let swatch = s.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor
    #expect(swatch.map { ColorMenu.rgb($0) } == EquationColor(red: 1, green: 2, blue: 3))
}
