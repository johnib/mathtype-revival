import CoreGraphics
import CoreText

/// Draws a layout. The same code draws the screen, the PDF and PNGs.
public enum Renderer {
    /// Empty slot outline color: green, the MathType Workspace default
    /// (docs/reference/mathtype6-mac-ui.md section 7).
    public static let emptySlotColor = CGColor(red: 0, green: 0.6, blue: 0, alpha: 1)

    /// Draws `layout` with its baseline origin at `origin` (in the context's user space, y up).
    /// `showEmptySlots`: draw the dotted boxes of empty slots. The editor shows them;
    /// exports (PDF, PNG) do not: an empty slot keeps its space but is invisible,
    /// like a MathType equation in a document.
    public static func draw(_ layout: RowLayout, in ctx: CGContext, at origin: CGPoint,
                            color: CGColor = CGColor(gray: 0, alpha: 1), showEmptySlots: Bool = false,
                            emptySlotLineWidth: Double = 0.5) {
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.setFillColor(color)
        for run in layout.runs {
            ctx.textPosition = CGPoint(x: origin.x + run.x, y: origin.y + run.y)
            CTLineDraw(run.line, ctx)
        }
        for rule in layout.rules {
            ctx.fill(rule.rect.offsetBy(dx: origin.x, dy: origin.y))
        }
        for g in layout.glyphs {
            g.font.draw(g.construction, at: CGPoint(x: origin.x + g.origin.x, y: origin.y + g.origin.y), in: ctx)
        }
        if !layout.strokes.isEmpty {
            ctx.setStrokeColor(color)
            ctx.setLineCap(.butt)
            for s in layout.strokes {
                ctx.setLineWidth(s.width)
                ctx.move(to: CGPoint(x: origin.x + s.from.x, y: origin.y + s.from.y))
                ctx.addLine(to: CGPoint(x: origin.x + s.to.x, y: origin.y + s.to.y))
                ctx.strokePath()
            }
        }
        if showEmptySlots {
            ctx.setStrokeColor(emptySlotColor)
            ctx.setLineWidth(emptySlotLineWidth)
            ctx.setLineDash(phase: 0, lengths: [emptySlotLineWidth, emptySlotLineWidth * 1.5])
            for box in layout.slots.compactMap(\.emptyBox) {
                ctx.stroke(box.offsetBy(dx: origin.x, dy: origin.y)
                    .insetBy(dx: emptySlotLineWidth / 2, dy: emptySlotLineWidth / 2))
            }
        }
        ctx.restoreGState()
    }
}
