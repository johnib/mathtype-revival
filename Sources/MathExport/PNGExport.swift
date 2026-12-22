// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import ImageIO
import MathCore
import MathLayout
import UniformTypeIdentifiers

/// Renders an equation to PNG with the same renderer as the screen and the PDF.
public enum PNGWriter {
    public static func make(_ equation: Equation, scale: Double = 4, background: CGColor? = CGColor(gray: 1, alpha: 1),
                            layout engine: LinearLayout = LinearLayout(), showEmptySlots: Bool = false) throws -> Data {
        let row = engine.layout(equation.root)
        let page = PageGeometry(row)
        let pw = max(1, Int(ceil(page.size.width * scale))), ph = max(1, Int(ceil(page.size.height * scale)))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if let background {
            ctx.setFillColor(background)
            ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        }
        ctx.scaleBy(x: scale, y: scale)
        Renderer.draw(row, in: ctx, at: page.origin, showEmptySlots: showEmptySlots)
        guard let image = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        return out as Data
    }
}
