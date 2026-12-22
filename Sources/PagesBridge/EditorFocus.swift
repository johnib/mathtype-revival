// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import EditorUI

/// The editor's keyboard after a File > Update, and the app that the user chose meanwhile (#195).
///
/// The user can switch to another app at any moment of the commit. That app keeps the front and
/// the keyboard:
/// - It came to the front before the editor asks: the editor does not take the keyboard.
/// - It came in the moment between the answer and the take: macOS then gives the keyboard to the
///   editor, although the user chose the other app last. No check before the take can see that. But
///   macOS tells each app switch, in order: a switch from before the take that the main run loop
///   had not got yet comes after it. The editor then gives the keyboard to that app.
/// - It came after the take: macOS takes the keyboard from the editor itself.
@MainActor
public final class EditorFocus {
    /// What this asks of macOS (tests replace it).
    public struct System {
        /// The front app, as of the last app switch the main run loop got.
        public var front: @MainActor () -> pid_t?
        /// The app that has the keyboard, live. With Fast Insert that is our app, with Pages in front.
        public var keyboard: @MainActor () -> pid_t?
        /// Makes our app the active one, at once.
        public var takeFront: @MainActor () -> Void
        /// Gives the front from our app to another one.
        public var giveFront: @MainActor (pid_t) -> Void
        /// Calls back for each app that comes to the front, in order. Returns what stops it.
        public var watchSwitches: @MainActor (_ onSwitch: @escaping @MainActor (pid_t) -> Void) -> @MainActor () -> Void
        public var me: pid_t

        public static var live: System {
            System(front: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
                   keyboard: { KeyboardFocus.pid() },
                   takeFront: { Activation.takeFront() },
                   giveFront: { pid in
                       guard let app = NSRunningApplication(processIdentifier: pid) else { return }
                       Activation.yieldAndActivate(app)
                   },
                   watchSwitches: { onSwitch in
                       let center = NSWorkspace.shared.notificationCenter
                       let observer = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                         object: nil, queue: .main) { note in
                           let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                           guard let pid = app?.processIdentifier else { return }
                           MainActor.assumeIsolated { onSwitch(pid) }
                       }
                       return { center.removeObserver(observer) }
                   },
                   me: getpid())
        }
    }

    private let system: System
    private let pages: @MainActor () -> pid_t?
    private weak var editor: EditorWindowController?
    private var stopWatching: (@MainActor () -> Void)?

    /// The editor took the keyboard. With Fast Insert on until the next app switch, off until our
    /// app is the active one.
    private var taken = false
    /// Counts the takes: the limit of one does not end a later one.
    private var takes = 0
    /// The app that the user chose just before our app came to the front.
    private var chosen: pid_t?
    /// How long our app may need to become the active one, after the commit has waited for it.
    static let activationLimit: Duration = .seconds(2)

    /// Connects `editor`, which then keeps the result. `pages`: the Pages it works for.
    @discardableResult
    public static func connect(_ editor: EditorWindowController, pages: @escaping @MainActor () -> pid_t?,
                               system: System = .live) -> EditorFocus {
        let focus = EditorFocus(editor, pages: pages, system: system)
        editor.mayTakeKeyboard = { focus.userIsHere }
        editor.willTakeKeyboardBack = { focus.willTake() }
        return focus
    }

    private init(_ editor: EditorWindowController, pages: @escaping @MainActor () -> pid_t?, system: System) {
        self.editor = editor
        self.pages = pages
        self.system = system
        stopWatching = system.watchSwitches { [weak self] in self?.switched(to: $0) }
    }

    isolated deinit { stopWatching?() }

    private var userIsHere: Bool { Self.userIsHere(pages: pages(), system: system) }

    /// Pages or our app is in front, now and as of the last app switch we know. False: the user
    /// chose another app, and no window or alert of ours may take the front or the keyboard.
    public static func userIsHere(pages: pid_t?, system: System = .live) -> Bool {
        CommitAlert.showNow(front: system.front(), pages: pages, me: system.me)
            && CommitAlert.showNow(front: system.keyboard(), pages: pages, me: system.me)
    }

    private func willTake() {
        guard let editor else { return }
        taken = true
        chosen = nil
        takes += 1
        let take = takes
        guard !editor.keepsHostInFront else { return }
        system.takeFront()
        // The commit waits for our app now (`PagesHost.activationTimeout`). On a busy Mac that takes longer
        // than its limit, and the user's switch must not be forgotten before.
        Task { [weak self, commit = editor.commitTask] in
            await commit?.value
            var time = FreeTime()
            try? await time.pause(Self.activationLimit)
            if let self, self.takes == take { self.end() }
        }
    }

    private func end() {
        taken = false
        chosen = nil
    }

    private func switched(to pid: pid_t) {
        guard taken, let editor else { return }
        if pid == system.me {
            let chosen = chosen
            end()
            if let chosen { giveBack(to: chosen, editor) }
        } else if pid == pages() {
            chosen = nil
        } else if system.keyboard() == system.me {
            // It came to the front before the take, and we have the keyboard.
            end()
            giveBack(to: pid, editor)
        } else if editor.keepsHostInFront {
            end() // the usual switch: that app has the keyboard
        } else {
            chosen = pid // our app may still be on its way to the front
        }
    }

    private func giveBack(to pid: pid_t, _ editor: EditorWindowController) {
        guard editor.isOpen else { return }
        Diag.log(.app, .notice, "another app came to the front as the editor took the keyboard: it gets the keyboard")
        if editor.keepsHostInFront { editor.giveKeyboardUp() } else { system.giveFront(pid) }
    }
}
