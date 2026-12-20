import CoreGraphics
import CoreText

/// Draws a layout. The same code draws the screen, the PDF and PNGs.
public enum Renderer {
    /// Draws `layout` with its baseline origin at `origin` (in the context's user space, y up).
    public static func draw(_ layout: RowLayout, in ctx: CGContext, at origin: CGPoint,
                            color: CGColor = CGColor(gray: 0, alpha: 1)) {
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.setFillColor(color)
        for run in layout.runs {
            ctx.textPosition = CGPoint(x: origin.x + run.x, y: origin.y)
            CTLineDraw(run.line, ctx)
        }
        ctx.restoreGState()
    }
}
