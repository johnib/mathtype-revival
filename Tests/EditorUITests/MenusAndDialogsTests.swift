// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

/// #159: 6.x menu items and dialog parts from docs/reference/mathtype6-mac-ui.md sections 4 and 6:
/// the Preferences menu, View toggles for the toolbar parts and the ruler, the Matrix dialog's
/// column alignment, Define dialogs beside the equation with "Use for new equations".
@Suite(.noVisibleWindows, .ownDefaults) struct MenusAndDialogsTests {}

extension MenusAndDialogsTests {

@MainActor
private func prefs(_ name: String) -> EditorSettings {
    EditorSettings(defaults: testDefaults("menus.\(name)"))
}

@MainActor
private func submenu(_ main: NSMenu, _ title: String) throws -> NSMenu {
    try #require(main.item(withTitle: title)?.submenu)
}

// MARK: Preferences menu

@MainActor
@Test func preferencesMenuHasEquationPreferencesRoutedToTheEditor() throws {
    let main = MainMenu.make()
    let titles = main.items.map(\.title)
    let size = try #require(titles.firstIndex(of: "Size"))
    #expect(titles[size + 1] == "Preferences")
    #expect(titles[size + 2] == "Window")
    let eqPrefs = try submenu(try submenu(main, "Preferences"), MainMenu.equationPreferencesTitle)
    #expect(eqPrefs.items.map(\.title) == ["Load from Default Settings…", "Load from Preferences for New Equations",
                                           "Load from File…", "Save to Preferences for New Equations", "Save to File…"])
    let c = EditorWindowController(settings: prefs(#function))
    c.bindMenuTargets(in: main)
    #expect(eqPrefs.items.allSatisfy { $0.target === c })
}

@MainActor
@Test func equationPreferencesLoadAndSaveTheTablesForNewEquations() throws {
    let settings = prefs(#function)
    let c = EditorWindowController(settings: settings)
    var sizes = settings.sizes
    sizes.fullPoints = 20
    settings.setSizes(sizes, forNewEquations: false)
    #expect(c.equationView.layoutEngine.sizes.fullPoints == 20)
    c.loadPreferencesForNewEquations(nil)
    #expect(settings.sizes.fullPoints == 12)
    settings.setSizes(sizes, forNewEquations: false)
    c.savePreferencesForNewEquations(nil)
    #expect(EditorSettings(defaults: settings.defaults).sizes.fullPoints == 20)
    // Load from Default Settings asks first; Cancel keeps the values.
    let p = NoVisibleWindows.presenter
    p.alertResponse = .alertSecondButtonReturn
    c.loadFactoryPreferences(nil)
    #expect(settings.sizes.fullPoints == 20)
    p.alertResponse = .alertFirstButtonReturn
    defer { p.alertResponse = .alertSecondButtonReturn }
    c.loadFactoryPreferences(nil)
    #expect(settings.sizes.fullPoints == 12)
    #expect(c.equationView.layoutEngine.sizes.fullPoints == 12)
    // Not saved: new equations still get 20.
    #expect(EditorSettings(defaults: settings.defaults).sizes.fullPoints == 20)
}

// MARK: View toggles

@MainActor
@Test func viewMenuHasTheBarToolbarAndRulerTogglesOnCommandOption() throws {
    let view = try submenu(MainMenu.make(), "View")
    let toggles = view.items.filter {
        $0.action == #selector(EditorWindowController.toggleToolbarPart(_:))
            || $0.action == #selector(EditorWindowController.toggleToolbar(_:))
            || $0.action == #selector(EditorWindowController.toggleRuler(_:))
    }
    #expect(toggles.map(\.title) == ["Symbol Palettes", "Template Palettes", "Small Bar", "Large Tabbed Bar",
                                     "Small Tabbed Bar", "Toolbar", "Ruler"])
    #expect(toggles.map(\.keyEquivalent) == ["k", "t", "f", "l", "s", "b", "r"])
    #expect(toggles.allSatisfy { $0.keyEquivalentModifierMask == [.command, .option] })
}

