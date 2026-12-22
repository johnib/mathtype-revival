// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import Testing
@testable import EditorUI

/// #155: the equation area scrolls and keeps the insertion point in view.
/// #156: drawing stays inside the equation area (not over the status bar).
@Suite(.noVisibleWindows, .ownDefaults) struct EquationAreaTests {}

extension EquationAreaTests {

@MainActor
private func areaSettings(_ name: String) -> EditorSettings {
    EditorSettings(defaults: testDefaults("area.\(name)"))
}

@MainActor
private func type(_ c: EditorWindowController, _ text: String) {
    for ch in text { c.equationView.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
}

/// The insertion point is inside the part of the equation view that the window shows.
@MainActor
private func caretShows(_ v: EquationView) -> Bool {
    v.visibleRect.contains(v.caretRect)
}

@MainActor
@Test func wideEquationAt800PercentScrollsToKeepTheCaretInView() throws {
    let c = EditorWindowController(settings: areaSettings(#function))
    c.setZoom(8)
    type(c, "a+b+c+d+e+f+g+h")
    let v = c.equationView
    #expect(v.contentSize.width > c.window!.contentView!.bounds.width, "the equation is wider than the window")
    #expect(caretShows(v), "caret \(v.caretRect) visible \(v.visibleRect)")
    #expect(c.equationScrollView.hasHorizontalScroller)
    // Back to the start: the view scrolls back.
    for _ in 0..<15 { v.perform(EditCommand.moveLeft) }
    #expect(v.state.cursor.index == 0)
    #expect(caretShows(v), "caret \(v.caretRect) visible \(v.visibleRect)")
    #expect(v.visibleRect.minX == 0)
    // End again.
    v.perform(EditCommand.moveEnd)
    #expect(caretShows(v))
}

@MainActor
@Test func zoomingInKeepsTheCaretInViewAndZoomingOutFitsTheArea() throws {
    let c = EditorWindowController(settings: areaSettings(#function))
    type(c, "a+b+c+d+e+f")
    c.setZoom(8)
    #expect(caretShows(c.equationView))
    c.setZoom(1)
    let clip = c.equationScrollView.contentView.bounds.size
    #expect(c.equationView.frame.size == clip, "a small equation fills the area exactly, no scrolling")
    #expect(caretShows(c.equationView))
}

@MainActor
@Test func tallEquationInAShortWindowScrollsDownToTheCaret() throws {
    let c = EditorWindowController(settings: areaSettings(#function))
    c.setZoom(8)
    let v = c.equationView
    // Four lines (Return makes a pile): taller than the area at 800%.
    type(c, "a"); v.perform(EditCommand.newLine)
    type(c, "b"); v.perform(EditCommand.newLine)
    type(c, "c"); v.perform(EditCommand.newLine)
    type(c, "d")
    #expect(v.contentSize.height > c.equationScrollView.contentView.bounds.height)
    #expect(caretShows(v), "caret \(v.caretRect) visible \(v.visibleRect)")
    v.perform(EditCommand.moveUp); v.perform(EditCommand.moveUp); v.perform(EditCommand.moveUp)
    #expect(caretShows(v), "caret \(v.caretRect) visible \(v.visibleRect)")
}

@MainActor
@Test func windowResizeKeepsTheEquationViewFillingTheArea() throws {
    let c = EditorWindowController(settings: areaSettings(#function))
    type(c, "x")
    let w = try #require(c.window)
    var f = w.frame
    f.size.width += 200
    f.size.height += 100
    w.setFrame(f, display: false)
    #expect(c.equationView.frame.size == c.equationScrollView.contentView.bounds.size)
    #expect(c.equationView.frame.width >= c.window!.contentView!.bounds.width - 1)
}

/// Brightness of the darkest pixel of `rect` (view points, y up) in a picture of `view`.
@MainActor
private func darkest(in rect: NSRect, of view: NSView) throws -> CGFloat {
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let sx = CGFloat(rep.pixelsWide) / view.bounds.width, sy = CGFloat(rep.pixelsHigh) / view.bounds.height
    var low: CGFloat = 1
    for py in Int(rect.minY * sy)..<Int(rect.maxY * sy) {
        for px in Int(rect.minX * sx)..<Int(rect.maxX * sx) {
            // Bitmap rows go down from the top.
            // Over white (the window background is not in the picture).
            let color = rep.colorAt(x: px, y: rep.pixelsHigh - 1 - py)?.usingColorSpace(.deviceRGB)
            let b = color.map { $0.brightnessComponent * $0.alphaComponent + 1 - $0.alphaComponent } ?? 1
            low = min(low, b)
        }
    }
    return low
}

@MainActor
@Test func aTallEquationInAShortWindowDoesNotDrawOverTheStatusBar() throws {
    let c = EditorWindowController(settings: areaSettings(#function))
    let w = try #require(c.window)
    c.setZoom(8)
    // A fraction at 800%: much taller than the equation area of the smallest window.
    c.equationView.perform(EditorCommand.fraction)
    type(c, "a")
    c.equationView.perform(EditCommand.nextSlot)
    type(c, "b")
    w.setFrame(NSRect(origin: w.frame.origin, size: w.minSize), display: false)
    let content = try #require(w.contentView)
    // The status bar with its label hidden: only black ink can come from the equation.
    c.statusLabel.isHidden = true
    let status = NSRect(x: 0, y: 0, width: content.bounds.width, height: EditorWindowController.statusHeight - 2)
    #expect(try darkest(in: status, of: content) > 0.5, "equation ink in the status bar")
    // The equation itself is drawn (the test sees ink where there is some).
    #expect(try darkest(in: c.equationScrollView.frame, of: content) < 0.3)
}

/// #572: what the user moves to the left, and the tail of a large f, stays in the view.
@MainActor
@Test func inkAtTheLeftOfTheEquationShows() throws {
    let e = EditorDriver()
    e.type("xy"); e.press(.left); e.press(.left, modifiers: .shift)
    for _ in 0..<30 { e.press(.left, modifiers: .command) }
    let nudged = e.view.viewRect(e.view.row.inkBounds)
    #expect(e.view.bounds.contains(nudged) && nudged.minX >= e.view.margin.x - 0.5, "ink at \(nudged)")
    #expect(e.view.contentSize.width >= nudged.maxX + e.view.margin.x - 0.5)
    // The click and the highlight are where the letters are: the y did not move, the x shows 30 pixels to the left.
    let origin = e.view.baselineOrigin.x
    #expect(e.controller.ruler?.originX == origin, "the 0 of the ruler is at the start of the equation")
    for gap in [1, 2, 0] {
        e.click(e.point(EditorDriver.at(gap)))
        #expect(e.state.cursor == EditorDriver.at(gap))
        #expect(abs(e.view.caretRect.minX - (origin + CGFloat(e.view.currentFrame.caretX[gap]) * e.view.zoom)) <= 1)
    }

    let f = EditorDriver(Equation(root: Slot(items: [.char(Char("f", pointSize: 24))])))
    f.controller.setZoom(8)
    #expect(f.view.viewRect(f.view.row.inkBounds).minX >= f.view.margin.x - 0.5)
    #expect(f.controller.ruler?.originX == f.view.baselineOrigin.x - f.controller.equationScrollView.contentView.bounds.minX)
    // Nothing at the left: the equation starts at the margin.
    f.view.load(Equation(root: Slot(text: "b")))
    #expect(f.view.baselineOrigin.x == f.view.margin.x)
}

/// #572: in a small window, the letters at the left of the start are in the part that scrolls.
@MainActor
@Test func aScrollGetsToTheInkAtTheLeft() throws {
    let moved = Char("x", nudge: Nudge(dx: -400, dy: 0))
    let e = EditorDriver(Equation(root: Slot(items: [.char(moved)] + Slot(text: "y").items)))
    e.press(.left, .left)
    e.view.scroll(.zero)
    let ink = e.view.viewRect(e.view.row.inkBounds)
    #expect(ink.minX >= 0 && ink.minX < e.view.visibleRect.maxX && ink.maxX <= e.view.frame.maxX)
}
}
