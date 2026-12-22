// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import EditorUI

// #374: the app icon file (AppIcon.icns) is made from the designed master,
// design/icon/AppIcon.svg: the radical over a dashed slot that a glyph drops into, on a teal
// tile; no text and no MathType artwork. #279: without the master the icon drawn in code is used.

/// The master in the repository.
private let master = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appending(path: "design/icon/AppIcon.svg")

@MainActor
@Test(.noVisibleWindows) func iconsetComesFromTheDesignedMaster() throws {
    #expect(AppIconWriter.master(at: master) != nil, "design/icon/AppIcon.svg loads")
    let dir = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
    defer { try? FileManager.default.removeItem(at: dir) }
    try AppIconWriter.writeIconset(to: dir, source: master)
    for (name, pixels) in AppIconWriter.files {
        let rep = try #require(NSBitmapImageRep(data: Data(contentsOf: dir.appending(path: name))))
        #expect(rep.pixelsWide == pixels && rep.pixelsHigh == pixels, "\(name)")
    }
    let big = try #require(NSBitmapImageRep(data: Data(contentsOf: dir.appending(path: "icon_512x512@2x.png"))))
    #expect(big.colorAt(x: 2, y: 2)?.alphaComponent == 0, "transparent corner (the standard margin)")
    // The teal tile (at the bottom middle) and the amber glyph (in the slot).
    // NSBitmapImageRep's y goes down from the top.
    let tile = try #require(big.colorAt(x: 512, y: 880)?.usingColorSpace(.sRGB))
    #expect(tile.greenComponent > tile.redComponent + 0.2 && tile.alphaComponent > 0.99, "teal: \(tile)")
    let glyph = try #require(big.colorAt(x: 674, y: 476)?.usingColorSpace(.sRGB))
    #expect(glyph.redComponent > 0.9 && glyph.blueComponent < 0.5, "amber: \(glyph)")
}

/// A master that cannot be read: nothing to use (the app then stops, so bundle.sh fails).
@MainActor
@Test(.noVisibleWindows) func aMissingMasterIsNotUsed() {
    #expect(AppIconWriter.master(at: URL(fileURLWithPath: "/nonexistent/AppIcon.svg")) == nil)
    #expect(AppIconWriter.master(at: nil) == nil)
}

/// The fallback: with no master, every size comes from the code-drawn icon.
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
