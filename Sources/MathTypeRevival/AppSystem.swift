// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import EditorUI
import PagesBridge

/// What the app delegate asks of macOS and of Pages (tests replace it: no window, no front, no alert).
@MainActor
struct AppSystem {
    typealias Response = NSApplication.ModalResponse

    var front: () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }
    var pagesAccess: () -> PagesAccess = { AccessibilityPermission.access }
    /// The app may work with Pages.
    func hasAccessibility() -> Bool { pagesAccess() == .granted }
    /// Lets the user allow Pages: the question of macOS, System Settings, and the steps beside it.
    var askForPages: (_ done: @escaping () -> Void) -> PagesPermissionPanel? = { done in
        let panel = PagesPermissionPanel(appName: Bundle.main.bundleURL.deletingPathExtension().lastPathComponent, pagesName: Pages.name,
                                         access: { AccessibilityPermission.access },
                                         settingsWindow: { AccessibilityPermission.settingsWindow }, done: done)
        AccessibilityPermission.openSettings()
        AccessibilityPermission.request()
        panel.show()
        return panel
    }
    var setPolicy: (NSApplication.ActivationPolicy) -> Void = { NSApp.setActivationPolicy($0) }
    var activate: () -> Void = { NSApp.activate() }
    /// `Activation.activateSelf`: with its second step, while the closure says yes.
    var takeFront: (_ stillWanted: @escaping @MainActor () -> Bool) -> Void = { Activation.activateSelf(stillWanted: $0) }
    var giveFront: (_ to: NSRunningApplication, _ allWindows: Bool) -> Void = { Activation.yieldAndActivate($0, allWindows: $1) }
    /// Pages or this app is in front: an alert takes the front from no other app.
    var userIsHere: (_ pages: pid_t?) -> Bool = { EditorFocus.userIsHere(pages: $0) }
    /// For the telemetry, once a day.
    var noteTheLostHotKey: () -> Void = { Lifecycle.shared.error(.hotKeyRegistration, source: .hotkey) }
    /// The window of the alert or form that blocks all other windows of the app.
    var modalWindow: () -> NSWindow? = { NSApp.modalWindow }
    /// Ends it, as with its last button. The loop of `runModal` sees that at its next event, so it gets one: the
    /// hot key is none for it.
    var endModal: () -> Void = {
        NSApp.stopModal(withCode: .cancel)
        guard let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                             windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) else { return }
        NSApp.postEvent(event, atStart: false)
    }
    /// What the first run has shown, and Fast Insert.
    var defaults: UserDefaults = .standard
    var loginItem: any LoginItemService = AppLoginItem()
    var runModal: (NSAlert) -> Response = { $0.runModal() }
    var showSheet: (NSAlert, NSWindow, _ then: @escaping @MainActor (Response) -> Void) -> Void = { alert, window, done in
        window.makeKeyAndOrderFront(nil)
        alert.beginSheetModal(for: window) { r in MainActor.assumeIsolated { done(r) } }
    }
    /// The equation that is selected in Pages, for a Cmd+E.
    var readSelection: (NSRunningApplication) async throws -> PagesHost? = { try await PagesHost.editSelection(in: $0) }
    /// The user's clipboard is only in this app, and what gives it back.
    var hasTheClipboard: () -> Bool = { ClipboardAtQuit.isNeeded }
    var giveClipboardBack: () async -> Void = { await ClipboardAtQuit.giveBack() }
    /// Reads the name of the front document of Pages in the background.
    var readDocumentName: (pid_t, _ then: @escaping @MainActor @Sendable (String?) -> Void) -> Void = { DocumentName.load(pid: $0, done: $1) }
    /// The answer after `terminateLater`.
    var answerQuit: (Bool) -> Void = { NSApp.reply(toApplicationShouldTerminate: $0) }
}
