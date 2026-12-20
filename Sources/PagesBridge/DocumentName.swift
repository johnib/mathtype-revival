import AppKit
import ApplicationServices

/// The name of the front document of an app, for the editor title
/// ("Equation in <document>", issue #41). Read from the app's main window
/// title through Accessibility; nil without permission or without a window.
public enum DocumentName {
    public static func front(of app: NSRunningApplication) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let ax = AXElement.application(pid: app.processIdentifier, messagingTimeout: 0.5)
        let window = ax.element(kAXMainWindowAttribute) ?? ax.element(kAXFocusedWindowAttribute)
        return window.flatMap { clean($0.string(kAXTitleAttribute)) }
    }

    /// The document name in a window title: drops the " — Edited" style suffix
    /// that macOS adds to unsaved documents. Nil for an empty title.
    public static func clean(_ title: String) -> String? {
        var t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [" — ", " - "] {
            if let r = t.range(of: sep, options: .backwards),
               ["Edited", "Locked", "Read Only"].contains(String(t[r.upperBound...])) {
                t = String(t[..<r.lowerBound])
            }
        }
        return t.isEmpty ? nil : t
    }
}
