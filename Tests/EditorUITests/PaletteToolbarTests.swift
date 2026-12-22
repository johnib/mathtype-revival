// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

@MainActor
@Test(.noVisibleWindows) func toolbarHasTenAndTenButtonsAndEighteenBarCells() {
    let t = PaletteToolbarView()
    #expect(t.buttons.count == 20)
    #expect(t.buttons.prefix(10).map(\.palette.id) == PaletteCatalog.symbolPalettes.map(\.id))
    #expect(t.buttons.suffix(10).map(\.palette.id) == PaletteCatalog.templatePalettes.map(\.id))
    #expect(t.barCells.count == 18)
    // Rows run top to bottom: row 1, row 2, small bar.
    #expect(t.buttons[0].frame.minY < t.buttons[10].frame.minY)
    #expect(t.buttons[10].frame.maxY < t.barCells[0].frame.minY)
    // Tooltips: name and shortcut.
    #expect(t.barCells.first { $0.item.name == "Full-size fraction" }?.toolTip == "Full-size fraction  ⌘F")
}

@MainActor
@Test(.noVisibleWindows) func selectingATabShowsItsBars() {
    let t = PaletteToolbarView()
    #expect(t.selectedTab == 0)
    #expect(t.tabCells.count == PaletteCatalog.tabs[0].large.count + PaletteCatalog.tabs[0].small.count)
    t.selectTab(3)
    #expect(t.selectedTab == 3)
    #expect(t.tabCells.map(\.item) == PaletteCatalog.tabs[3].large + PaletteCatalog.tabs[3].small)
    t.selectTab(8)
    #expect(t.tabCells.isEmpty) // Tab 9 is empty by default
}

@MainActor
@Test(.noVisibleWindows) func editorWindowHasToolbarAboveTheEquation() throws {
    let c = EditorWindowController()
    let toolbar = try #require(c.paletteToolbar)
    #expect(toolbar.frame.minY >= c.equationScrollView.frame.maxY)
    #expect(c.window!.frame.width >= PaletteToolbarView.minimumWidth)
    c.installPalettes() // a second call does not add a second toolbar
    #expect(c.window!.contentView!.subviews.filter { $0 is PaletteToolbarView }.count == 1)
}

@MainActor
@Test(.noVisibleWindows) func symbolPickInsertsTheCharacter() throws {
    let c = EditorWindowController()
    let toolbar = try #require(c.paletteToolbar)
    let le = PaletteCatalog.symbolPalettes[0].items[0]
    #expect(le.name == "Less than or equal to")
    toolbar.onPick?(le)
    #expect(c.equationView.state.equation.root.items.map { $0.char?.scalar } == ["≤"])
    // A small bar cell click goes the same way.
    let pi = try #require(toolbar.barCells.first)
    pi.pick()
    #expect(c.equationView.accessibilityValue() as? String == "≤π")
}

@MainActor
@Test(.noVisibleWindows) func pendingAndUnhandledPicksAreNoOps() {
    let view = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    let before = view.state
    #expect(!PaletteRouter.perform(.pending("example.pending"), on: view))
    #expect(view.state == before)
    // Commands of later milestones (nudge) do nothing and do not crash.
    #expect(!PaletteRouter.perform(.command(.nudge(.left)), on: view))
    #expect(view.state == before)
    // Matrix edits outside a matrix do nothing.
    #expect(!PaletteRouter.perform(.command(.matrixEdit(.addRowBelow)), on: view))
    #expect(view.state == before)
    let fresh = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    #expect(PaletteRouter.perform(.command(.greekCharacter("α")), on: fresh))
    #expect(fresh.accessibilityValue() as? String == "α")
}

@MainActor
@Test(.noVisibleWindows) func hoverShowsNameAndShortcutInTheStatusBar() throws {
    let c = EditorWindowController()
    let toolbar = try #require(c.paletteToolbar)
    let normal = c.statusLabel.stringValue
    toolbar.onHover?(PaletteCatalog.templatePalettes[8].items[2])
    #expect(c.statusLabel.stringValue == "2 by 2 matrix  ⌃M, 2")
    toolbar.onHover?(nil)
    #expect(c.statusLabel.stringValue == normal)
}

