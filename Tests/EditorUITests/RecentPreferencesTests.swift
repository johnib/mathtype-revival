import AppKit
import Foundation
import Testing
import MathCore
@testable import EditorUI

// #234: up to 4 recent preference files in the Preferences menu (M5 p.102, MN7).

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    let suite = "MTRTests.\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    return EditorSettings(defaults: UserDefaults(suiteName: suite)!)
}

@MainActor
@Test func recentPreferenceFilesAreKeptNewestFirstUpToFour() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("recent-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let urls = (0..<5).map { dir.appendingPathComponent("p\($0).mtrprefs") }
    for (i, url) in urls.enumerated() {
        var sizes = settings.sizes
        sizes.fullPoints = Double(10 + i)
        settings.setSizes(sizes)
        c.savePreferencesPrompt = { url }
        c.savePreferencesToFile(nil)
    }
    #expect(settings.recentPreferenceFiles == urls.reversed().prefix(4).map(\.path))
    #expect(EditorSettings(defaults: settings.defaults).recentPreferenceFiles.count == 4, "kept")

    // The menu lists them after Equation Preferences; choosing one loads it.
    let menu = NSMenu()
    let recent = RecentPreferencesMenu(settings: settings)
    recent.menuNeedsUpdate(menu)
    #expect(menu.items.filter { $0.action == #selector(EditorWindowController.loadRecentPreferences(_:)) }
        .map(\.title) == ["p4.mtrprefs", "p3.mtrprefs", "p2.mtrprefs", "p1.mtrprefs"])
    let p2 = try #require(menu.items.first { $0.title == "p2.mtrprefs" })
    c.loadRecentPreferences(p2)
    #expect(settings.sizes.fullPoints == 12)
    #expect(settings.recentPreferenceFiles.first == urls[2].path, "used: to the top")
}