@MainActor
@Test func viewTogglesHideAndShowToolbarPartsAndTheRuler() throws {
    let settings = prefs(#function)
    let c = EditorWindowController(settings: settings)
    let toolbar = try #require(c.paletteToolbar)
    let ruler = try #require(c.ruler)
    let main = MainMenu.make()
    let view = try submenu(main, "View")
    c.bindMenuTargets(in: main)
    func item(_ title: String) throws -> NSMenuItem { try #require(view.item(withTitle: title)) }
    func checked(_ title: String) throws -> Bool { let i = try item(title); _ = c.validateMenuItem(i); return i.state == .on }
    let fullToolbar = toolbar.frame.height
    let area = c.equationScrollView.frame.height
    #expect(try checked("Small Bar"))
    #expect(try checked("Toolbar"))
    #expect(try checked("Ruler"))

    // Small Bar off: the toolbar is shorter, the bar cells are gone, the equation area is taller.
    let smallBar = try item("Small Bar")
    c.toggleToolbarPart(smallBar)
    #expect(try !checked("Small Bar"))
    #expect(toolbar.barCells.isEmpty)
    #expect(toolbar.frame.height < fullToolbar)
    #expect(c.equationScrollView.frame.height > area)
    #expect(abs(toolbar.frame.minY - ruler.frame.maxY) < 0.5)
    #expect(abs(ruler.frame.minY - c.equationScrollView.frame.maxY) < 0.5)
    #expect(toolbar.buttons.count == 20 && toolbar.tabStrip != nil)

    // Both tabbed bars off: no tab row.
    c.toggleToolbarPart(try item("Large Tabbed Bar"))
    c.toggleToolbarPart(try item("Small Tabbed Bar"))
    #expect(toolbar.tabStrip == nil && toolbar.tabCells.isEmpty)
    #expect(toolbar.frame.height == PaletteToolbarView.height(for: [.symbolPalettes, .templatePalettes]))

    // Ruler off, then the whole toolbar off: the equation area runs to the top.
    c.toggleRuler(nil)
    #expect(ruler.isHidden)
    #expect(try !checked("Ruler"))
    #expect(abs(toolbar.frame.minY - c.equationScrollView.frame.maxY) < 0.5)
    c.toggleToolbar(nil)
    #expect(toolbar.isHidden)
    let content = try #require(c.window?.contentView)
    #expect(abs(c.equationScrollView.frame.maxY - content.bounds.height) < 0.5)
    // Part items are off while the whole toolbar is hidden.
    #expect(!c.validateMenuItem(try item("Symbol Palettes")))

    // Kept for the next window.
    let again = EditorWindowController(settings: EditorSettings(defaults: settings.defaults))
    #expect(again.paletteToolbar?.isHidden == true)
    #expect(again.ruler?.isHidden == true)
    #expect(again.settings.workspace.parts == [.symbolPalettes, .templatePalettes])

    // All back.
    c.toggleToolbar(nil)
    c.toggleRuler(nil)
    for title in ["Small Bar", "Large Tabbed Bar", "Small Tabbed Bar"] { c.toggleToolbarPart(try item(title)) }
    #expect(toolbar.frame.height == fullToolbar)
    #expect(toolbar.barCells.count == PaletteCatalog.smallBar.count)
    #expect(abs(c.equationScrollView.frame.height - area) < 0.5)
}

// MARK: Define dialogs

/// Runs `body` with the dialogs placed on a screen of the test's own (#448): the placement
/// then does not depend on the Mac's display (the CI runner's is small).
@MainActor
private func onScreen<T>(_ frame: @escaping @MainActor (NSWindow) -> NSRect, _ body: () throws -> T) rethrows -> T {
    let saved = DefineDialog.screenFrame
    defer { DefineDialog.screenFrame = saved }
    DefineDialog.screenFrame = { frame($0) }
    return try body()
}

/// A screen with room on every side of the editor window.
@MainActor
private func roomyScreen(_ w: NSWindow) -> NSRect { w.frame.insetBy(dx: -2_000, dy: -1_500) }

@MainActor
@Test func defineDialogsOpenBesideTheEditorNotAsASheet() throws {
    try onScreen({ roomyScreen($0) }) { try defineDialogsOpenBeside() }
}

@MainActor
private func defineDialogsOpenBeside() throws {
    let p = NoVisibleWindows.presenter
    let c = EditorWindowController(settings: prefs("defineDialogsOpenBesideTheEditorNotAsASheet()"))
    let window = try #require(c.window)
    for open in [c.defineSizes, c.defineSpacing, c.defineStyles] {
        open(nil)
        let d = try #require(c.openDialog)
        #expect(!d.presentsAsSheet)
        #expect(!p.sheets.contains { $0 === d.panel })
        #expect(p.shown.contains { $0 === d.panel })
        #expect(!d.panel.frame.intersects(window.frame), "\(d.panel.title) covers the equation")
        #expect(d.forNewEquationsBox?.title == "Use for new equations")
        #expect(d.forNewEquationsBox?.state == .on)
        d.pressOK()
        #expect(c.openDialog == nil)
    }
    // Other Size stays a sheet, with no "Use for new equations".
    c.otherSize(nil)
    let other = try #require(c.openDialog)
    #expect(p.sheets.contains { $0 === other.panel })
    #expect(other.forNewEquationsBox == nil)
    other.pressOK()
}

/// #448: on a screen too small for the editor and the dialog side by side (the CI runner's,
/// 1024 x 768), the dialog is still a panel, not a sheet, and stays on the screen. #451: it
/// covers part of the editor then, but not its title bar and toolbar.
@MainActor
@Test func defineDialogsOnASmallScreenStayPanelsOnTheScreen() throws {
    let small: @MainActor (NSWindow) -> NSRect = { w in NSRect(x: w.frame.midX - 512, y: w.frame.midY - 384, width: 1024, height: 743) }
    try onScreen(small) {
        let p = NoVisibleWindows.presenter
        let c = EditorWindowController(settings: prefs(#function))
        let window = try #require(c.window)
        let screen = small(window)
        var avoided = 0
        for open in [c.defineSizes, c.defineSpacing, c.defineStyles] {
            open(nil)
            let d = try #require(c.openDialog)
            #expect(!d.presentsAsSheet && !p.sheets.contains { $0 === d.panel })
            #expect(screen.contains(d.panel.frame), "\(d.panel.title) \(d.panel.frame) off the screen \(screen)")
            let f = window.frame
            let toolbar = NSRect(x: f.minX, y: f.minY + c.equationScrollView.frame.maxY,
                                 width: f.width, height: f.height - c.equationScrollView.frame.maxY)
            // Room for it below, above or beside the toolbar band: it must not cover the toolbar.
            let p = d.panel.frame.size
            let avoidable = p.height <= toolbar.minY - screen.minY || p.height <= screen.maxY - toolbar.maxY
                || p.width <= toolbar.minX - screen.minX || p.width <= screen.maxX - toolbar.maxX
            if avoidable {
                #expect(!d.panel.frame.intersects(toolbar), "\(d.panel.title) \(d.panel.frame) covers the toolbar \(toolbar)")
            }
            avoided += avoidable ? 1 : 0
            d.pressOK()
        }
        #expect(avoided >= 1, "Define Sizes fits below the toolbar on this screen")
    }
}

@MainActor
@Test func defineDialogBesideTheFastInsertPanelFloatsWithIt() throws {
    try onScreen({ roomyScreen($0) }) { try defineDialogBesideTheFastInsertPanel() }
}

@MainActor
private func defineDialogBesideTheFastInsertPanel() throws {
    let c = EditorWindowController(settings: prefs("defineDialogBesideTheFastInsertPanelFloatsWithIt()"), keepsHostInFront: true)
    let window = try #require(c.window)
    #expect(window is EditorPanel)
    c.defineSizes(nil)
    let d = try #require(c.openDialog)
    #expect(NoVisibleWindows.presenter.shown.contains { $0 === d.panel })
    #expect(d.panel.level == window.level)
    #expect(d.panel.styleMask.contains(.nonactivatingPanel))
    #expect(!d.panel.hidesOnDeactivate)
    #expect(!d.panel.frame.intersects(window.frame))
    d.pressOK()
    #expect(c.openDialog == nil)
    // The scroll view and the tab elements work in the panel too.
    #expect(c.equationView.enclosingScrollView === c.equationScrollView)
    let tabs = try #require(c.paletteToolbar?.tabStrip?.accessibilityChildren())
    #expect(tabs.count == PaletteCatalog.tabs.count)
}

@Test func definePanelGoesWhereItDoesNotCoverTheEditor() {
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    let size = NSSize(width: 400, height: 300)
    // Room on the right.
    let right = DefineDialog.origin(for: size, beside: NSRect(x: 100, y: 300, width: 520, height: 500), in: screen)
    #expect(right == NSPoint(x: 628, y: 500))
    // No room on the right: on the left.
    let left = DefineDialog.origin(for: size, beside: NSRect(x: 900, y: 300, width: 520, height: 500), in: screen)
    #expect(left == NSPoint(x: 492, y: 500))
    // A wide editor: below it.
    let wide = NSRect(x: 100, y: 400, width: 1200, height: 450)
    let below = DefineDialog.origin(for: size, beside: wide, in: screen)
    #expect(!NSRect(origin: below, size: size).intersects(wide))
    #expect(screen.contains(NSRect(origin: below, size: size)))
    // #451: no free room (the runner's 1024 x 743): a corner of the screen that keeps the
    // editor's top 150 pt clear and covers the least of the rest.
    let small = NSRect(x: 0, y: 0, width: 1024, height: 743)
    let editor = NSRect(x: 254, y: 140, width: 516, height: 490)
    let panel = NSSize(width: 440, height: 314)
    let corner = NSRect(origin: DefineDialog.origin(for: panel, beside: editor, in: small, toolbarHeight: 150), size: panel)
    #expect(small.contains(corner))
    #expect(!corner.intersects(NSRect(x: editor.minX, y: editor.maxY - 150, width: editor.width, height: 150)))
    let covered = corner.intersection(editor)
    #expect(covered.width * covered.height < 0.5 * panel.width * panel.height, "\(corner)")
    // Without a toolbar to keep clear, still on the screen and the least covered.
    #expect(small.contains(NSRect(origin: DefineDialog.origin(for: panel, beside: editor, in: small), size: panel)))
}

@MainActor
@Test func useForNewEquationsOffChangesThisEquationOnly() throws {
    let settings = prefs(#function)
    let c = EditorWindowController(settings: settings)
    c.defineSizes(nil)
    let d = try #require(c.openDialog as? DefineSizesDialog)
    d.fields[.full]?.stringValue = "18"
    d.forNewEquationsBox?.state = .off
    d.pressOK()
    #expect(settings.sizes.fullPoints == 18)
    #expect(c.equationView.layoutEngine.sizes.fullPoints == 18)
    #expect(EditorSettings(defaults: settings.defaults).sizes.fullPoints == 12, "saved for new equations")
    // The next equation starts from the preferences for new equations.
    let next = EditorWindowController(settings: settings)
    #expect(next.equationView.layoutEngine.sizes.fullPoints == 12)

    // With the box on (the default), the value is kept for new equations too.
    next.defineSpacing(nil)
    let s = try #require(next.openDialog as? DefineSpacingDialog)
    s.fields[.fractionBarOverhang]?.stringValue = "20"
    s.pressOK()
    #expect(EditorSettings(defaults: settings.defaults).spacing[.fractionBarOverhang] == 20)
}

@MainActor
@Test func useForNewEquationsOffForOneTableKeepsTheOthersUnsaved() throws {
    let settings = prefs(#function)
    var styles = settings.styles
    styles[.text] = StyleFont("Courier")
    settings.setStyles(styles, forNewEquations: false)
    var sizes = settings.sizes
    sizes.fullPoints = 16
    settings.setSizes(sizes)
    let stored = EditorSettings(defaults: settings.defaults)
    #expect(stored.sizes.fullPoints == 16)
    #expect(stored.styles[.text] == StyleFont("Times"), "the unsaved style change stays unsaved")
}

// MARK: Matrix dialog

/// Answers OK after choosing a column alignment in the Matrix dialog.
@MainActor
private final class MatrixAnswer: WindowPresenter {
    let alignment: String
    var asked: [String] = []
    init(_ alignment: String) { self.alignment = alignment }
    func show(_ window: NSWindow) {}
    func releaseKeyboard(of window: NSWindow) {}
    func beginSheet(_ sheet: NSWindow, on parent: NSWindow) {}
    func showChild(_ child: NSWindow, of parent: NSWindow) {}
    func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse {
        let popup = alert.accessoryView?.subviews.compactMap { $0 as? NSPopUpButton }.first
        asked.append(popup?.titleOfSelectedItem ?? "")
        popup?.selectItem(withTitle: alignment)
        return .alertFirstButtonReturn
    }
}

@MainActor
@Test func matrixDialogHasColumnAlignment() throws {
    let d = MatrixDialog(MatrixSpec(rows: 3, columns: 2))
    #expect(d.alignmentPopup.itemTitles == ["Left", "Center", "Right", "At =", "At ."])
    #expect(d.alignmentPopup.titleOfSelectedItem == "Center")
    #expect(d.spec == MatrixSpec(rows: 3, columns: 2, columnAlignment: .center))
    d.alignmentPopup.selectItem(withTitle: "Right")
    d.columnsField.stringValue = "4"
    #expect(d.spec == MatrixSpec(rows: 3, columns: 4, columnAlignment: .right))
    d.rowsField.stringValue = "0"
    #expect(d.spec == nil)

    let answer = MatrixAnswer("Left")
    let saved = Presentation.presenter
    Presentation.presenter = answer
    defer { Presentation.presenter = saved }
    #expect(MatrixDialog.run(MatrixSpec(rows: 2, columns: 2, columnAlignment: .right))
            == MatrixSpec(rows: 2, columns: 2, columnAlignment: .left))
    #expect(answer.asked == ["Right"], "the dialog starts from the given alignment")
}

@MainActor
@Test func matrixDialogAlignmentGoesToEveryColumn() throws {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    v.matrixPrompt = { _ in MatrixSpec(rows: 2, columns: 3, columnAlignment: .left) }
    #expect(v.perform(EditorCommand.matrixDialog))
    let m = try #require(v.state.equation.root.items.first?.template)
    #expect(m.kind == .matrix(rows: 2, columns: 3))
    #expect((0..<3).map { m.alignment(column: $0) } == [.left, .left, .left])

    // Change Matrix starts from the alignment and sets it with the size.
    var asked: MatrixSpec?
    v.matrixPrompt = { asked = $0; return MatrixSpec(rows: 2, columns: 2, columnAlignment: .right) }
    #expect(v.perform(EditorCommand.changeMatrix))
    #expect(asked == MatrixSpec(rows: 2, columns: 3, columnAlignment: .left))
    let changed = try #require(v.state.equation.root.items.first?.template)
    #expect(changed.kind == .matrix(rows: 2, columns: 2))
    #expect((0..<2).map { changed.alignment(column: $0) } == [.right, .right])

    // Back to Center: the default, stored as no alignments.
    v.matrixPrompt = { _ in MatrixSpec(rows: 2, columns: 2, columnAlignment: .center) }
    #expect(v.perform(EditorCommand.changeMatrix))
    #expect(v.state.equation.root.items.first?.template?.alignments == [])
    // Nothing to change: false, no undo step.
    let before = v.state
    #expect(!v.perform(EditorCommand.changeMatrix))
    #expect(v.state == before)
}
}

extension MenusAndDialogsTests {
/// #167: the Rows and Columns fields have the same width and left edge.
@MainActor
@Test func matrixDialogFieldsLineUp() throws {
    let d = MatrixDialog(MatrixSpec(rows: 2, columns: 2))
    let grid = try #require(d.alert.accessoryView)
    grid.layoutSubtreeIfNeeded()
    let rows = d.rowsField.frame, columns = d.columnsField.frame
    #expect(rows.width == columns.width, "rows \(rows) columns \(columns)")
    #expect(rows.minX == columns.minX, "rows \(rows) columns \(columns)")
    #expect(rows.width >= 50)
}
}

extension MenusAndDialogsTests {
/// #172: the next equation opens with the tab chosen last, as MathType does.
@MainActor
@Test func theChosenTabIsKeptForTheNextEquation() throws {
    let settings = prefs(#function)
    let c = EditorWindowController(settings: settings)
    let toolbar = try #require(c.paletteToolbar)
    #expect(toolbar.selectedTab == 0)
    // A click (the strip's selection) on Trig.
    let strip = try #require(toolbar.tabStrip)
    strip.selected = 5
    let next = EditorWindowController(settings: EditorSettings(defaults: settings.defaults))
    let t = try #require(next.paletteToolbar)
    #expect(t.selectedTab == 5)
    #expect(t.tabCells.map(\.item) == PaletteCatalog.tabs[5].large + PaletteCatalog.tabs[5].small)
    #expect(t.tabStrip?.accessibilityValue() as? String == PaletteCatalog.tabs[5].name)
    // AXPress on a tab is kept too.
    let tabs = try #require(t.tabStrip?.accessibilityChildren() as? [NSAccessibilityElement])
    #expect(tabs[2].accessibilityPerformPress())
    #expect(EditorWindowController(settings: EditorSettings(defaults: settings.defaults)).paletteToolbar?.selectedTab == 2)
}
}

/// #164: the Matrix dialog's At = / At . column alignment and its row alignment reach the matrix.
@MainActor
@Test func matrixDialogHasRowAlignmentAndAlignAt() throws {
    let d = MatrixDialog(MatrixSpec(rows: 2, columns: 2))
    #expect(d.rowAlignmentPopup.itemTitles == ["Top", "Baseline", "Bottom"])
    #expect(d.rowAlignmentPopup.titleOfSelectedItem == "Baseline")
    d.rowAlignmentPopup.selectItem(withTitle: "Bottom")
    d.alignmentPopup.selectItem(withTitle: "At .")
    #expect(d.spec == MatrixSpec(rows: 2, columns: 2, columnAlignment: .decimal, rowAlignment: .bottom))
    #expect(MatrixDialog(MatrixSpec(rows: 1, columns: 1, rowAlignment: .top)).rowAlignmentPopup.titleOfSelectedItem == "Top")

    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    v.matrixPrompt = { _ in MatrixSpec(rows: 2, columns: 2, columnAlignment: .equals, rowAlignment: .top) }
    #expect(v.perform(EditorCommand.matrixDialog))
    let m = try #require(v.state.equation.root.items.first?.template)
    #expect(m.alignments == [.equals, .equals] && m.rowAlignments == [.top, .top])
    // Change Matrix starts from the row alignment; only a row change is a change.
    var asked: MatrixSpec?
    v.matrixPrompt = { asked = $0; return MatrixSpec(rows: 2, columns: 2, columnAlignment: .equals, rowAlignment: .bottom) }
    #expect(v.perform(EditorCommand.changeMatrix))
    #expect(asked?.rowAlignment == .top)
    #expect(v.state.equation.root.items.first?.template?.rowAlignments == [.bottom, .bottom])
    v.matrixPrompt = { _ in MatrixSpec(rows: 2, columns: 2, columnAlignment: .center, rowAlignment: .baseline) }
    #expect(v.perform(EditorCommand.changeMatrix))
    #expect(v.state.equation.root.items.first?.template?.rowAlignments == [], "the default is stored as none")
}

/// #164: Equal column widths / row heights and partition lines in the Matrix dialog.
@MainActor
@Test func matrixDialogSetsEqualSizesAndPartitionLines() throws {
    let d = MatrixDialog(MatrixSpec(rows: 2, columns: 3))
    #expect(d.equalColumnsCheckbox.title == "Equal column widths" && d.equalRowsCheckbox.title == "Equal row heights")
    #expect(d.clearLinesButton.title == "Clear all lines")
    let preview = d.linesPreview
    preview.frame = NSRect(x: 0, y: 0, width: 120, height: 80)
    // Columns are 40 wide, rows 40 tall: x = 40 is the first column boundary, y = 40 the row one.
    #expect(preview.click(at: NSPoint(x: 41, y: 10)))
    #expect(preview.columnLines == [.solid, .none])
    preview.click(at: NSPoint(x: 39, y: 70))
    #expect(preview.columnLines == [.dashed, .none], "a second click: the next style")
    #expect(preview.click(at: NSPoint(x: 100, y: 41)))
    #expect(preview.rowLines == [.solid])
    #expect(!preview.click(at: NSPoint(x: 20, y: 20)), "inside a cell: no boundary")
    d.equalColumnsCheckbox.state = .on
    #expect(d.spec == MatrixSpec(rows: 2, columns: 3, equalColumnWidths: true, columnLines: [.dashed, .none], rowLines: [.solid]))
    // Fewer columns drop the lines that are gone.
    d.columnsField.stringValue = "2"
    d.sizeChanged()
    #expect(d.spec?.columnLines == [.dashed])
    d.clearLinesButton.performClick(nil)
    #expect(d.spec?.columnLines == [] && d.spec?.rowLines == [])

    // The view applies them as one undo step; Change Matrix starts from them.
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    let spec = MatrixSpec(rows: 2, columns: 2, equalColumnWidths: true, equalRowHeights: true,
                          columnLines: [.dotted], rowLines: [.solid])
    v.matrixPrompt = { _ in spec }
    #expect(v.perform(EditorCommand.matrixDialog))
    let m = try #require(v.state.equation.root.items.first?.template)
    #expect(m.equalColumnWidths && m.equalRowHeights && m.columnLines == [.dotted] && m.rowLines == [.solid])
    var asked: MatrixSpec?
    v.matrixPrompt = { asked = $0; return MatrixSpec(rows: 2, columns: 2) }
    #expect(v.perform(EditorCommand.changeMatrix))
    #expect(asked == spec)
    let cleared = try #require(v.state.equation.root.items.first?.template)
    #expect(!cleared.equalColumnWidths && cleared.columnLines.isEmpty && cleared.rowLines.isEmpty)
}
