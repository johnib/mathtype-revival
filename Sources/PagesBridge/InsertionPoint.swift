// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import EditorUI
import Foundation

/// At Cmd+E: does Pages have an insertion point for the new equation (#480)? Without one the close
/// stops with MTR-206, after the user has made the equation. The editor opens all the same, with a
/// hint: the user can click in the text later.
public enum InsertionPoint {
    public static let missing = "No insertion point in Pages: click in the text, or double-click the table cell."

    /// A new equation. An equation that was opened from the document goes to its own place.
    @MainActor
    public static func isNeeded(by host: any EquationHost) -> Bool { (host as? PagesHost)?.target == .caret }

    /// Reads it on a background queue and calls `done` on the main thread: the editor opens without a
    /// wait. Call it before the editor opens, while Pages has the keyboard.
    public static func load(pid: pid_t, look: @escaping @Sendable (pid_t) -> Bool? = { look(pid: $0) },
                            done: @escaping @MainActor @Sendable (Bool?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let has = look(pid)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(has) } }
        }
    }

    public static func look(pid: pid_t) -> Bool? {
        look(pid: pid, keyboard: { KeyboardFocus.accessibilityPID() },
             lineBreak: { MenuTextCaretReader.lineBreakItem(pid: pid)?.enabled })
    }

    /// nil: not known. When Pages has lost the keyboard to the editor, all its menu items are off, so a
    /// look counts only with the keyboard in Pages before and after it.
    static func look(pid: pid_t, keyboard: () -> pid_t?, lineBreak: () -> Bool?) -> Bool? {
        guard keyboard() == pid, let has = lineBreak(), keyboard() == pid else { return nil }
        return has
    }
}