@MainActor
@Test(.noVisibleWindows) func popupGridHasEveryItemInReadingOrder() {
    let p = PaletteCatalog.symbolPalettes[3]
    let popup = PalettePopup(palette: p, onPick: { _ in }, onHover: { _ in })
    #expect(popup.cells.map(\.item) == p.items)
    // 4 x 4: item 4 starts row 2 at the left.
    #expect(popup.cells[4].frame.minX == popup.cells[0].frame.minX)
    #expect(popup.cells[4].frame.minY < popup.cells[0].frame.minY)
    #expect(popup.cells[1].frame.minX > popup.cells[0].frame.minX)
}

/// Issue #36: a palette symbol keeps its MathType style instead of the automatic one.
@MainActor
@Test(.noVisibleWindows) func paletteSymbolsInsertWithTheirOwnStyle() throws {
    let view = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    let items = PaletteCatalog.symbolPalettes.flatMap(\.items)
    let reals = try #require(items.first { $0.name == "Real numbers" })
    #expect(PaletteRouter.perform(reals.action, on: view))
    let ch = try #require(view.state.equation.root.items.last?.char)
    #expect(ch.scalar == "ℝ")
    #expect(ch.style == .extraMath)
    #expect(view.state.currentSlot.resolved().last?.style == .extraMath) // not Variable
    #expect(StatusText.make(state: view.state, zoom: 2).hasPrefix("Style: Extra Math "))
    // An item without a style still takes the Math style.
    let le = PaletteCatalog.symbolPalettes[0].items[0]
    #expect(PaletteRouter.perform(le.action, on: view))
    #expect(view.state.equation.root.items.last?.char?.style == nil)
}

/// The M2 template palette items insert their templates.
@MainActor
@Test(.noVisibleWindows) func paletteTemplateItemsInsertM2Templates() {
    let byCommand = Dictionary(EquationView.templates.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
    let items = PaletteCatalog.templatePalettes.flatMap(\.items).filter { $0.action.command.map { byCommand[$0] != nil } ?? false }
    #expect(Set(items.compactMap { $0.action.command }).count == TemplateKind.simpleKinds.count)
    for item in items {
        let view = EquationView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        #expect(PaletteRouter.perform(item.action, on: view), "\(item.name)")
        #expect(view.state.equation.root.items.first?.template?.kind == byCommand[item.action.command!], "\(item.name)")
    }
}

/// #160: each tab is an AXRadioButton with its name that AXPress brings to the front.
@MainActor
@Test(.noVisibleWindows) func tabsAreRadioButtonsForAccessibility() throws {
    let t = PaletteToolbarView()
    let strip = try #require(t.tabStrip)
    #expect(strip.accessibilityRole() == .tabGroup)
    let tabs = try #require(strip.accessibilityChildren() as? [NSAccessibilityElement])
    try #require(tabs.count == PaletteCatalog.tabs.count)
    #expect(tabs.map { $0.accessibilityTitle() ?? "" } == PaletteCatalog.tabs.map(\.name))
    #expect(tabs.allSatisfy { $0.accessibilityRole() == .radioButton })
    #expect(tabs.allSatisfy { ($0.accessibilityParent() as AnyObject?) === strip })
    #expect(tabs.map { $0.accessibilityValue() as? Int } == [1, 0, 0, 0, 0, 0, 0, 0, 0])
    #expect(tabs[3].accessibilityPerformPress())
    #expect(t.selectedTab == 3)
    #expect(t.tabCells.map(\.item) == PaletteCatalog.tabs[3].large + PaletteCatalog.tabs[3].small)
    #expect(tabs[3].accessibilityValue() as? Int == 1 && tabs[0].accessibilityValue() as? Int == 0)
    #expect(strip.accessibilityValue() as? String == PaletteCatalog.tabs[3].name)
}

/// #237: one Color area in the status bar, the "Color: ■ <name>" of the status text. A second
/// swatch view at the right edge stayed black.
@MainActor
@Test(.noVisibleWindows) func statusBarHasOneColorArea() throws {
    let c = EditorWindowController()
    let content = try #require(c.window?.contentView)
    let statusViews = content.subviews.filter { $0.frame.maxY <= EditorWindowController.statusHeight && $0 !== c.statusLabel }
    #expect(statusViews.allSatisfy { $0 is NSBox }, "only the separator beside the label: \(statusViews)")
    #expect(c.statusText.components(separatedBy: "Color:").count == 2)
    #expect(c.statusLabel.frame.maxX > content.bounds.width - 20, "the label takes the whole bar")
}
