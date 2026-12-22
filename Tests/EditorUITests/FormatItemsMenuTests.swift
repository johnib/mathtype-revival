// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
import MathCore
@testable import EditorUI

// #219: Format > Line Spacing…, Fence Alignment…, Inline Equation, Reset Nudge; Cmd+arrows
// nudge; Cmd+Shift+A rotates the fence alignment.

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

@MainActor
private func type(_ v: EquationView, _ s: String) {
    v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func formatMenuHasTheItemsInThe6xOrder() throws {
    let format = try #require(MainMenu.make().item(withTitle: "Format")?.submenu)
    let titles = format.items.map { $0.isSeparatorItem ? "-" : $0.title }
    let i = try #require(titles.firstIndex(of: "Color"))
    #expect(Array(titles[i...].prefix(7)) == ["Color", "Line Spacing…", "Matrix", "Fence Alignment…",
                                              "Inline Equation", "Reset Nudge", "-"])
    #expect(EditorWindowController.viewActions.contains(#selector(EquationView.resetNudge(_:))))
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func commandArrowsNudgeOnePixelAtTheZoom() {
    let c = EditorWindowController(settings: fresh())
    let v = c.equationView
    c.window?.makeFirstResponder(v)
    type(v, "ab")
    v.perform(EditCommand.selectLeft)
    v.zoom = 4
    let right = Keys.arrow(KeyCodes.rightArrow, .command), up = Keys.arrow(KeyCodes.upArrow, .command)
    for e in [right, right, up] where !v.performKeyEquivalent(with: e) { v.keyDown(with: e) }
    #expect(v.state.equation.root.items[1].char?.nudge == Nudge(dx: 0.5, dy: 0.25), "1/4 pt steps at 400%")
    #expect(v.state.equation.root.items[0].char?.nudge == nil)
    // Reset Nudge clears it.
    v.resetNudge(nil)
    #expect(v.state.equation.root.items[1].char?.nudge == nil)
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func lineSpacingDialogSetsTheLineAndConvertsUnits() throws {
    let d = LineSpacingDialog(percent: 150, fullPoints: 12)
    #expect(d.unitPopup.itemTitles == ["in", "cm", "pt", "pi", "%"])
    #expect(d.percent == 150)
    d.unitPopup.selectItem(withTitle: "pt")
    d.valueField.stringValue = "24"
    #expect(d.percent == 200, "24 pt at Full 12 pt")
    d.unitPopup.selectItem(withTitle: "pi")
    d.valueField.stringValue = "1"
    #expect(d.percent == 100)
    d.defaultButton.performClick(nil)
    #expect(d.percent == 150 && d.unitPopup.titleOfSelectedItem == "%")

    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    type(v, "a")
    var asked: Double?
    v.lineSpacingPrompt = { p, _ in asked = p; return 250 }
    v.lineSpacing(nil)
    #expect(asked == nil, "not in a pile: no dialog")
    v.perform(EditCommand.newLine)
    v.lineSpacingPrompt = { p, _ in asked = p; return 250 }
    v.lineSpacing(nil)
    #expect(asked == v.layoutEngine.spacing.lineSpacing, "starts from Define Spacing's line spacing")
    #expect(v.state.equation.root.items[0].template?.slots[1].lineSpacing == 250)
}

/// #441: Line Spacing… is off in the menu outside a pile line (it only beeped there), on
/// inside one.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func lineSpacingIsOffOutsideAPile() throws {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    let item = NSMenuItem(title: MainMenu.lineSpacingTitle, action: #selector(EquationView.lineSpacing(_:)), keyEquivalent: "")
    #expect(!v.validateMenuItem(item), "empty equation")
    type(v, "a")
    #expect(!v.validateMenuItem(item), "not in a pile")
    v.perform(EditCommand.newLine)
    #expect(v.validateMenuItem(item), "in a pile line")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func fenceAlignmentDialogSetsTheFenceAndTheDefaults() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let v = c.equationView
    v.perform(EditCommand.insertTemplate(.parentheses))
    var asked: (FenceAlignment?, FenceDefaults)?
    v.fenceAlignmentPrompt = { asked = ($0, $1); return (.centered, FenceDefaults(pointy: .content, other: .axis)) }
    v.fenceAlignment(nil)
    #expect(asked?.0 == .axis && asked?.1 == FenceDefaults())
    #expect(v.state.equation.root.items[0].template?.fenceAlignment == .centered)
    #expect(settings.fenceDefaults == FenceDefaults(pointy: .content, other: .axis))
    #expect(EditorSettings(defaults: settings.defaults).fenceDefaults.pointy == .content, "kept")
    // A new pointy fence takes its default.
    v.perform(EditCommand.moveRight)
    v.perform(EditCommand.insertTemplate(.fence(open: "\u{27E8}", close: "\u{27E9}")))
    #expect(v.state.equation.root.items[1].template?.fenceAlignment == .content)
    // Cmd+Shift+A: the next alignment.
    c.window?.makeFirstResponder(v)
    let rotate = Keys.letter("a", [.command, .shift])
    if !v.performKeyEquivalent(with: rotate) { v.keyDown(with: rotate) }
    #expect(v.state.equation.root.items[1].template?.fenceAlignment == .centered)
    // The dialog's controls.
    let d = FenceAlignmentDialog(current: nil, defaults: FenceDefaults())
    #expect(d.radios.count == 3 && d.radios.allSatisfy { !$0.isEnabled }, "no fence: only the defaults")
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func inlineEquationIsACheckItem() {
    let v = EquationView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    let item = NSMenuItem(title: "Inline Equation", action: #selector(EquationView.toggleInlineEquation(_:)), keyEquivalent: "")
    #expect(v.validateMenuItem(item) && item.state == .on)
    v.toggleInlineEquation(nil)
    _ = v.validateMenuItem(item)
    #expect(item.state == .off && !v.state.equation.isInline)
}

/// #238: the default popups were cut off at the alert's edge; they use short names that fit.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func fenceAlignmentDefaultPopupsFitTheAlert() {
    let d = FenceAlignmentDialog(current: .axis, defaults: FenceDefaults())
    d.pointyPopup.sizeToFit()
    #expect(d.pointyPopup.frame.width < 200, "\(d.pointyPopup.frame.width)")
    #expect(d.pointyPopup.itemTitles == ["On the axis", "Fit to contents", "Fit, then center"])
}

/// #239: both alerts carry the app icon, like the Matrix dialog.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func formatAlertsCarryTheAppIcon() {
    let icon = StatusIcon.bundleAppIcon().tiffRepresentation
    #expect(FenceAlignmentDialog(current: nil, defaults: FenceDefaults()).alert.icon?.tiffRepresentation == icon)
    #expect(LineSpacingDialog(percent: 150, fullPoints: 12).alert.icon?.tiffRepresentation == icon)
}
