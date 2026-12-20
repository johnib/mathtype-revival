import AppKit
import Carbon.HIToolbox
import EditorUI
import os
import PagesBridge

private let log = Logger(subsystem: "com.example.mathtyperevival", category: "editor")

private func note(_ msg: String) {
    log.notice("\(msg, privacy: .public)")
    FileHandle.standardError.write(Data((msg + "\n").utf8))
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var editor: EditorWindowController?
    /// Start of the last open request, for the open-time log.
    private var openStart: ContinuousClock.Instant?
    private lazy var appIcon = StatusIcon.appIcon()
    /// Cmd+E, registered only while Pages is the front app.
    private var hotKey: AppGatedHotKey?
    /// The app that was in front when the editor opened; Close and Return goes back to it.
    private var returnApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = MainMenu.make()
        // Debug menu in the editor menu bar too: the status item can be hidden when the
        // menu bar is full, and then scripts cannot reach it.
        let editorDebug = NSMenu(title: "Debug")
        editorDebug.addItem(withTitle: "Insert Test Equation", action: #selector(insertTestEquation(_:)),
                            keyEquivalent: "").target = self
        mainMenu.addItem(withTitle: "Debug", action: nil, keyEquivalent: "").submenu = editorDebug
        NSApp.mainMenu = mainMenu

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = StatusIcon.make()
        item.button?.toolTip = AppInfo.name
        let menu = NSMenu()
        menu.addItem(withTitle: "New Equation", action: #selector(newEquation(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        let debug = NSMenu(title: "Debug")
        debug.addItem(withTitle: "Insert Test Equation", action: #selector(insertTestEquation(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Debug", action: nil, keyEquivalent: "").submenu = debug
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "")
        for i in menu.items + debug.items
        where i.action == #selector(newEquation(_:)) || i.action == #selector(insertTestEquation(_:)) {
            i.target = self
        }
        item.menu = menu
        statusItem = item

        let key = HotKey(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(cmdKey)) { [weak self] in
            self?.hotKeyPressed()
        }
        let gate = AppGatedHotKey(hotKey: key, bundleIDs: [Pages.bundleID])
        gate.start()
        hotKey = gate
        if let error = gate.lastError { note("hot key: \(error)") }

        // Test hook: `MathTypeRevival -MTROpenEditorAtLaunch YES` opens the editor at once,
        // for scripted checks when the status item cannot be reached (#25).
        if UserDefaults.standard.bool(forKey: "MTROpenEditorAtLaunch") { newEquation(nil) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func hotKeyPressed() {
        let front = NSWorkspace.shared.frontmostApplication
        note("hot key Cmd+E (front: \(front?.bundleIdentifier ?? "none"))")
        openEditor(returnTo: front)
    }

    @objc func newEquation(_ sender: Any?) {
        // A status menu click does not activate us, so the front app is the one to return to.
        let front = NSWorkspace.shared.frontmostApplication
        openEditor(returnTo: front == .current ? nil : front)
    }

    private func openEditor(returnTo front: NSRunningApplication?) {
        openStart = .now
        if front != .current { returnApp = front }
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
        Activation.activateSelf()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        // "Equation in <document>" when opened from Pages (#41). After the window shows,
        // so the Accessibility read does not delay the open.
        let pages = front.flatMap { $0.bundleIdentifier == Pages.bundleID ? $0 : nil }
        controller.setDocumentName(nil)
        if let pages {
            DispatchQueue.main.async { controller.setDocumentName(DocumentName.front(of: pages)) }
        }
    }

    /// Closes the editor (Close and Return gives Pages the caret back), then inserts a fixed
    /// test PDF at the Pages caret. Stand-in for the M1 commit path.
    @objc func insertTestEquation(_ sender: Any?) {
        if let window = editor?.window, window.isVisible { window.performClose(nil) }
        Task { @MainActor in
            do {
                let host = try PagesHost()
                try await host.commit(TestEquation.make())
                note("test equation inserted")
            } catch PagesBridgeError.noAccessibilityPermission {
                note("insert test equation: no Accessibility permission, asking")
                AccessibilityPermission.request()
            } catch {
                note("insert test equation failed: \(error)")
                let alert = NSAlert()
                alert.messageText = "Insert Test Equation failed"
                alert.informativeText = String(describing: error)
                alert.runModal()
            }
        }
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        guard let start = openStart else { return }
        openStart = nil
        let ms = (ContinuousClock.now - start) / .milliseconds(1)
        note(String(format: "editor key after %.1f ms (app active: %@)", ms, NSApp.isActive ? "yes" : "no"))
    }

    func windowWillClose(_ notification: Notification) {
        // Back to menu-bar-only. The window object is kept for the next open.
        NSApp.setActivationPolicy(.accessory)
        // Close and Return: give the caret back to the app we came from.
        if let app = returnApp, !app.isTerminated {
            Activation.yieldAndActivate(app)
            note("return to \(app.bundleIdentifier ?? "?")")
        }
        returnApp = nil
    }
}
