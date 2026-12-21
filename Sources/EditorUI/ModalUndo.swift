import AppKit

/// One Cmd+Z undoes one edit in a dialog (#382).
///
/// Dialogs are alerts run modally, so the run loop is in `.modalPanel` mode. An undo manager
/// closes its open group at the end of each event only in its `runLoopModes`, `[.default]` by
/// default: in a dialog the group never closed, and one Cmd+Z undid every edit since the dialog
/// opened. A text field's editor keeps its edits in the field's own undo manager (not the
/// window's), which exists only while the field is edited; so before each event of a modal
/// session, the undo managers of the modal window and of its field editor get the modal mode.
@MainActor
public enum ModalUndo {
    private(set) static var isInstalled = false
    /// The window of the running modal session (tests put in their own: a real modal session
    /// in the test process stops it).
    static var modalWindow: () -> NSWindow? = { NSApp?.modalWindow }

    /// The window's undo manager and the one of the field being edited in it.
    public static func prepare(_ window: NSWindow) {
        add(window.undoManager)
        if let editor = window.firstResponder as? NSTextView { add(editor.undoManager) }
    }

    private static func add(_ um: UndoManager?) {
        guard let um, !um.runLoopModes.contains(.modalPanel) else { return }
        um.runLoopModes = um.runLoopModes + [.modalPanel]
    }

    /// A run loop observer in the modal mode: at each pass (before the event is handled),
    /// `prepare` the modal window.
    public static func install() {
        guard !isInstalled else { return }
        isInstalled = true
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeSources.rawValue | CFRunLoopActivity.afterWaiting.rawValue, true, 0) { _, _ in
            MainActor.assumeIsolated {
                if let w = modalWindow() { prepare(w) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, CFRunLoopMode(RunLoop.Mode.modalPanel.rawValue as CFString))
    }
}
