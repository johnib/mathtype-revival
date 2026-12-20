import AppKit
import Testing
@testable import EditorUI

@MainActor
@Test func mainMenuHasSpecMenusInOrder() {
    let menu = MainMenu.make(appName: "Test App")
    let titles = menu.items.map(\.title)
    #expect(titles == ["Test App", "File", "Edit", "View", "Format", "Style", "Size", "Window", "Help"])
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
