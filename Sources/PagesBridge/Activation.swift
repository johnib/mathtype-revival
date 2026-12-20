import AppKit

/// App activation under macOS 14+ cooperative activation.
@MainActor
public enum Activation {
    /// Brings this app to the front from the Cmd+E hot key handler.
    ///
    /// `NSApp.activate()` is only a request under cooperative activation, but the hot key
    /// press is user input to us, and macOS honors it: checked on macOS 27.3 with Pages in
    /// front (editor front and key in about 100 ms, #12). No yield from Pages is needed.
    public static func activateSelf() {
        NSApp.activate()
    }

    /// Hands activation to `app` (we are active): yield, then ask it to activate.
    public static func yieldAndActivate(_ app: NSRunningApplication) {
        NSApp.yieldActivation(to: app)
        app.activate(from: .current, options: [])
    }
}

/// Accessibility permission: PagesHost needs it for key events and AX.
public enum AccessibilityPermission {
    public static var isGranted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that leads to System Settings, if not granted yet.
    @discardableResult
    public static func request() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}
