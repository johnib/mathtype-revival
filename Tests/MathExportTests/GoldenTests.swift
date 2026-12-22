// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import Foundation
import ImageIO
import Testing
import MathCore
@testable import MathExport

// Snapshot tests: each sample equation is rendered to PNG (4x, editor look with
// the empty slots shown) and compared with Tests/MathExportTests/Golden/<name>.png.
// `RECORD=1 swift test --filter Golden` writes new goldens; look at them before committing.

private let goldenDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden")
private let record = ProcessInfo.processInfo.environment["RECORD"] == "1"

private func pixels(_ png: Data) throws -> (width: Int, height: Int, rgba: [UInt8]) {
    let src = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    let w = image.width, h = image.height
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    let ok = buf.withUnsafeMutableBytes { raw -> Bool in
        guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
    }
    #expect(ok)
    return (w, h, buf)
}

@Test(arguments: Samples.all.map(\.0))
func goldenSnapshot(name: String) throws {
    let eq = try #require(Samples.all.first { $0.0 == name }).1
    let png = try PNGWriter.make(eq, scale: 4, showEmptySlots: true)
    let url = goldenDir.appendingPathComponent("\(name).png")
    if record {
        try FileManager.default.createDirectory(at: goldenDir, withIntermediateDirectories: true)
        try png.write(to: url)
        return
    }
    let golden = try #require(try? Data(contentsOf: url), "missing golden \(name).png; run RECORD=1 swift test")
    let a = try pixels(png), b = try pixels(golden)
    #expect(a.width == b.width && a.height == b.height, "size \(a.width)x\(a.height) vs golden \(b.width)x\(b.height)")
    guard a.width == b.width, a.height == b.height else { return }
    // Allow antialiasing noise, not moved or missing parts: a pixel differs
    // when a channel is off by more than 64; at most 0.5% of pixels may differ.
    var differing = 0
    for i in stride(from: 0, to: a.rgba.count, by: 4) {
        for k in 0..<4 where abs(Int(a.rgba[i + k]) - Int(b.rgba[i + k])) > 64 { differing += 1; break }
    }
    let fraction = Double(differing) / Double(a.width * a.height)
    #expect(fraction <= 0.005, "\(name): \(differing) pixels differ (\(fraction * 100)%)")
}
