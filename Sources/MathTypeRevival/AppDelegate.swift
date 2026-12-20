import AppKit
import EditorUI
import os

private let log = Logger(subsystem: "com.example.mathtyperevival", category: "editor")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var editor: EditorWindowController?
    /// Start of the last "New Equation" request, for the open-time log.
    private var openStart: ContinuousClock.Instant?
    private lazy var appIcon = StatusIcon.appIcon()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = StatusIcon.make()
        item.button?.toolTip = AppInfo.name
        let menu = NSMenu()
        menu.addItem(withTitle: "New Equation", action: #selector(newEquation(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "")
        for i in menu.items where i.action == #selector(newEquation(_:)) { i.target = self }
        item.menu = menu
        statusItem = item
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc func newEquation(_ sender: Any?) {
        openStart = .now
        let controller = editor ?? {
            let c = EditorWindowController()
            c.window?.delegate = self
            editor = c
            return c
        }()
        // Regular policy while the editor is open, so the main menu shows.
        NSApp.setActivationPolicy(.regular)
        // The bundle has no icon file, so the Dock shows a blank icon unless we set one
        // after each switch to .regular; a value set at launch is not used (#10).
        NSApp.applicationIconImage = appIcon
        NSApp.activate()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        guard let start = openStart else { return }
        openStart = nil
        let ms = (ContinuousClock.now - start) / .milliseconds(1)
        let msg = String(format: "editor key after %.1f ms (app active: %@)", ms, NSApp.isActive ? "yes" : "no")
        log.notice("\(msg, privacy: .public)")
        FileHandle.standardError.write(Data((msg + "\n").utf8))
    }

    func windowWillClose(_ notification: Notification) {
        // Back to menu-bar-only. The window object is kept for the next open.
        NSApp.setActivationPolicy(.accessory)
    }
}
