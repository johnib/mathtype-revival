// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import CoreText
import MathCore

/// Draws a layout. The same code draws the screen, the PDF and PNGs.
public enum Renderer {
    /// Empty slot outline color: green, the MathType Workspace default
    /// (docs/reference/mathtype6-mac-ui.md section 7).
    public static let emptySlotColor = CGColor(red: 0, green: 0.6, blue: 0, alpha: 1)
    /// View > Show All: spaces in gray, the MathType Workspace default (#220).
    public static let spacesColor = CGColor(gray: 0.5, alpha: 1)
    /// View > Show Nesting: a translucent gray per slot, so each level is darker (#220).
    public static let nestingColor = CGColor(gray: 0, alpha: 0.1)
    public static let nestingEdgeColor = CGColor(gray: 0, alpha: 0.3)

    /// Draws `layout` with its baseline origin at `origin` (in the context's user space, y up).
    /// `showEmptySlots`: draw the dotted boxes of empty slots. The editor shows them;
    /// exports (PDF, PNG) do not: an empty slot keeps its space but is invisible,
    /// like a MathType equation in a document.
    /// `showNesting` (View > Show Nesting, #220): each slot but the top one gets a gray,
    /// recessed background, so nested slots get darker. `showSpaces` (View > Show All): each
    /// MathType space gets a gray box as wide as the space, from the baseline up (a zero space:
    /// a line). Both are for the editor only. `lineWidth` is one screen pixel in layout points.
    public static func draw(_ layout: RowLayout, in ctx: CGContext, at origin: CGPoint,
                            color: CGColor = CGColor(gray: 0, alpha: 1), showEmptySlots: Bool = false,
                            emptySlotLineWidth: Double = 0.5, emptySlotColor: CGColor = Renderer.emptySlotColor,
                            showSpaces: Bool = false, showNesting: Bool = false, spacesColor: CGColor = Renderer.spacesColor) {
        ctx.saveGState()
        ctx.textMatrix = .identity
        if showNesting {
            for f in layout.slots where !f.path.steps.isEmpty {
                let r = f.rect.offsetBy(dx: origin.x, dy: origin.y)
                ctx.setFillColor(nestingColor)
                ctx.fill(r)
                // Recessed: a darker edge on the top and the left.
                ctx.setFillColor(nestingEdgeColor)
                let t = emptySlotLineWidth
                ctx.fill(CGRect(x: r.minX, y: r.maxY - t, width: r.width, height: t))
                ctx.fill(CGRect(x: r.minX, y: r.minY, width: t, height: r.height))
            }
        }
        if showSpaces {
            ctx.setStrokeColor(spacesColor)
            ctx.setLineWidth(emptySlotLineWidth)
            for run in layout.runs where run.isExplicitSpace {
                let h = run.ascent * 0.5
                let box = CGRect(x: origin.x + run.x, y: origin.y + run.y, width: run.advance, height: h)
                if run.advance > 0 {
                    ctx.stroke(box.insetBy(dx: emptySlotLineWidth / 2, dy: emptySlotLineWidth / 2))
                } else {
                    ctx.move(to: CGPoint(x: box.minX, y: box.minY))
                    ctx.addLine(to: CGPoint(x: box.minX, y: box.maxY))
                    ctx.strokePath()
                }
            }
        }
        // Format > Color (#164): each part in its own color, else `color`.
        func fill(_ c: EquationColor?) -> CGColor { c.map(cgColor) ?? color }
        for run in layout.runs {
            ctx.setFillColor(fill(run.color))
            ctx.textPosition = CGPoint(x: origin.x + run.x, y: origin.y + run.y)
            if let letters = run.letters { draw(letters, of: run.line, in: ctx) } else { CTLineDraw(run.line, ctx) }
        }
        for rule in layout.rules {
            ctx.setFillColor(fill(rule.color))
            ctx.fill(rule.rect.offsetBy(dx: origin.x, dy: origin.y))
        }
        for g in layout.glyphs {
            ctx.setFillColor(fill(g.color))
            g.font.draw(g.construction, at: CGPoint(x: origin.x + g.origin.x, y: origin.y + g.origin.y), in: ctx)
        }
        if !layout.strokes.isEmpty {
            ctx.setLineCap(.butt)
            for s in layout.strokes {
                ctx.setStrokeColor(fill(s.color))
                ctx.setLineWidth(s.width)
                ctx.move(to: CGPoint(x: origin.x + s.from.x, y: origin.y + s.from.y))
                ctx.addLine(to: CGPoint(x: origin.x + s.to.x, y: origin.y + s.to.y))
                ctx.strokePath()
            }
        }
        if showEmptySlots {
            ctx.setStrokeColor(emptySlotColor) // Workspace Preferences can change it (#222)
            ctx.setLineWidth(emptySlotLineWidth)
            ctx.setLineDash(phase: 0, lengths: [emptySlotLineWidth, emptySlotLineWidth * 1.5])
            for box in layout.slots.compactMap(\.emptyBox) {
                ctx.stroke(box.offsetBy(dx: origin.x, dy: origin.y)
                    .insetBy(dx: emptySlotLineWidth / 2, dy: emptySlotLineWidth / 2))
            }
        }
        ctx.restoreGState()
    }

    /// Draws some letters of a line of right-to-left text, by their UTF-16 offsets (#512).
    private static func draw(_ letters: Set<Int>, of line: CTLine, in ctx: CGContext) {
        let at = ctx.textPosition
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            var indices = [CFIndex](repeating: 0, count: CTRunGetGlyphCount(run))
            CTRunGetStringIndices(run, CFRange(), &indices)
            for (g, i) in indices.enumerated() where letters.contains(i) {
                ctx.textPosition = at
                CTRunDraw(run, ctx, CFRange(location: g, length: 1))
            }
        }
    }

    /// A Format > Color color in sRGB.
    public static func cgColor(_ c: EquationColor) -> CGColor {
        CGColor(srgbRed: CGFloat(c.red) / 255, green: CGFloat(c.green) / 255, blue: CGFloat(c.blue) / 255, alpha: 1)
    }
}
