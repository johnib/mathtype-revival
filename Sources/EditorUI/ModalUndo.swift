// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// One Cmd+Z undoes one edit in a dialog (#382).
///
/// In the running app, AppKit closes the undo groups that were opened by event after each event
/// of its main event loop (`-[NSApplication run]` calls `+[NSUndoManager
/// _endTopLevelGroupings]`, seen in a backtrace). A dialog is an alert run modally, with an event
/// loop of its own that does not: every edit in a dialog's text field went into one undo group,
/// and one Cmd+Z undid them all. (Without a running app, as in most tests, an undo manager closes
/// its groups by run loop pass instead, so the bug did not show there.)
///
/// An observer of the modal run loop mode does the same step between events: before the loop
/// waits for the next event, and when a pass of the loop ends (the modal loop takes one event per
/// pass and handles it after the pass, so the groups closed there are the previous event's). `_endTopLevelGroupings` is AppKit's own (not public): if a later macOS drops it, this
/// does nothing and the bug comes back, which `ModalUndoTests` shows.
@MainActor
public enum ModalUndo {
    private(set) static var isInstalled = false
    static let endGroups = NSSelectorFromString("_endTopLevelGroupings")

    /// Closes the undo groups of the event that was just handled, as the main event loop does.
    static func endEvent() {
        let cls: AnyObject = UndoManager.self
        if cls.responds(to: endGroups) { _ = cls.perform(endGroups) }
    }

    /// The observer (once per process).
    public static func install() {
        guard !isInstalled else { return }
        isInstalled = true
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue, true, 0) { _, _ in
            MainActor.assumeIsolated { endEvent() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, CFRunLoopMode(RunLoop.Mode.modalPanel.rawValue as CFString))
    }
}
