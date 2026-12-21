import ApplicationServices

/// Whether Pages has a non-empty selection. Key events and AX calls reach Pages on different
/// paths, so an AX step right after a key can run before Pages has handled the key (#114).
/// Reading the selection state through AX tells when the key is done.
@MainActor
public protocol SelectionReading {
    /// true: something is selected; false: a caret; nil: cannot tell.
    func hasSelection(pid: pid_t) -> Bool?
    /// False when no read can ever answer (no Accessibility): then nil is final, not "busy".
    var canRead: Bool { get }
}

public extension SelectionReading {
    var canRead: Bool { true }
}

/// Reads Edit > Copy in Pages' menu bar: Pages enables it only for a non-empty selection, and
/// AX reports the state as it is now, without opening the menu (checked on screen).
public final class MenuSelectionReader: SelectionReading {
    /// The Copy menu item found last (one AX call per read after the first, #137).
    private var cached: (pid: pid_t, copy: AXElement)?

    public init() {}

    public var canRead: Bool { AXIsProcessTrusted() }

    public func hasSelection(pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        if let c = cached, c.pid == pid, let enabled = c.copy.value(kAXEnabledAttribute) as? Bool {
            return enabled
        }
        cached = nil
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        guard let bar = app.element(kAXMenuBarAttribute),
              let edit = bar.children.first(where: { $0.string(kAXTitleAttribute) == "Edit" }),
              let menu = edit.children.first,
              let copy = menu.children.first(where: { $0.string(kAXTitleAttribute) == "Copy" }),
              let enabled = copy.value(kAXEnabledAttribute) as? Bool
        else { return nil }
        AXUIElementSetMessagingTimeout(copy.ref, 0.5)
        cached = (pid, copy)
        return enabled
    }
}

/// Whether Pages shows a sheet or a dialog (#180).
@MainActor
public protocol DialogReading {
    /// true: a sheet or dialog is up; false: none; nil: cannot tell.
    func showsDialog(pid: pid_t) -> Bool?
}

/// Reads Pages' windows: a sheet on the focused or main window, or a dialog window in front.
public struct PagesDialogReader: DialogReading {
    public init() {}

    public func showsDialog(pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        let focused = app.element(kAXFocusedWindowAttribute)
        // Pages' close sheet ("Do you want to keep this new document?") is the focused window
        // itself, role AXSheet (checked on screen, #180).
        if let f = focused {
            if f.role == "AXSheet" { return true }
            let sub = f.string(kAXSubroleAttribute)
            if sub == kAXDialogSubrole || sub == kAXSystemDialogSubrole { return true }
        }
        guard let win = app.element(kAXMainWindowAttribute) ?? focused else { return nil }
        return win.children.contains { $0.role == "AXSheet" }
    }
}
