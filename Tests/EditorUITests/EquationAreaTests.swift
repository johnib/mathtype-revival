import AppKit
import MathCore
import Testing
@testable import EditorUI

/// #155: the equation area scrolls and keeps the insertion point in view.
/// #156: drawing stays inside the equation area (not over the status bar).
@Suite(.noVisibleWindows) struct EquationAreaTests {}

extension EquationAreaTests {

@MainActor
private func areaSettings(_ name: String) -> EditorSettings {
    let suite = "MTRTests.area.\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    return EditorSettings(defaults: UserDefaults(suiteName: suite)!)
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
    // The status bar with its label and color swatch hidden: only black ink can come from the equation.
    c.statusLabel.isHidden = true
    content.subviews.filter { $0 is StatusColorView }.forEach { $0.isHidden = true }
    let status = NSRect(x: 0, y: 0, width: content.bounds.width, height: EditorWindowController.statusHeight - 2)
    #expect(try darkest(in: status, of: content) > 0.5, "equation ink in the status bar")
    // The equation itself is drawn (the test sees ink where there is some).
    #expect(try darkest(in: c.equationScrollView.frame, of: content) < 0.3)
}
}

