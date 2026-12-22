// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import ApplicationServices

/// The name of the front document of an app, for the editor title
/// ("Equation in <document>", issue #41). Read from the app's main window
/// title through Accessibility; nil without permission or without a window.
public enum DocumentName {
    /// Blocks until the app answers. Right after Pages loses the front it takes 1.8-2.7 s, so
    /// a 0.5 s timeout gave no name (#135); on the main thread it held up the editor (#136).
    /// Use `load` from the main thread.
    public static func front(pid: pid_t, timeout: Float = 4) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let ax = AXElement.application(pid: pid, messagingTimeout: timeout)
        let window = ax.element(kAXMainWindowAttribute) ?? ax.element(kAXFocusedWindowAttribute)
        return window.flatMap { clean($0.string(kAXTitleAttribute)) }
    }

    /// Reads the name on a background queue and calls `done` on the main thread, so the
    /// editor opens without waiting for Pages (#136).
    public static func load(pid: pid_t, read: @escaping @Sendable (pid_t) -> String? = { front(pid: $0) },
                            done: @escaping @MainActor @Sendable (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let name = read(pid)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(name) } }
        }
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
