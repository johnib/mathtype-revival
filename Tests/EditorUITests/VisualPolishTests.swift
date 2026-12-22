// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import EditorUI

/// Draws `body` into a bitmap of `size` points (1 px per point).
@MainActor
private func render(_ size: CGSize, _ body: () -> Void) throws -> NSBitmapImageRep {
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    body()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// Color at a point in y-up view coordinates.
private func color(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> NSColor {
    rep.colorAt(x: x, y: rep.pixelsHigh - 1 - y)!.usingColorSpace(.deviceRGB)!
}

@MainActor
@Test(.noVisibleWindows) func bevelIsGlossyWithHighlightAndBorder() throws {
    let rect = NSRect(x: 0, y: 0, width: 50, height: 22)
    let rep = try render(rect.size) { PaletteMetrics.drawBevel(rect, hover: false, pressed: false) }
    let upper = color(rep, 25, 16).brightnessComponent
    let lower = color(rep, 25, 6).brightnessComponent
    #expect(upper > lower + 0.03, "top half lighter than the bottom half")
    // Crisp step at the middle, not a smooth ramp.
    #expect(color(rep, 25, 11).brightnessComponent - color(rep, 25, 10).brightnessComponent > 0.03)
    #expect(color(rep, 25, 20).brightnessComponent > 0.99) // white highlight inside the top edge
    #expect(color(rep, 1, 6).brightnessComponent > 0.99)   // and inside the left edge
    let edge = color(rep, 25, 0).brightnessComponent
    #expect(edge > 0.4 && edge < 0.75) // mid-gray border
    let pressed = try render(rect.size) { PaletteMetrics.drawBevel(rect, hover: false, pressed: true) }
    #expect(color(pressed, 25, 11).brightnessComponent < 0.6)
}

@MainActor
@Test(.noVisibleWindows) func selectedTabIsAquaBlueAndOthersGray() throws {
    let strip = TabStripView(names: ["Algebra", "Derivs"], frame: NSRect(x: 0, y: 0, width: 112, height: 19))
    let rep = try render(strip.bounds.size) { strip.draw(strip.bounds) }
    let sel = color(rep, 4, 14), other = color(rep, 60, 14)
    #expect(sel.blueComponent > sel.redComponent + 0.15, "selected tab is blue: \(sel)")
    #expect(abs(other.blueComponent - other.redComponent) < 0.03, "other tab is gray: \(other)")
    // Two-tone: the lower half of the selected tab is more saturated.
    #expect(color(rep, 4, 6).saturationComponent > color(rep, 4, 14).saturationComponent + 0.1)
    // Rounded top corners: the very corner pixel is not painted.
    #expect(color(rep, 0, 18).alphaComponent < 0.5)
}

@MainActor
@Test(.noVisibleWindows) func toolbarDrawsABlueBandUnderTheTabs() throws {
    let t = PaletteToolbarView()
    let rep = try #require(t.bitmapImageRepForCachingDisplay(in: t.bounds))
    t.cacheDisplay(in: t.bounds, to: rep)
    let tabBottom = t.tabStrip!.frame.maxY // flipped: y down
    let scale = CGFloat(rep.pixelsWide) / t.bounds.width
    // Inside the band (1 pt above the tab strip bottom), right of the tabs; colorAt is y down.
    let c = rep.colorAt(x: Int((t.bounds.width - 4) * scale), y: Int((tabBottom - 2) * scale))!.usingColorSpace(.deviceRGB)!
    #expect(c.blueComponent > c.redComponent + 0.2, "band at the right end is blue: \(c)")
}

@MainActor
@Test(.noVisibleWindows) func popupBackgroundIsWhite() throws {
    let palette = PaletteCatalog.symbolPalettes[3]
    let popup = PalettePopup(palette: palette, onPick: { _ in }, onHover: { _ in })
    let content = try #require(popup.contentView)
    let rep = try render(content.bounds.size) { content.draw(content.bounds) }
    #expect(color(rep, 1, 1).brightnessComponent > 0.99)
}

@MainActor
@Test(.noVisibleWindows) func matricesTabIconsAreRealMatrices() throws {
    let tab = try #require(PaletteCatalog.tabs.first { $0.name == "Matrices" })
    func rows(_ icon: PaletteIcon) -> [[PaletteIcon]]? {
        if case .fence("(", ")", .matrix(let r)) = icon { return r }
        return nil
    }
    let m2 = try #require(rows(tab.large[0].icon)), m3 = try #require(rows(tab.large[1].icon))
    let mn = try #require(rows(tab.large[2].icon)), id = try #require(rows(tab.large[3].icon))
    #expect(m2.map(\.count) == [2, 2] && id.map(\.count) == [2, 2])
    #expect(m3.map(\.count) == [3, 3, 3] && mn.map(\.count) == [3, 3, 3])
    // The 3x3 has a_ij entries, not empty slots.
    #expect(!m3.joined().contains(.slot))
    #expect(m3[2][2] == .scripts(.italic("a"), sup: nil, sub: .text("33"), pre: false))
    #expect(mn[1] == [.text("⋮"), .text("⋱"), .text("⋮")])
}

@MainActor
@Test(.noVisibleWindows) func matrixIconRowsAreEvenlySpacedAndNotCramped() {
    let entry = PaletteIcon.italic("a")
    let one = PaletteIconRenderer.naturalSize(entry, pointSize: 13 * 0.8)
    let two = PaletteIconRenderer.naturalSize(.matrix([[entry, entry], [entry, entry]]), pointSize: 13)
    let three = PaletteIconRenderer.naturalSize(.matrix([[entry, entry, entry], [entry, entry, entry], [entry, entry, entry]]),
                                                pointSize: 13)
    // Each row keeps its full entry height plus a gap (the old icon squeezed row 2).
    #expect(two.height >= 2 * one.height + 1)
    #expect(abs((three.height - two.height) - (two.height - one.height)) < 0.01)
    #expect(three.width > two.width + one.width)
}
