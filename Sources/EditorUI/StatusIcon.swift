// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// The icons, drawn in code (no artwork files): a radical over an empty slot.
public enum StatusIcon {
    /// Menu bar icon (template image).
    public static func make(pointSize: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            NSColor.black.setStroke()
            drawGlyph(in: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = AppInfo.name
        return image
    }

    /// The app's icon for the Dock and alerts: the bundle's AppIcon.icns, made from the designed
    /// master (#374), else (a build without it, tests) the drawing below.
    public static func bundleAppIcon(in bundle: Bundle = .main) -> NSImage {
        bundle.image(forResource: "AppIcon") ?? appIcon()
    }

    /// The fallback app icon, drawn in code (#279): the glyph on a white rounded tile.
    public static func appIcon(pointSize: CGFloat = 512) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            let tile = rect.insetBy(dx: rect.width * 0.1, dy: rect.width * 0.1)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.22, yRadius: tile.width * 0.22).fill()
            NSColor.black.setStroke()
            drawGlyph(in: tile.insetBy(dx: tile.width * 0.14, dy: tile.width * 0.14))
            return true
        }
        image.accessibilityDescription = AppInfo.name
        return image
    }

    /// The glyph on an 18 x 18 grid, scaled to `rect`.
    private static func drawGlyph(in rect: NSRect) {
        let s = rect.width / 18
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        // Radical sign.
        let root = NSBezierPath()
        root.lineWidth = 1.4 * s
        root.lineJoinStyle = .round
        root.lineCapStyle = .round
        root.move(to: p(1.5, 8))
        root.line(to: p(3.5, 9.5))
        root.line(to: p(6, 3))
        root.line(to: p(9, 15.5))
        root.line(to: p(17, 15.5))
        root.stroke()
        // Empty slot under the radical.
        let slot = NSBezierPath(rect: NSRect(origin: p(10.5, 4.5), size: NSSize(width: 5.5 * s, height: 7.5 * s)))
        slot.lineWidth = 1.1 * s
        slot.setLineDash([1.6 * s, 1.1 * s], count: 2, phase: 0)
        slot.stroke()
    }
}
