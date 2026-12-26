// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import Foundation

/// App activation under macOS 14+ cooperative activation.
@MainActor
public enum Activation {
    /// Brings this app to the front from the Cmd+E hot key handler.
    ///
    /// `NSApp.activate()` is only a request under cooperative activation, but the hot key
    /// press is user input to us, and macOS honors it: checked on macOS 27.3 with Pages in
    /// front (editor front and key in about 100 ms, #12). No yield from Pages is needed.
    /// That is only true right after the key press: after the Cmd+C round trip of edit again,
    /// or after File > Update gave Pages the focus, macOS ignores the request. Then this sets
    /// AXFrontmost on our own process (needs Accessibility permission).
    /// `stillWanted`: checked before the delayed AXFrontmost step. An editor closed in the
    /// meantime (a Cmd+W typed during the open, #176) must not take the front back from the
    /// app it just returned to.
    public static func activateSelf(stillWanted: @escaping @MainActor () -> Bool = { true }) {
        NSApp.activate()
        // The flow this runs in (the open), for the AXFrontmost result (#320).
        let span = Flow.current
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            MainActor.assumeIsolated {
                guard !NSApp.isActive, stillWanted(), AXIsProcessTrusted() else { return }
                let me = AXUIElementCreateApplication(getpid())
                let r = AXUIElementSetAttributeValue(me, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
                span?.set(.activationAXFrontmostOK, .bool(r == .success))
                if r != .success { Diag.log(.app, .error, "AXFrontmost failed: AXError \(r.rawValue)") }
            }
        }
    }

    /// Makes our app the active one, in one step. After a File > Update macOS ignores
    /// `NSApp.activate()` (see `activateSelf`), and its second step 0.15 s later could take the
    /// front from an app that the user switched to in that time (#195).
    public static func takeFront() {
        guard AXIsProcessTrusted() else { return }
        let r = AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()),
                                             kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        if r != .success { Diag.log(.app, .error, "AXFrontmost failed: AXError \(r.rawValue)") }
    }

    /// Hands activation to `app` (we are active): yield, then ask it to activate.
    public static func yieldAndActivate(_ app: NSRunningApplication, allWindows: Bool = false) {
        NSApp.yieldActivation(to: app)
        app.activate(from: .current, options: allWindows ? [.activateAllWindows] : [])
    }
}

/// Accessibility permission: PagesHost needs it for key events and AX.
///
/// From macOS 27.3 the user allows an app for the whole Mac or only for chosen apps, and
/// `AXIsProcessTrusted()` is true as soon as one app is chosen. Pages then refuses each request
/// (`kAXErrorAPIDisabled`), which looked like a busy Pages (#665). So ask about Pages itself.
public enum AccessibilityPermission {
    public static var isGranted: Bool { access == .granted }

    /// Asked each time: the user can change it at any time. Shows no prompt.
    public static var access: PagesAccess {
        access(anyApp: AXIsProcessTrusted(), pages: { check(prompt: false) })
    }

    /// `pages`: the answer for Pages alone; nil before macOS 27.3, where there is one switch for all apps.
    static func access(anyApp: Bool, pages: () -> Bool?) -> PagesAccess {
        guard anyApp else { return .off }
        return pages() == false ? .notForPages : .granted
    }

    /// Asks macOS to ask the user about Pages. It shows its own question when Pages is on "Ask First",
    /// and puts the app under Recently Requested in System Settings.
    public static func request() {
        if check(prompt: true) == nil {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }

    /// The front window of System Settings on the screen, from the top left of the main screen.
    @MainActor
    public static var settingsWindow: CGRect? {
        let settings = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first
        guard let pid = settings?.processIdentifier else { return nil }
        return MousePresses.windowsOnScreen().first { $0.pid == pid && $0.frame.width > 400 }?.frame
    }

    private static func check(prompt: Bool) -> Bool? {
        guard #available(macOS 27.3, *) else { return nil }
        let target = kAXTrustedCheckOptionTargetBundleIdentifier as String
        var options: [String: Any] = [target: Pages.bundleID]
        if prompt { options["AXTrustedCheckOptionPrompt"] = true } // kAXTrustedCheckOptionPrompt
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// System Settings > Privacy & Security > Accessibility.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    @MainActor
    public static func openSettings() {
        NSWorkspace.shared.open(settingsURL)
    }
}

/// One instance per user session: a second copy (even from another path) would register
/// Cmd+E too, and only the last one to register gets the key (#47).
public enum SingleInstance {
    /// The pid of another running instance with our bundle ID, if any. Pure, for tests.
    public static func other(myPID: pid_t, myBundleID: String?,
                             running: [(pid: pid_t, bundleID: String?)]) -> pid_t? {
        guard let myBundleID else { return nil }
        return running.first { $0.pid != myPID && $0.bundleID == myBundleID }?.pid
    }

    @MainActor
    public static func otherInstance() -> NSRunningApplication? {
        let me = NSRunningApplication.current
        let apps = NSWorkspace.shared.runningApplications
        guard let pid = other(myPID: me.processIdentifier, myBundleID: me.bundleIdentifier,
                              running: apps.map { ($0.processIdentifier, $0.bundleIdentifier) })
        else { return nil }
        return apps.first { $0.processIdentifier == pid }
    }

    /// Asks `app` to open a new equation: a reopen event, as `open` on a running app sends.
    @MainActor
    public static func handOver(to app: NSRunningApplication, completion: @escaping @Sendable () -> Void) {
        guard let url = app.bundleURL else { completion(); return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in completion() }
    }
}

/// The app that has the keyboard now, asked live. `NSWorkspace.frontmostApplication` is
/// updated by a notification on our main run loop: during a commit it still said Pages after
/// another app had taken the front, and a Cmd+V went to that app (#191).
public enum KeyboardFocus {
    @MainActor
    public static func pid() -> pid_t? {
        accessibilityPID() ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    /// Also off the main thread. nil: no permission, or no answer.
    static func accessibilityPID() -> pid_t? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &v) == .success,
              let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        var pid: pid_t = 0
        // swiftlint:disable:next force_cast
        return AXUIElementGetPid(v as! AXUIElement, &pid) == .success ? pid : nil
    }
}
