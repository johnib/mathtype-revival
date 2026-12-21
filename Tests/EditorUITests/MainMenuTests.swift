import AppKit
import Testing
@testable import EditorUI

@MainActor
@Test func mainMenuHasSpecMenusInOrder() {
    let menu = MainMenu.make(appName: "Test App")
    let titles = menu.items.map(\.title)
    #expect(titles == ["Test App", "File", "Edit", "View", "Format", "Style", "Size", "Preferences", "Window", "Help"])
}

@MainActor
@Test func closeAndReturnIsCommandW() throws {
    let file = try #require(MainMenu.make().item(withTitle: "File")?.submenu)
    let item = try #require(file.item(withTitle: MainMenu.closeAndReturnTitle))
    #expect(item.keyEquivalent == "w")
    #expect(item.keyEquivalentModifierMask == [.command])
    #expect(item.action == #selector(NSWindow.performClose(_:)))
}

@MainActor
@Test func noDuplicateKeyEquivalents() {
    var seen = Set<String>()
    for top in MainMenu.make().items {
        for item in top.submenu?.items ?? [] where !item.keyEquivalent.isEmpty {
            let key = "\(item.keyEquivalentModifierMask.rawValue)-\(item.keyEquivalent)"
            #expect(seen.insert(key).inserted, "duplicate \(key) on \(item.title)")
        }
    }
}

@MainActor
@Test func editorWindowIsTitledEquation() {
    let c = EditorWindowController()
    #expect(c.window?.title == "Equation")
    #expect(c.window?.isReleasedWhenClosed == false)
}

@Test func statusIconIsTemplate() {
    let image = StatusIcon.make()
    #expect(image.isTemplate)
    #expect(image.size == NSSize(width: 18, height: 18))
}

@Test func appIconHasInk() throws {
    let image = StatusIcon.appIcon(pointSize: 64)
    #expect(!image.isTemplate)
    let tiff = try #require(image.tiffRepresentation)
    let rep = try #require(NSBitmapImageRep(data: tiff))
    // Brightness at a point given in icon points (origin bottom-left).
    func brightness(_ x: Int, _ y: Int) -> CGFloat? {
        let px = x * rep.pixelsWide / 64, py = rep.pixelsHigh - 1 - y * rep.pixelsHigh / 64
        return rep.colorAt(x: px, y: py)?.usingColorSpace(.deviceRGB)?.brightnessComponent
    }
    #expect((brightness(22, 50) ?? 0) > 0.9) // white tile above the glyph
    #expect((brightness(40, 45) ?? 1) < 0.5) // radical top bar
    #expect(rep.colorAt(x: 0, y: 0)?.alphaComponent == 0) // transparent corner
}

@MainActor
@Test func editorWindowIsLightInDarkMode() {
    let c = EditorWindowController()
    #expect(c.window?.appearance?.name == .aqua)
    // The status label must be dark on the white window.
    var brightness: CGFloat = 1
    c.window?.appearance?.performAsCurrentDrawingAppearance {
        brightness = c.statusLabel.textColor?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 1
    }
    #expect(brightness < 0.6)
}
