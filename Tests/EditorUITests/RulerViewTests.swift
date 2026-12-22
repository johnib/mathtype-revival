// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import EditorUI

@MainActor
private func ruler() -> RulerView {
    RulerView(frame: NSRect(x: 0, y: 0, width: 516, height: RulerView.height))
}

/// A point on the scale (below the button strip) at `inches`.
@MainActor
private func scalePoint(_ r: RulerView, _ inches: Double) -> CGPoint {
    CGPoint(x: r.originX + CGFloat(inches) * 72 * r.zoom, y: RulerView.height - 8)
}

@MainActor
@Test(.noVisibleWindows) func rulerHeightAndDefaults() {
    let r = ruler()
    #expect(RulerView.height == 34)
    #expect(r.selectedKind == .left)
    #expect(r.tabStops.isEmpty)
    #expect(r.zoom == 2 && r.originX == 16)
    #expect(TabStopKind.allCases == [.left, .center, .right, .relational, .decimal])
    #expect(r.accessibilityRole() == .ruler)
}

@MainActor
@Test(.noVisibleWindows) func clickingAKindButtonSelectsIt() {
    let r = ruler()
    let b = r.buttonRect(.relational)
    r.click(at: CGPoint(x: b.midX, y: b.midY))
    #expect(r.selectedKind == .relational)
    #expect(r.tabStops.isEmpty) // a button click adds no stop
    r.selectKind(.decimal)
    #expect(r.selectedKind == .decimal)
    // Buttons sit left to right in kind order, in the strip above the scale.
    let xs = TabStopKind.allCases.map { r.buttonRect($0).minX }
    #expect(xs == xs.sorted() && Set(xs).count == 5)
    #expect(r.buttonRect(.left).maxY <= 16)
}

@MainActor
@Test(.noVisibleWindows) func clickOnTheScaleAddsAStopInInchesAtTheZoom() {
    let r = ruler()
    r.selectKind(.center)
    // Zoom 200%: 1 inch = 144 points from the margin.
    r.click(at: CGPoint(x: 16 + 144, y: RulerView.height - 8))
    #expect(r.tabStops == [TabStop(position: 1, kind: .center)])
    r.zoom = 1
    r.click(at: CGPoint(x: 16 + 36, y: RulerView.height - 8)) // 0.5 inch at 100%
    #expect(r.tabStops.map(\.position) == [0.5, 1])
    #expect(r.tabStops[0].kind == .center)
}

@MainActor
@Test(.noVisibleWindows) func newStopsSnapToASixteenthInch() {
    let r = ruler()
    // 0.53 inch -> 0.5 (8/16); 0.56 -> 0.5625 (9/16).
    r.click(at: scalePoint(r, 0.53))
    r.click(at: scalePoint(r, 1.56))
    #expect(r.tabStops.map(\.position) == [0.5, 1.5625])
}

@MainActor
@Test(.noVisibleWindows) func clickOnAStopRemovesIt() {
    let r = ruler()
    r.click(at: scalePoint(r, 1))
    r.click(at: scalePoint(r, 2))
    #expect(r.tabStops.count == 2)
    var p = scalePoint(r, 1)
    p.x += 2 // within 3 pt
    r.click(at: p)
    #expect(r.tabStops == [TabStop(position: 2, kind: .left)])
    // 5 pt away is not a hit: it adds a stop.
    p = scalePoint(r, 2)
    p.x += 5
    r.click(at: p)
    #expect(r.tabStops.count == 2)
}

@MainActor
@Test(.noVisibleWindows) func clicksLeftOfZeroAddNothing() {
    let r = ruler()
    r.click(at: CGPoint(x: 2, y: RulerView.height - 8))
    #expect(r.tabStops.isEmpty)
}
