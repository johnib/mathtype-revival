import ApplicationServices

/// Whether Pages has a non-empty selection. Key events and AX calls reach Pages on different
/// paths, so an AX step right after a key can run before Pages has handled the key (#114).
/// Reading the selection state through AX tells when the key is done.
@MainActor
public protocol SelectionReading {
    /// true: something is selected; false: a caret; nil: cannot tell.
    func hasSelection(pid: pid_t) -> Bool?
}

/// Reads Edit > Copy in Pages' menu bar: Pages enables it only for a non-empty selection, and
/// AX reports the state as it is now, without opening the menu (checked on screen).
public struct MenuSelectionReader: SelectionReading {
    public init() {}

    public func hasSelection(pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXElement.application(pid: pid, messagingTimeout: 0.5)
        guard let bar = app.element(kAXMenuBarAttribute),
              let edit = bar.children.first(where: { $0.string(kAXTitleAttribute) == "Edit" }),
              let menu = edit.children.first,
              let copy = menu.children.first(where: { $0.string(kAXTitleAttribute) == "Copy" }),
              let enabled = copy.value(kAXEnabledAttribute) as? Bool
        else { return nil }
        return enabled
    }
}
