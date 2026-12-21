import AppKit
import Foundation
import Testing
@testable import EditorUI

// #279: the app icon file (AppIcon.icns) is made from the icon drawn in code: an original
// radical over an empty slot, no text (the name is open in #274) and no MathType artwork.

@MainActor
@Test(.noVisibleWindows) func iconsetHasEverySizeIconutilNeeds() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
    defer { try? FileManager.default.removeItem(at: dir) }
    try AppIconWriter.writeIconset(to: dir)
    let expected = [16, 32, 128, 256, 512].flatMap { ["icon_\($0)x\($0).png", "icon_\($0)x\($0)@2x.png"] }
    let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
    #expect(files == expected.sorted())
    for (name, pixels) in AppIconWriter.files {
        let rep = try #require(NSBitmapImageRep(data: Data(contentsOf: dir.appending(path: name))))
        #expect(rep.pixelsWide == pixels && rep.pixelsHigh == pixels, "\(name)")
    }
    // The 1024 px image is the code-drawn icon: a white tile with dark strokes, transparent corners.
    let big = try #require(NSBitmapImageRep(data: Data(contentsOf: dir.appending(path: "icon_512x512@2x.png"))))
    #expect(big.colorAt(x: 2, y: 2)?.alphaComponent == 0, "transparent corner")
    #expect((big.colorAt(x: 512, y: 300)?.alphaComponent ?? 0) > 0.9, "the tile")
}

/// The icon must be the same drawing as the Dock and alert icon.
@MainActor
@Test(.noVisibleWindows) func iconsetIsTheAppIconDrawing() throws {
    let png = try #require(AppIconWriter.png(pixels: 64))
    let rep = try #require(NSBitmapImageRep(data: png))
    let directPNG = try #require(AppIconWriter.png(pixels: 64, image: StatusIcon.appIcon(pointSize: 64)))
    let direct = try #require(NSBitmapImageRep(data: directPNG))
    #expect(rep.pixelsWide == direct.pixelsWide)
    var same = 0, total = 0
    for x in stride(from: 0, to: 64, by: 4) {
        for y in stride(from: 0, to: 64, by: 4) {
            total += 1
            if rep.colorAt(x: x, y: y) == direct.colorAt(x: x, y: y) { same += 1 }
        }
    }
    #expect(same == total)
}
