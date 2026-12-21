import AppKit

/// Writes the app icon (`StatusIcon.appIcon`, drawn in code) as an `.iconset` folder, for
/// `iconutil -c icns` in `scripts/bundle.sh` (#279). The app binary does it with
/// `--write-iconset <folder>`, so the icon has one source: the code.
@MainActor
public enum AppIconWriter {
    /// The files of a macOS iconset and their size in pixels.
    public static let files: [(name: String, pixels: Int)] = [16, 32, 128, 256, 512].flatMap { p in
        [("icon_\(p)x\(p).png", p), ("icon_\(p)x\(p)@2x.png", p * 2)]
    }

    /// The icon as a PNG of `pixels` x `pixels`.
    public static func png(pixels: Int, image: NSImage? = nil) -> Data? {
        let image = image ?? StatusIcon.appIcon(pointSize: CGFloat(pixels))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        ctx.flushGraphics()
        return rep.representation(using: .png, properties: [:])
    }

    public static func writeIconset(to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, pixels) in files {
            guard let data = png(pixels: pixels) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: dir.appending(path: name))
        }
    }
}
