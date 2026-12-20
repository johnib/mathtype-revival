import AppKit

/// The menu bar icon: a radical over an empty slot, drawn in code (template image).
public enum StatusIcon {
    public static func make(pointSize: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            let s = rect.width / 18
            NSColor.black.setStroke()
            // Radical sign.
            let root = NSBezierPath()
            root.lineWidth = 1.4 * s
            root.lineJoinStyle = .round
            root.lineCapStyle = .round
            root.move(to: NSPoint(x: 1.5 * s, y: 8 * s))
            root.line(to: NSPoint(x: 3.5 * s, y: 9.5 * s))
            root.line(to: NSPoint(x: 6 * s, y: 3 * s))
            root.line(to: NSPoint(x: 9 * s, y: 15.5 * s))
            root.line(to: NSPoint(x: 17 * s, y: 15.5 * s))
            root.stroke()
            // Empty slot under the radical.
            let slot = NSBezierPath(rect: NSRect(x: 10.5 * s, y: 4.5 * s, width: 5.5 * s, height: 7.5 * s))
            slot.lineWidth = 1.1 * s
            slot.setLineDash([1.6 * s, 1.1 * s], count: 2, phase: 0)
            slot.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "\(AppInfo.name)"
        return image
    }
}
