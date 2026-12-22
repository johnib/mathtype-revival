// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
import UniformTypeIdentifiers
import MathCore
@testable import EditorUI

// #234: up to 4 recent preference files in the Preferences menu (M5 p.102, MN7).

@MainActor
private func fresh(_ name: String = #function) -> EditorSettings {
    EditorSettings(defaults: testDefaults(name))
}

@MainActor
@Test(.noVisibleWindows, .ownDefaults) func recentPreferenceFilesAreKeptNewestFirstUpToFour() throws {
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

/// #576: a recent file that is not there any more. A file that is there and has other content keeps its message and
/// its place in the list.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aRecentPreferenceFileThatIsGoneLeavesTheList() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("recent-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let kept = dir.appendingPathComponent("kept.mtrprefs"), gone = dir.appendingPathComponent("gone.mtrprefs")
    for url in [kept, gone] {
        c.savePreferencesPrompt = { url }
        c.savePreferencesToFile(nil)
    }
    let menu = NSMenu(), recent = RecentPreferencesMenu(settings: settings)
    func choose(_ title: String) throws -> NSAlert? {
        recent.menuNeedsUpdate(menu)
        let before = NoVisibleWindows.presenter.alerts.count
        c.loadRecentPreferences(try #require(menu.items.first { $0.title == title }))
        return NoVisibleWindows.presenter.alerts.dropFirst(before).last
    }
    #expect(try choose("gone.mtrprefs") == nil)
    try FileManager.default.removeItem(at: gone)
    let alert = try choose("gone.mtrprefs")
    #expect(alert?.messageText == "The file “gone.mtrprefs” is not there.")
    #expect(alert?.informativeText == "It was moved, renamed or deleted. It is not in the Preferences menu any more.")
    #expect(settings.recentPreferenceFiles == [kept.path])
    try Data("{}".utf8).write(to: kept)
    #expect(try choose("kept.mtrprefs")?.messageText == "This file is not an equation preferences file.")
    #expect(settings.recentPreferenceFiles == [kept.path])
    // The last one gone: the menu has no separator for an empty list.
    try FileManager.default.removeItem(at: kept)
    _ = try choose("kept.mtrprefs")
    recent.menuNeedsUpdate(menu)
    #expect(menu.items.isEmpty)
}

/// #578: a file that is there but cannot be read has its reason in the message, and stays in the list.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aPreferenceFileThatCannotBeReadSaysWhy() throws {
    let settings = fresh()
    let c = EditorWindowController(settings: settings)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("recent-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("locked.mtrprefs")
    c.savePreferencesPrompt = { url }
    c.savePreferencesToFile(nil)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
    let item = NSMenuItem()
    item.representedObject = url.path
    c.openPreferencesPrompt = { url }
    let full = settings.sizes.fullPoints
    for load in [{ c.loadRecentPreferences(item) }, { c.loadPreferencesFromFile(nil) }] {
        let before = NoVisibleWindows.presenter.alerts.count
        load()
        let alerts = NoVisibleWindows.presenter.alerts.dropFirst(before)
        #expect(alerts.count == 1)
        #expect(alerts.first?.messageText == "The file “locked.mtrprefs” cannot be opened.")
        #expect(alerts.first?.informativeText.contains("permission") == true, "\(alerts.first?.informativeText ?? "")")
    }
    #expect(settings.recentPreferenceFiles == [url.path] && settings.sizes.fullPoints == full)
    // With the permission back, it loads.
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    let before = NoVisibleWindows.presenter.alerts.count
    c.loadRecentPreferences(item)
    #expect(NoVisibleWindows.presenter.alerts.count == before)
}

/// A save panel in which the user types `typed`. As the real one, it adds the extension of its file type.
@MainActor
private final class TypedName: SavePanel {
    var nameFieldStringValue = ""
    var allowedContentTypes: [UTType] = []
    let typed: URL?
    init(_ typed: URL?) { self.typed = typed }

    func runModal() -> NSApplication.ModalResponse { typed == nil ? .cancel : .OK }
    var url: URL? {
        guard let typed, let type = allowedContentTypes.first?.preferredFilenameExtension, typed.pathExtension != type else { return typed }
        return typed.appendingPathExtension(type)
    }
}

/// #594: a name with no extension gets `.mtrprefs`.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func saveToFileAddsTheExtension() throws {
    let settings = fresh(), c = EditorWindowController(settings: settings)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("recent-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    for name in ["My sizes", "Sizes 1.5", "all.mtrprefs"] {
        let panel = TypedName(dir.appendingPathComponent(name))
        c.savePreferencesPrompt = { EditorWindowController.askWhereToSavePreferences(with: panel) }
        c.savePreferencesToFile(nil)
        #expect(panel.nameFieldStringValue == "Equation Preferences.mtrprefs")
    }
    let saved = ["My sizes.mtrprefs", "Sizes 1.5.mtrprefs", "all.mtrprefs"]
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() == saved.sorted())
    #expect(settings.recentPreferenceFiles.map { ($0 as NSString).lastPathComponent } == saved.reversed())
    #expect(EditorWindowController.askWhereToSavePreferences(with: TypedName(nil)) == nil, "Cancel")
}

/// A file with no extension, from an older version, still opens, also from the menu.
@MainActor
@Test(.noVisibleWindows, .ownDefaults) func aPreferenceFileWithNoExtensionOpens() throws {
    let settings = fresh(), c = EditorWindowController(settings: settings)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("prefs-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: url) }
    let old = settings.sizes
    var sizes = old
    sizes.fullPoints = 21
    settings.setSizes(sizes)
    try settings.preferencesFileData().write(to: url)
    settings.setSizes(old)
    c.openPreferencesPrompt = { url }
    c.loadPreferencesFromFile(nil)
    #expect(settings.sizes.fullPoints == 21)
    settings.setSizes(old)
    let menu = NSMenu()
    RecentPreferencesMenu(settings: settings).menuNeedsUpdate(menu)
    c.loadRecentPreferences(try #require(menu.items.first { $0.title == url.lastPathComponent }))
    #expect(settings.sizes.fullPoints == 21)
}
