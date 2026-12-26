// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Carbon.HIToolbox
import Diagnostics
import EditorUI
import MathLayout
import PagesBridge
import Telemetry

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, PrivacyMenuTarget {
    private var statusItem: NSStatusItem?
    private(set) var editor: EditorWindowController?
    /// Editors before `editor` whose commit still ran when the next one opened. A commit that fails opens its
    /// editor again, with the equation.
    private var earlier: [EditorWindowController] = []
    /// Start of the last open request, for the open-time log.
    private var openStart: ContinuousClock.Instant?
    /// The open's trace (#311), from Cmd+E or New Equation until the editor window is key.
    private var openFlow: Span?
    /// When the open of `openFlow` came to its window, and when the window was shown.
    private var openMarks: (window: Duration?, shown: Duration?)
    private lazy var appIcon = StatusIcon.bundleAppIcon()
    /// Cmd+E, registered only while Pages is the front app.
    private var hotKey: AppGatedHotKey?
    /// The reference of the last failure the user saw (MTR-###), for Copy Diagnostics (#328).
    private var lastErrorReference: String?
    /// Sends the reports that waited for a connection (#371), at launch and every 30 minutes.
    private var reportRetry: Timer?
    /// The hourly check for a new UTC day (#318).
    private var activeDayTimer: Timer?

    private let system: AppSystem
    private let settings: EditorSettings

    init(system: AppSystem = AppSystem(), settings: EditorSettings) {
        self.system = system
        self.settings = settings
        super.init()
        openHold.onUnclaimed = { [weak self] in self?.hotKeyDidNotCome() }
    }

    /// From the process start to now, for `mtr.launch.ms` (#318).
    static func millisecondsSinceProcessStart() -> Int {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let start = info.kp_proc.p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        return max(0, Int((Date().timeIntervalSince1970 - started) * 1_000))
    }
    /// Help, Report a Bug, Copy Diagnostics (#282, #328, #371), About and the version line (#481).
    private lazy var support = SupportActions(version: BuildInfo.current.versionText,
                                              inputs: { [weak self] in self?.diagnosticsInputs() ?? Self.emptyInputs })
    /// The app that was in front when the editor opened; Close and Return goes back to it.
    private var returnApp: NSRunningApplication?
    /// The edit-again read of a Cmd+E; a second Cmd+E during it is ignored.
    private let editAgain = EditAgainGate()
    /// The open of a Cmd+E that runs.
    var openTask: Task<Void, Never>? { editAgain.task }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The local record of this run and the one before (#312): never sent anywhere.
        Diag.file = DiagnosticsFile(folder: DiagnosticsFile.logsFolder(appName: AppInfo.name))
        // A second copy hands over to the running one and quits (#47).
        if let other = SingleInstance.otherInstance() {
            Diag.log(.app, .notice, "already running (pid \(other.processIdentifier)): hand over and quit")
            SingleInstance.handOver(to: other) {
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        // The send gate (#314): with no key, a no from the user or any off switch, nothing is sent.
        telemetryOff = Telemetry.install()
        // Where Help gives the front back when it closes (#410).
        FrontAppTracker.start()
        // Main-thread stalls over 1 s, with the flow phase (#324): the log and the local file,
        // and telemetry only through the gate.
        StallWatchdog.shared.start()
        // What waited while the Mac slept goes out after the wake (#315).
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                                          queue: nil) { _ in Telemetry.flushAfterWake() }
        // Without STIX Two Math no template can be laid out: say so and stop, do not crash (#294).
        // The check runs off the main thread with a time limit: it can wait on the font server,
        // and an answer that never comes must not freeze the launch (#389).
        MathFont.checkAtLaunch { [weak self, system] result in
            switch result {
            case .problem(let problem):
                Diag.log(.app, .error, "math font missing")
                system.activate()
                let alert = AppAlert.make()
                alert.messageText = "\(AppInfo.name) cannot start"
                alert.informativeText = problem
                alert.addButton(withTitle: "Quit")
                ModalQueue.run { // not inside this main-queue block (#417)
                    alert.runModal()
                    NSApp.terminate(nil)
                }
            case .timedOut:
                // Go on: a missing font then stops at the first layout, with the same message.
                Diag.log(.app, .error, "math font check timed out (\(DiagCode.fontCheckTimeout.reference))",
                         fields: ["code": .token(DiagCode.fontCheckTimeout)])
                self?.finishLaunching()
            case .ok:
                self?.finishLaunching()
            }
        }
    }

    /// The launch after the font check (#389): menus, the status item, Cmd+E.
    private func finishLaunching() {
        // Font lookups go to the font server; do them once now, not on the first keystroke (#108),
        // off the main thread, so a font server stall cannot freeze the app (#386).
        FontTable.warmUpAtLaunch()
        let mainMenu = MainMenu.make()
        // Debug menu in the editor menu bar too: the status item can be hidden when the
        // menu bar is full, and then scripts cannot reach it.
        // Only in debug builds, or with the hidden MTRShowDebugMenu key (#283).
        let showDebug = DebugMenu.isShown()
        if showDebug {
            let editorDebug = NSMenu(title: "Debug")
            editorDebug.addItem(withTitle: "Insert Test Equation", action: #selector(insertTestEquation(_:)),
                                keyEquivalent: "").target = self
            mainMenu.addItem(withTitle: "Debug", action: nil, keyEquivalent: "").submenu = editorDebug
        }
        // The fallback (docs/spec.md): a native Pages equation from the LaTeX.
        if let file = mainMenu.item(withTitle: "File")?.submenu {
            let at = (file.items.firstIndex { $0.title == MainMenu.updateTitle } ?? file.items.count - 1) + 1
            file.insertItem(.separator(), at: at)
            file.insertItem(withTitle: PagesEquationDialog.menuTitle, action: #selector(insertAsPagesEquation(_:)),
                            keyEquivalent: "", at: at + 1).target = self
        }
        if let help = mainMenu.item(withTitle: "Help")?.submenu {
            for item in help.items { item.target = support }
        }
        support.showAboutFrom(mainMenu)
        // Reports that could not be sent before go now, and then every 30 minutes (#371). Only
        // reports the user sent with Report a Bug; telemetry has its own exporter.
        let support = support
        Task { await support.sendWaitingReports() }
        reportRetry = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { _ in
            Task { await support.sendWaitingReports() }
        }
        NSApp.mainMenu = mainMenu

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = StatusIcon.make()
        item.button?.toolTip = AppInfo.name
        let menu = NSMenu()
        menu.addItem(withTitle: "New Equation", action: #selector(newEquation(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: Self.fastInsertTitle, action: #selector(toggleFastInsert(_:)), keyEquivalent: "")
            .target = self
        // Launch at Login (#293).
        menu.addItem(withTitle: FirstRun.launchAtLoginTitle, action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
            .target = self
        // Telemetry consent (#316): here too, as the main menu shows only with the editor open.
        menu.addItem(withTitle: PrivacyLinks.privacyTitle, action: #selector(showPrivacySettings(_:)), keyEquivalent: "")
            .target = self
        menu.addItem(.separator())
        let debug = NSMenu(title: "Debug")
        if showDebug {
            debug.addItem(withTitle: "Insert Test Equation", action: #selector(insertTestEquation(_:)), keyEquivalent: "")
            menu.addItem(withTitle: "Debug", action: nil, keyEquivalent: "").submenu = debug
            menu.addItem(.separator())
        }
        // Help and support, with the editor closed too (#328).
        for item in [NSMenuItem(title: "\(AppInfo.name) Help", action: #selector(SupportActions.openHelp(_:)), keyEquivalent: ""),
                     NSMenuItem(title: SupportActions.reportBugTitle, action: #selector(SupportActions.reportBugFromMenu(_:)),
                                keyEquivalent: ""),
                     NSMenuItem(title: SupportActions.copyDiagnosticsTitle,
                                action: #selector(SupportActions.copyDiagnosticsFromMenu(_:)), keyEquivalent: "")] {
            item.target = support
            menu.addItem(item)
        }
        menu.addItem(support.refusedItem)
        menu.addItem(support.versionItem())
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "")
        for i in menu.items + debug.items
        where i.action == #selector(newEquation(_:)) || i.action == #selector(insertTestEquation(_:)) {
            i.target = self
        }
        item.menu = menu
        statusItem = item

        // Crash and hang reports from MetricKit (#323): kept locally; sent only through the gate.
        CrashReporter.shared.start()
        // MTRDebugCrash (dev builds only, once): crash on purpose to test the report.
        if CrashReports.takeDebugCrash(channel: BuildInfo.current.channel, defaults: .standard) {
            Diag.log(.app, .notice, "debug crash in 2 s (MTRDebugCrash)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { fatalError("MTRDebugCrash") }
        }

        let key = HotKey(keyCode: UInt32(kVK_ANSI_E), modifiers: UInt32(cmdKey)) { [weak self] in
            self?.hotKeyPressed()
        }
        let gate = AppGatedHotKey(hotKey: key, bundleIDs: [Pages.bundleID])
        // While Cmd+E is ours, the open hold starts at the Cmd+E press itself (#207, #213).
        gate.onUpdate = { [weak self] ours in
            guard let self else { return }
            if ours { self.openHold.arm() } else { self.openHold.disarm() }
        }
        gate.commitIsOver = { [weak self] in await self?.editor?.commitTask?.value }
        // Cmd+E cannot be set up (another app holds it): say so once (#293).
        gate.onError = { [weak self] error in
            let code = (error as? PagesBridgeError)?.code ?? .hotKeyRegistration
            Diag.log(.hotkey, .error, "hot key registration failed (\(code.reference))")
            if case PagesBridgeError.hotKeyRegistration(let status)? = error as? PagesBridgeError {
                Lifecycle.shared.hotkeyRegisterFailed(osStatus: Int(status)) // #318
            }
            self?.showHotKeyFailure(reference: code.reference)
        }
        gate.start()
        hotKey = gate
        if let error = gate.lastError { Diag.log(.hotkey, .error, "hot key: \(error)") }
        Diag.log(.app, .notice, "Accessibility: \(system.hasAccessibility() ? "granted" : "not granted")", fields: ["pages": .token(system.pagesAccess())])
        // Install, update, launch, the Accessibility state and the day's first use (#318). The
        // app runs for days: an hourly check records each new UTC day.
        Lifecycle.shared.launch(version: BuildInfo.current.version, launchMs: Self.millisecondsSinceProcessStart(),
                                axGranted: system.hasAccessibility(), pages: system.pagesAccess(), hotkeyOK: gate.lastError == nil,
                                fastInsert: fastInsert)
        activeDayTimer = Timer.scheduledTimer(withTimeInterval: 3_600, repeats: true) { _ in Lifecycle.shared.activeDay() }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [system] _ in
            Lifecycle.shared.axChecked(granted: MainActor.assumeIsolated { system.hasAccessibility() })
            Lifecycle.shared.activeDay()
            // Back after granting Accessibility: a calm moment for the telemetry notice (#316).
            MainActor.assumeIsolated { self.askConsentIfCalm() }
        }
        // The first run: a welcome once, then a word if Pages is not installed (#293).
        DispatchQueue.main.async { [weak self] in self?.showFirstRunMessages() }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil,
                                               queue: .main) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { self?.windowDidBecomeKey(window) }
        }
        // Fast insert: Cmd+E in the editor panel is the editor's, not the hot key's (#144).
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil,
                                               queue: .main) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { self?.windowDidResignKey(window) }
        }

        // Test hook: `MathTypeRevival -MTROpenEditorAtLaunch YES` opens the editor at once,
        // for scripted checks when the status item cannot be reached (#25).
        if UserDefaults.standard.bool(forKey: "MTROpenEditorAtLaunch") { openNew(source: .launchHook) }
    }

    /// `open` on the running app (Finder, Dock, Spotlight, `open -a`): a new equation. This is
    /// the way in when the status item is hidden in a full menu bar (#25).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Diag.log(.app, .info, "reopen")
        openNew(source: .reopen)
        return false
    }

    /// Nothing is lost with the app: a commit that runs comes to its end, an equation that is only in the
    /// editor is asked for, and the user's clipboard goes back (Pages can still have to paste our equation, and
    /// then the clipboard is only in our memory).
    ///
    /// Call `terminate` from an event (a menu, an alert) or a run loop block (`ModalQueue`). From a
    /// `DispatchQueue.main.async` block or a Task, "answer later" hangs the app: `terminate` waits inside
    /// the main queue, and the Task below never runs. `applicationDidFinishLaunching` does that only
    /// before the app has an editor or has used the clipboard. The question itself needs no later answer.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let commitRuns = editors.contains { $0.commitTask != nil }
        guard commitRuns || mayLoseTheEquation() else { return .terminateCancel }
        guard commitRuns || system.hasTheClipboard() else { return .terminateNow }
        Diag.log(.app, .notice, commitRuns ? "quit: waits for the commit that runs" : "quit: waits for Pages, to give the clipboard back")
        Task {
            if commitRuns {
                await commitsAreOver()
                // The commit can have failed: its editor is open again.
                guard await ModalQueue.result({ self.mayLoseTheEquation() }) else { return system.answerQuit(false) }
            }
            await system.giveClipboardBack()
            system.answerQuit(true)
        }
        return .terminateLater
    }

    private var editors: [EditorWindowController] { earlier + (editor.map { [$0] } ?? []) }

    private func commitsAreOver() async {
        while let task = editors.lazy.compactMap(\.commitTask).first {
            await task.value
            await Task.yield() // a task that is over can still be there for a moment
        }
    }

    /// Asks when an open or parked editor has an equation that is nowhere else (#612). No: the editor is in
    /// front again.
    private func mayLoseTheEquation() -> Bool {
        guard let unsaved = editors.last(where: \.hasUnsavedEquation) else { return true }
        system.activate()
        let alert = AppAlert.make()
        alert.messageText = "The equation is not in a document."
        alert.informativeText = "If you quit \(AppInfo.name) now, the equation in the editor is lost."
        let quit = alert.addButton(withTitle: "Quit Anyway"), cancel = alert.addButton(withTitle: "Cancel")
        // Return does not lose the equation: only a click does.
        quit.keyEquivalent = ""
        quit.hasDestructiveAction = true
        cancel.keyEquivalent = "\u{1b}"
        let quits = system.runModal(alert) == .alertFirstButtonReturn
        Diag.log(.app, .notice, "quit with an equation that is not in a document", fields: ["quits": .bool(quits)])
        if !quits {
            if unsaved === editor { openEditor(returnTo: nil, host: unsaved.host) } else { unsaved.showWindow(nil) }
        }
        return quits
    }

    func applicationWillTerminate(_ notification: Notification) {
        Telemetry.flushBeforeQuit() // 2 s at most; nothing when telemetry is off
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// How many presses of Cmd+E in Pages did not come to the app since the last one that did.
    private var lostHotKeys = 0

    /// Another app or a shortcut of macOS has Cmd+E: the event tap saw a press in Pages, and the hot key did not come
    /// (#614). macOS gives no error for that when the app registers its key. Said one time, at the second press: with
    /// a menu open, one press can get lost too.
    private func hotKeyDidNotCome() {
        guard let front = system.front(), front.bundleIdentifier == Pages.bundleID, hotKey?.hotKey.isRegistered != false else { return }
        lostHotKeys += 1
        guard lostHotKeys == 2 else { return }
        system.noteTheLostHotKey()
        lastErrorReference = DiagCode.hotKeyRegistration.reference
        showHotKeyFailure(reference: DiagCode.hotKeyRegistration.reference, from: front)
    }

    /// With an alert or a form of the app up, an editor would get no key and no click (#620). The welcome says "press
    /// Cmd+E": it closes, and then the editor opens. Any other one comes to the front, as it can have text of the user.
    private func waitsForTheModalWindow(then open: @escaping @MainActor () -> Void) -> Bool {
        guard let modal = system.modalWindow() else { return false }
        if modal === welcome?.window {
            Diag.log(.open, .info, "the welcome is open: close it first")
            system.endModal()
            ModalQueue.run(open) // after the end of the welcome
        } else {
            Diag.log(.open, .info, "an alert or a form is open: no editor now")
            openKeys.cancel()
            system.takeFront { true }
            Presentation.presenter.show(modal)
        }
        return true
    }

    /// Cmd+E in Pages: edit the selected equation, or a new one.
    func hotKeyPressed() {
        lostHotKeys = 0
        guard !waitsForTheModalWindow(then: { [weak self] in self?.hotKeyPressed() }) else { return }
        let front = system.front()
        Diag.log(.hotkey, .notice, "hot key Cmd+E",
                 fields: ["front": .token(FrontApp.of(bundleID: front?.bundleIdentifier, pages: Pages.bundleID))])
        let flow = Flow.begin(.open)
        flow.setOpen(source: .hotKey, appActive: NSApp.isActive)
        if let front, front.bundleIdentifier == Pages.bundleID {
            flow.setPages(version: Pages.version(at: front.bundleURL), variant: Pages.variant(at: front.bundleURL))
        }
        // An editor of New Equation, and no permission: it cannot get a place in Pages yet.
        let staysOut = !giveTheOpenEditorAPlace(in: front)
        if !staysOut, let editor, editor.isThere {
            Diag.log(.open, .info, editor.isShown ? "editor already open: bring it to the front" : "parked or minimized editor: bring it back")
            flow.set(.openMode, .token(editor.isShown ? OpenMode.alreadyOpen : .resumeParked))
            openKeys.cancel()
            lookForTheInsertionPoint(in: front, for: editor.host)
            openEditor(returnTo: front, host: editor.host)
            flow.end()
            return
        }
        guard let front, front.bundleIdentifier == Pages.bundleID else {
            openKeys.cancel()
            flow.refuseOpen(.notPages)
            return
        }
        // While Pages is in front it answers at once (#135).
        readDocumentName(of: front, in: flow)
        guard system.hasAccessibility() else {
            openKeys.cancel()
            flow.refuseOpen(.noAX, error: .noAccessibilityPermission)
            system.takeFront { true }
            showAccessibilityAlert(flow: flow, from: front)
            return
        }
        // Keys typed before the editor window is key would go into the document (#168).
        holdKeysForOpen()
        let started = editAgain.start(in: flow) { [weak self] in
            guard let self else { return }
            // The open is done (the editor shown, or the hold already ended on a failure).
            defer { self.openKeys.opened() }
            // A Close and Return may still be pasting into Pages: let it finish first.
            await self.editor?.commitTask?.value
            if let editor = self.editor, editor.isThere {
                // That commit failed and the editor came back (#75).
                flow.set(.openMode, .token(OpenMode.resumeParked))
                self.openEditor(returnTo: front, host: editor.host)
                return
            }
            var host = PagesHost(app: front)
            let read = flow.child(.editAgainRead)
            do {
                let found = try await Flow.$current.withValue(read) { try await self.system.readSelection(front) }
                read.end()
                flow.set(.openMode, .token(found == nil ? OpenMode.new
                                           : found?.original == nil ? .selectionUnreadable : .editAgain))
                if let found {
                    host = found
                    Diag.log(.open, .notice, found.original == nil
                         ? "the selection could not be read: new equation, inserted after any selection"
                         : "edit again: equation found in the selection")
                } else {
                    Diag.log(.open, .notice, "no equation selected: new equation")
                }
            } catch let error as PagesBridgeError
                where error.code == .selectionNotOnlyEquation || error.code == .clipboardNotHere {
                read.end(error: error)
                flow.refuseOpen(error.code == .clipboardNotHere ? .clipboardNotHere : .selectionHasText, error: error.code)
                // The close would paste over the text in the selection too, or could not replace the equation.
                Diag.log(.open, .notice, "edit again: \(error)")
                self.openKeys.end(typing: false)
                self.showRefusedOpen(error, in: front, flow: flow)
                return
            } catch {
                // The read failed: a new equation all the same (the read's span has the code).
                read.end(error: error)
                flow.set(.openMode, .token(OpenMode.new))
                Diag.log(.open, .error, "edit again: \(error)")
            }
            self.lookForTheInsertionPoint(in: front, for: host)
            self.openEditor(returnTo: front, host: host)
        }
        if started {
            openFlow?.end(outcome: .cancelled)
            openFlow = flow
        } else {
            flow.refuseOpen(.busy)
            Diag.log(.open, .info, "edit again already running: Cmd+E ignored")
        }
    }

    /// Cmd+E in Pages with an editor of New Equation open: its equation goes into Pages now, not on the clipboard
    /// (#613). What is selected in Pages stays, also one of our equations: the user did not open that one. With
    /// nothing in the editor it closes, and the Cmd+E is like each other one.
    /// False: the app may not put anything into Pages.
    private func giveTheOpenEditorAPlace(in front: NSRunningApplication?) -> Bool {
        guard let front, front.bundleIdentifier == Pages.bundleID, let editor, editor.host is StandaloneHost, editor.isThere else { return true }
        guard system.hasAccessibility() else { return false }
        if !editor.equationView.hasContent {
            returnApp = nil // Pages has the front already
            editor.closeWithoutCommit()
            Diag.log(.open, .info, "empty editor of New Equation: closed for the one of Pages")
        }
        guard editor.isOpen else { return true }
        let host = PagesHost(app: front)
        host.selectionUnknown = true
        editor.changeHost(to: host)
        Diag.log(.open, .notice, "editor of New Equation: its equation goes into Pages now")
        return true
    }

    /// Just before the editor opens: Pages still has the keyboard, and the open does not wait for the
    /// answer (#480). It comes when the editor is open.
    private func lookForTheInsertionPoint(in front: NSRunningApplication?, for host: EquationHost) {
        guard let front, front.bundleIdentifier == Pages.bundleID, InsertionPoint.isNeeded(by: host) else { return }
        InsertionPoint.load(pid: front.processIdentifier) { [weak self] has in
            Diag.log(.open, .info, "insertion point in Pages: \(has.map { $0 ? "yes" : "no" } ?? "not known")")
            guard let editor = self?.editor, editor.host === host, let has else { return }
            editor.hint = has ? nil : InsertionPoint.missing
        }
    }

    /// Keys typed between Cmd+E and the editor window (0.1-0.7 s) are kept, shortcuts too,
    /// and typed again into the editor once it is key (#168).
    /// The editor had the keyboard from its open to its close (no resign key).
    private var editorKeptKeyboard = false

    let openHold = KeyboardHold.forOpen()
    /// Ends the hold when the open is done, not on a fixed timer (#204).
    private lazy var openKeys = OpenKeyHold(openHold)

    private func holdKeysForOpen() {
        openKeys.begin()
    }

    /// Returns how many keys were typed again.
    @discardableResult
    private func releaseOpenHold() -> Int {
        let keptCount = openHold.kept.count
        openKeys.end(waitsAfterADeadKey: editor?.keepsHostInFront == false)
        if keptCount > 0 { Diag.log(.open, .info, "keys typed during the open: \(keptCount), typed again") }
        return keptCount
    }

    @objc func newEquation(_ sender: Any?) {
        openNew(source: .statusMenu)
    }

    /// A new equation from the menu bar, a reopen or the launch hook.
    func openNew(source: OpenSource) {
        guard !waitsForTheModalWindow(then: { [weak self] in self?.openNew(source: source) }) else { return }
        // A status menu click does not activate us, so the front app is the one to return to.
        let front = system.front()
        let flow = Flow.begin(.open)
        flow.setOpen(source: source, appActive: NSApp.isActive)
        if let editor, editor.isThere {
            flow.set(.openMode, .token(editor.isShown ? OpenMode.alreadyOpen : .resumeParked))
            openEditor(returnTo: nil, host: editor.host)
            flow.end()
            return
        }
        flow.set(.openMode, .token(OpenMode.new))
        openFlow?.end(outcome: .cancelled)
        openFlow = flow
        openEditor(returnTo: front == .current ? nil : front, host: StandaloneHost())
    }

    func openEditor(returnTo front: NSRunningApplication?, host: EquationHost) {
        openStart = .now
        openMarks = (openFlow?.elapsed, nil)
        if let front, front != .current { returnApp = front }
        let controller: EditorWindowController
        if let editor, editor.host === host {
            controller = editor
        } else {
            let pagesInFront = front?.bundleIdentifier == Pages.bundleID
            controller = EditorWindowController(host: host, settings: settings, keepsHostInFront: fastInsert && pagesInFront)
            // A new editor on the selection just read; a reopened one may have lost the
            // keyboard to Pages before.
            editorKeptKeyboard = true
            controller.onClose = { [weak self] c in self?.editorWillClose(c) }
            controller.onCommitError = { [weak self] c, error in
                self?.commitFailed(error, editor: c, flow: c.failedFlow)
            }
            EditorFocus.connect(controller, pages: { [weak controller] in
                (controller?.host as? PagesHost)?.app.processIdentifier
            })
            earlier.removeAll { $0.commitTask == nil && !$0.isOpen }
            if let editor, editor.commitTask != nil || editor.isOpen { earlier.append(editor) }
            editor = controller
        }
        if controller.keepsHostInFront {
            // Fast insert: the panel takes the keyboard, Pages stays the active app, so the
            // close causes no activation change and no Pages stall (#144). The menu bar
            // stays Pages'.
            hotKey?.suspended = true
        } else {
            // Regular policy while the editor is open, so the main menu shows.
            system.setPolicy(.regular)
            // The bundle has no icon file, so the Dock shows a blank icon unless we set one
            // after each switch to .regular; a value set at launch is not used (#10).
            NSApp.applicationIconImage = appIcon
            system.takeFront { [weak controller] in controller?.isThere == true }
        }
        controller.showWindow(nil)
        if let window = controller.window { Presentation.presenter.show(window) }
        openMarks.shown = openFlow?.elapsed
        // "Equation in <document>" when opened from Pages (#41). Read in the background:
        // Pages answers slowly right after it loses the front, and the open must not wait
        // for it (#135, #136). The read started at Cmd+E, while Pages was still in front.
        // Not for New Equation: its equation goes on the clipboard, also with Pages in front (#631).
        let pages = front.flatMap { $0.bundleIdentifier == Pages.bundleID && controller.host is PagesHost ? $0 : nil }
        if let pages {
            // A read from this Cmd+E is in flight or done; else (status menu) read now.
            if documentName?.pid != pages.processIdentifier
                || ContinuousClock.now - documentNameStart > .seconds(5) { readDocumentName(of: pages) }
            controller.setDocumentName(documentName?.name)
        } else {
            controller.setDocumentName(nil)
        }
    }

    /// The front document name of the last read (`name` nil until it is in).
    private var documentName: (pid: pid_t, name: String?)?
    private var documentNameRead = 0
    private var documentNameStart = ContinuousClock.now

    /// Reads the front document's name of `app` in the background; puts it in the editor
    /// title when it comes, if the editor is still open for that app.
    private func readDocumentName(of app: NSRunningApplication, in flow: Span? = nil) {
        let span = (flow ?? openFlow)?.child(.documentName)
        let pid = app.processIdentifier
        documentNameRead += 1
        let read = documentNameRead
        documentName = (pid, nil)
        let start = ContinuousClock.now
        documentNameStart = start
        system.readDocumentName(pid) { [weak self] name in
            span?.end()
            guard let self, read == self.documentNameRead else { return }
            documentName = (pid, name)
            Diag.log(.open, .info, String(format: "document name read in %.0f ms: %@",
                        (ContinuousClock.now - start) / .milliseconds(1), name == nil ? "none" : "found"))
            if let editor, editor.isThere, editor.host is PagesHost, returnApp?.processIdentifier == pid {
                editor.setDocumentName(name)
            }
        }
    }

    static let fastInsertTitle = "Fast Insert (Keep Pages in Front)"
    static let fastInsertKey = "MTRFastInsert"
    /// Fast insert (#144), off by default: the editor opens as a panel over Pages, Pages
    /// stays the active app (its menu bar shows), and Close and Return is about 2.5 s faster.
    private var fastInsert: Bool { system.defaults.bool(forKey: Self.fastInsertKey) }

    @objc func toggleFastInsert(_ sender: Any?) {
        system.defaults.set(!fastInsert, forKey: Self.fastInsertKey)
        FeatureUse.prefsChanged(.fastInsert, value: fastInsert) // #322
        Diag.log(.app, .notice, "fast insert \(fastInsert ? "on" : "off") (from the next open)")
    }

    // MARK: Diagnostics (#328)

    static let emptyInputs = DiagnosticsReport.Inputs(
        appVersion: "?", build: "?", commit: "?", bundleID: "?", signature: "?", buildKind: "?", macOS: "?",
        arch: "?", pagesVersion: nil, pagesLanguage: nil, pagesRunning: false, accessibility: false,
        hotKey: "?", lastErrorReference: nil, fastInsert: false)

    /// Why telemetry is off (empty: on), from the launch (#314).
    private var telemetryOff: [TelemetryOff] = []

    /// Versions and states only: no equation, document, clipboard or settings values.
    private func diagnosticsInputs() -> DiagnosticsReport.Inputs {
        var i = diagnosticsBaseInputs()
        i.eventTap = KeyboardHold.tapState.rawValue
        let off = TelemetryController.shared?.offReasons ?? telemetryOff
        i.telemetry = off.isEmpty ? "on" : "off (" + off.map(\.rawValue).joined(separator: ", ") + ")"
        i.sessionID = TelemetryIDs.instanceID.uuidString
        // Only an ID that exists: Copy Diagnostics never makes one.
        i.installID = UserDefaults.standard.string(forKey: TelemetryIDs.installKey)
        i.crashReports = { CrashReports.summaries() }
        return i
    }

    private func diagnosticsBaseInputs() -> DiagnosticsReport.Inputs {
        let info = Bundle.main.infoDictionary ?? [:]
        let pagesURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Pages.bundleID)
        let pages = pagesURL.flatMap { Bundle(url: $0)?.infoDictionary?["CFBundleShortVersionString"] as? String }
        let pagesLanguage = (UserDefaults(suiteName: Pages.bundleID)?.array(forKey: "AppleLanguages")?.first as? String)
            ?? Locale.preferredLanguages.first
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var hot = "not set up"
        if let gate = hotKey {
            if let e = gate.lastError as? PagesBridgeError { hot = "failed (\(e.code.reference))" }
            else { hot = gate.hotKey.isRegistered ? "registered (Pages in front)" : "waiting for Pages" }
        }
        return DiagnosticsReport.Inputs(
            appVersion: info["CFBundleShortVersionString"] as? String ?? "dev",
            build: info["CFBundleVersion"] as? String ?? "dev",
            commit: info["MTRGitCommit"] as? String ?? "unknown",
            bundleID: Bundle.main.bundleIdentifier ?? "none",
            signature: SigningInfo.kind(),
            buildKind: DebugMenu.isDebugBuild ? "debug" : "release",
            macOS: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            arch: SigningInfo.arch,
            pagesVersion: pages, pagesLanguage: pages == nil ? nil : pagesLanguage,
            pagesRunning: !NSRunningApplication.runningApplications(withBundleIdentifier: Pages.bundleID).isEmpty,
            accessibility: system.hasAccessibility(), hotKey: hot,
            lastErrorReference: lastErrorReference, fastInsert: fastInsert)
    }

    // MARK: First run (#293)

    private var loginItem: any LoginItemService { system.loginItem }
    /// While it is open.
    private var welcome: NSAlert?
    /// The steps to allow Pages, while they are open.
    private var permissionPanel: PagesPermissionPanel?

    @objc func toggleLaunchAtLogin(_ sender: Any?) {
        do {
            let on = try FirstRun.toggleLaunchAtLogin(loginItem)
            Diag.log(.app, .notice, "launch at login \(on ? "on" : "off")")
        } catch {
            Diag.log(.app, .error, "launch at login: \(error)")
            let alert = AppAlert.make()
            alert.messageText = "Launch at Login could not be changed"
            alert.informativeText = "macOS did not take the change. Try again in System Settings > General > Login Items."
            alert.addButton(withTitle: "OK")
            present(alert, on: editor)
        }
    }

    func showFirstRunMessages() {
        if FirstRun.shouldShowWelcome(defaults: system.defaults) {
            FirstRun.markWelcomeShown(defaults: system.defaults)
            let w = FirstRun.welcome(appName: AppInfo.name, accessibilityGranted: system.hasAccessibility(),
                                     telemetryOn: TelemetryController.shared?.sink.isEnabled == true)
            let alert = AppAlert.make()
            alert.messageText = w.title
            alert.informativeText = w.body
            for b in w.buttons { alert.addButton(withTitle: b) }
            let login = NSButton(checkboxWithTitle: "Open \(AppInfo.name) at login", target: nil, action: nil)
            login.state = loginItem.isEnabled ? .on : .off
            alert.accessoryView = login
            welcome = alert
            present(alert) { [weak self] r in
                guard let self else { return }
                self.welcome = nil
                if (login.state == .on) != self.loginItem.isEnabled { self.toggleLaunchAtLogin(nil) }
                if w.buttons.first == FirstRun.openAccessibilityTitle, r == .alertFirstButtonReturn {
                    self.showPermissionSteps()
                }
            }
        }
        let pagesInstalled = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Pages.bundleID) != nil
        if FirstRun.shouldWarnPagesMissing(pagesInstalled: pagesInstalled, defaults: system.defaults) {
            let alert = AppAlert.make()
            alert.messageText = "Pages is not installed"
            alert.informativeText = FirstRun.pagesMissingMessage(appName: AppInfo.name)
            alert.addButton(withTitle: "OK")
            alert.showsSuppressionButton = true
            present(alert) { [system] _ in
                if alert.suppressionButton?.state == .on { FirstRun.suppressPagesMissing(defaults: system.defaults) }
            }
        }
        // After the welcome (never on top of it, or of the Accessibility alert): the
        // telemetry notice, once (#316).
        askConsentIfCalm()
    }

    // MARK: Privacy (#316)

    private var consentWindow: ConsentWindow?
    private var consentShown = false
    private var privacyDialog: PrivacyDialog?
    private lazy var privacyBackend: PrivacySettings? = TelemetryController.shared.map { PrivacySettings($0) }

    /// The telemetry notice, at a calm moment only. Telemetry is on until the user turns it off.
    private func askConsentIfCalm() {
        guard let controller = TelemetryController.shared else { return }
        guard ConsentPrompt.isCalm(shouldNotify: controller.shouldNotify, accessibilityGranted: system.hasAccessibility(),
                                   editorOpen: editor?.isThere == true,
                                   commitRunning: editor?.commitTask != nil, modalOpen: NSApp.modalWindow != nil,
                                   alreadyShown: consentShown) else { return }
        consentShown = true
        let w = ConsentWindow(appName: AppInfo.name)
        w.onAnswer = { [weak self] allowed in
            Diag.log(.telemetry, .notice, "consent answered", fields: ["allowed": .bool(allowed)])
            if allowed {
                controller.acknowledgeNotice()
            } else {
                Task { @MainActor in await controller.setConsent(false) }
            }
            self?.consentWindow = nil
        }
        consentWindow = w
        system.activate()
        w.show()
    }

    /// Preferences > Privacy… and the status menu's Privacy….
    @objc func showPrivacySettings(_ sender: Any?) {
        guard let backend = privacyBackend else { return }
        let d = privacyDialog ?? PrivacyDialog(backend: backend)
        privacyDialog = d
        system.activate()
        d.show()
    }

    /// `front`: the app that gets the front back.
    private func showHotKeyFailure(reference: String, from front: NSRunningApplication? = nil) {
        let alert = AppAlert.make()
        alert.messageText = "Cmd+E is not available"
        alert.informativeText = FirstRun.hotKeyFailureMessage(reference: reference)
        alert.addButton(withTitle: "OK")
        present(alert, on: editor) { [system] _ in
            if let front, !front.isTerminated { system.giveFront(front, false) }
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleLaunchAtLogin(_:)) {
            item.state = loginItem.isEnabled ? .on : .off
            return true
        }
        if item.action == #selector(toggleFastInsert(_:)) {
            item.state = fastInsert ? .on : .off
            return true
        }
        if item.action == #selector(insertAsPagesEquation(_:)) {
            guard let editor, editor.isShown, editor.commitTask == nil else { return false }
            return editor.host is PagesHost && editor.equationView.hasContent
        }
        return true
    }

    /// File > Insert as Pages Equation (LaTeX): types the LaTeX into Pages' Insert > Equation
    /// dialog, then closes the editor without a commit. On failure the editor keeps the
    /// equation (#64).
    @objc func insertAsPagesEquation(_ sender: Any?) {
        guard let editor, let host = editor.host as? PagesHost else { return }
        let flow = Flow.begin(.nativeInsert)
        Task { @MainActor in
            do {
                try await Flow.$current.withValue(flow) { try await NativeInsertFlow.run(editor, inserter: host) }
                flow.end()
                Diag.log(.native, .notice, "native equation inserted")
            } catch {
                flow.setFailedAXStep(of: error)
                flow.end(error: error)
                commitFailed(error, editor: editor, flow: flow) // it is open again, with the equation
            }
        }
    }

    /// Closes the editor without a commit (its equation is cleared), then inserts the fixed
    /// test equation at the Pages caret.
    @objc func insertTestEquation(_ sender: Any?) {
        if let editor, editor.isShown {
            editor.equationView.load(.init())
            editor.closeWithoutCommit()
        }
        let flow = Flow.begin(.testInsert)
        flow.set(.channel, .token(BuildChannel.current))
        Task { @MainActor in
            do {
                let host = try PagesHost()
                try await Flow.$current.withValue(flow) { try await host.commit(TestEquation.make()) }
                flow.end()
                Diag.log(.native, .notice, "test equation inserted")
            } catch {
                flow.setFailedAXStep(of: error)
                flow.end(error: error)
                commitFailed(error, flow: flow)
            }
        }
    }

    /// A commit alert waiting for the user to come back to Pages or our app (#195).
    private var pendingAlert: (error: Error, editor: EditorWindowController?, alert: Span?)?
    private var pendingAlertObserver: NSObjectProtocol?

    /// `flow`: the failed flow. Its alert is a child span in that trace (#321): shown or
    /// deferred, and what the user chose.
    private func commitFailed(_ error: Error, editor c: EditorWindowController? = nil, flow: Span? = nil) {
        Diag.log(.commit, .error, "commit failed: \(error)")
        let alertSpan = flow?.child(.alert)
        let pages = (c?.host as? PagesHost)?.app.processIdentifier ?? Pages.running?.processIdentifier
        guard system.userIsHere(pages) else {
            // Another app is in front, chosen by the user: do not take the front from it. The
            // equation stays in the editor; the alert comes when Pages or we are in front.
            Diag.log(.commit, .notice, "commit failed with another app in front: the alert waits for Pages or the editor")
            alertSpan?.set(.alertDeferred, .bool(true))
            pendingAlert = (error, c, alertSpan)
            if pendingAlertObserver == nil {
                pendingAlertObserver = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
                ) { [weak self] note in
                    let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                    MainActor.assumeIsolated { self?.showPendingAlert(front: pid) }
                }
            }
            return
        }
        alertSpan?.set(.alertDeferred, .bool(false))
        showCommitAlert(error, editor: c, alert: alertSpan)
    }

    private func showPendingAlert(front: pid_t?) {
        guard let p = pendingAlert else { return }
        let pages = (p.editor?.host as? PagesHost)?.app.processIdentifier ?? Pages.running?.processIdentifier
        guard CommitAlert.showNow(front: front, pages: pages, me: getpid()) else { return }
        pendingAlert = nil
        if let o = pendingAlertObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        pendingAlertObserver = nil
        showCommitAlert(p.error, editor: p.editor, alert: p.alert)
    }

    private func showCommitAlert(_ error: Error, editor c: EditorWindowController?, alert span: Span?) {
        if let e = error as? PagesBridgeError { lastErrorReference = e.code.reference }
        if let c, c.isThere, NSApp.activationPolicy() != .regular {
            // A failed Close and Return: the editor is back with the equation (#75). Menu bar
            // and Dock icon as at open; the next close returns to Pages again.
            system.setPolicy(.regular)
            NSApp.applicationIconImage = appIcon
            if let pages = (c.host as? PagesHost)?.app, !pages.isTerminated { returnApp = pages }
        }
        // The user has minimized it during an Update: the message is about its equation.
        if let c, c.isThere, !c.isParked, !c.isShown { c.showWindow(nil) }
        let pages = (c?.host as? PagesHost)?.app
        // Not from an app that the user switches to now (#195).
        system.takeFront { [system] in system.userIsHere((pages ?? Pages.running)?.processIdentifier) }
        if case PagesBridgeError.noAccessibilityPermission = error {
            showAccessibilityAlert(trace: span?.traceID, alert: span, from: c?.isShown == true ? nil : pages)
            return
        }
        let isOpen = c?.isShown == true
        let spec = CommitAlert.make(for: error, editorOpen: isOpen, next: (c?.host as? PagesHost)?.nextClose,
                                    emptied: !isOpen && c?.equationView.state.equation.root.items.isEmpty == true,
                                    dialog: (c?.host as? PagesHost)?.seenDialog, trace: span?.traceID)
        span?.set(.alertShown, .bool(true))
        // The reference the user sees goes to the local file too, with no consent needed.
        Diag.log(.commit, .notice, "alert shown: " + ErrorReference.line(code: (error as? DiagnosableError)?.code ?? .unknown,
                                                                         trace: span?.traceID))
        let alert = AppAlert.make()
        alert.messageText = spec.message
        alert.informativeText = spec.info
        for b in spec.buttons { alert.addButton(withTitle: b) }
        present(alert, on: c) { r in
            let showsPages = spec.firstButtonShowsPages && r == .alertFirstButtonReturn
            span?.set(.alertAction, .token(showsPages ? AlertAction.showPages : .ok))
            span?.end()
            // Pages' dialog can be behind the editor (#190): Pages to the front shows it.
            if spec.firstButtonShowsPages, r == .alertFirstButtonReturn, let pages, !pages.isTerminated {
                // Out of the way, with its equation; Cmd+E brings it back (#192).
                if isOpen { c?.park() }
                self.system.giveFront(pages, true)
                Diag.log(.open, .info, "editor parked to show the Pages dialog")
            }
        }
    }

    /// Cmd+E on a selection that the close could not replace (#476).
    private func showRefusedOpen(_ error: PagesBridgeError, in pages: NSRunningApplication, flow: Span) {
        lastErrorReference = error.code.reference
        // The user went to another app during the read: no alert takes the front from it (#195).
        guard system.userIsHere(pages.processIdentifier) else { return NSSound.beep() }
        let span = flow.child(.alert)
        let spec = CommitAlert.refusedOpen(error, trace: flow.traceID)
        span.set(.alertShown, .bool(true))
        Diag.log(.open, .notice, "alert shown: " + ErrorReference.line(code: error.code, trace: flow.traceID))
        system.takeFront { [system] in system.userIsHere(pages.processIdentifier) }
        let alert = AppAlert.make()
        alert.messageText = spec.message
        alert.informativeText = spec.info
        for b in spec.buttons { alert.addButton(withTitle: b) }
        present(alert) { _ in
            span.set(.alertAction, .token(AlertAction.ok))
            span.end()
            if !pages.isTerminated { self.system.giveFront(pages, false) }
        }
    }

    /// Shows an alert in front (#99): as a sheet on the open editor, else as an app-modal
    /// alert after the app is active. The sheet does not block the run loop, so Cmd+E and
    /// the editor keep working while it is up.
    private func present(_ alert: NSAlert, on c: EditorWindowController? = nil,
                         then done: @escaping @MainActor (NSApplication.ModalResponse) -> Void = { _ in }) {
        if let c, let window = c.window, c.isShown { return system.showSheet(alert, window, done) }
        system.activate()
        // From a run loop block, in order (#417): present is often called inside a main-queue job
        // (a commit's task, the first-run block), where runModal held up all main-actor work.
        ModalQueue.run { [system] in done(system.runModal(alert)) }
    }

    /// PagesHost needs Accessibility (key events and the Baseline Shift field). macOS does not
    /// always show its own prompt (#26), so say what to turn on and open the right pane.
    /// `flow`: a refused open (the alert is a child of it); `trace`/`alert`: a failed commit's.
    /// `front`: the app that gets the front back at Cancel; nil: the editor has it.
    private func showAccessibilityAlert(flow: Span? = nil, trace: TraceID? = nil, alert span: Span? = nil,
                                        from front: NSRunningApplication?) {
        let span = span ?? flow?.child(.alert)
        // A refused open (Cmd+E or the menu) or a failed commit (#318).
        Lifecycle.shared.axAlertShown(trigger: flow != nil ? .hotkey : .commit, pages: system.pagesAccess())
        let line = ErrorReference.line(code: .noAccessibilityPermission, trace: trace ?? flow?.traceID)
        span?.set(.alertShown, .bool(true))
        Diag.log(.app, .notice, "alert shown: " + line)
        let alert = AppAlert.make()
        let access = system.pagesAccess()
        alert.messageText = PagesPermission.title(appName: AppInfo.name)
        alert.informativeText = PagesPermission.body(appName: AppInfo.name, access: access, equationWaits: flow == nil) + "\n\n" + line
        alert.addButton(withTitle: PagesPermission.continueTitle)
        alert.addButton(withTitle: PagesPermission.laterTitle)
        present(alert, on: editor) { [weak self, system] r in
            span?.set(.alertAction, .token(r == .alertFirstButtonReturn ? AlertAction.openSettings : .cancel))
            span?.end()
            if r == .alertFirstButtonReturn {
                Lifecycle.shared.axSettingsOpened()
                self?.showPermissionSteps()
            } else if let front, !front.isTerminated {
                system.giveFront(front, false)
            }
        }
    }

    /// System Settings, and beside it what to click there.
    private func showPermissionSteps() {
        permissionPanel?.close()
        permissionPanel = system.askForPages { [weak self] in
            guard let self else { return }
            Lifecycle.shared.axChecked(granted: true)
            self.askConsentIfCalm()
        }
    }

    func windowDidResignKey(_ window: NSWindow?) {
        guard let editor, window === editor.window else { return }
        hotKey?.suspended = false
        // The user may click in Pages now: its selection can change (#170). Not `isShown`: Cmd+H hides the editor
        // before this comes.
        if editor.isOpen { editorKeptKeyboard = false }
    }

    private func windowDidBecomeKey(_ window: NSWindow?) {
        if let editor, window === editor.window, editor.keepsHostInFront { hotKey?.suspended = true }
        // From the open's start (Cmd+E or the menu) to the key window: the same time as the
        // open span's duration (#319).
        var ms: Double?
        if let editor, window === editor.window {
            let replayed = releaseOpenHold()
            if let flow = openFlow {
                let total = flow.elapsed
                ms = total / .milliseconds(1)
                flow.setOpenParts(window: openMarks.window, shown: openMarks.shown, total: total)
                flow.endOpen(keysReplayed: replayed)
            }
            openFlow = nil
        }
        guard let start = openStart, window === editor?.window else { return }
        openStart = nil
        let msOpen = ms ?? (ContinuousClock.now - start) / .milliseconds(1)
        Diag.log(.open, .info, String(format: "editor key after %.1f ms (app active: %@)", msOpen, NSApp.isActive ? "yes" : "no"))
    }

    private func editorWillClose(_ c: EditorWindowController) {
        hotKey?.suspended = false
        // Fast insert, and Pages got no click or key while the editor was open: its selection
        // is the one the editor opened from (#170). Without fast insert the check stays: the
        // Pages stall after the activation change costs that time anyway, and the check keeps
        // a changed selection safe (#175). An Update gave Pages the keyboard for a moment.
        (c.host as? PagesHost)?.selectionUnchanged = c.keepsHostInFront && editorKeptKeyboard && !c.gaveKeyboardToHost
        if c.keepsHostInFront, returnApp.map({ system.front() == $0 }) == true {
            // Fast insert: Pages never left the front; nothing to hand back.
            Diag.log(.app, .info, "return (kept in front)",
                     fields: ["to": .token(FrontApp.of(bundleID: returnApp?.bundleIdentifier, pages: Pages.bundleID))])
            returnApp = nil
            return
        }
        // Back to menu-bar-only.
        system.setPolicy(.accessory)
        // Close and Return: give the caret back to the app we came from.
        if let app = returnApp, !app.isTerminated {
            system.giveFront(app, false)
            Diag.log(.app, .info, "return", fields: ["to": .token(FrontApp.of(bundleID: app.bundleIdentifier, pages: Pages.bundleID))])
            // A close right after the open (a held Cmd+W, #176) can lose the race with the
            // open's activation: we would stay in front with no window, keys going nowhere.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self, system.front() == .current, editor?.isShown != true, !app.isTerminated else { return }
                Diag.log(.app, .notice, "still in front with no editor: return again",
                         fields: ["to": .token(FrontApp.of(bundleID: app.bundleIdentifier, pages: Pages.bundleID))])
                system.giveFront(app, false)
            }
        }
        returnApp = nil
    }
}

/// The Privacy windows' link to the Telemetry target (#316).
@MainActor
final class PrivacySettings: PrivacyBackend {
    let controller: TelemetryController
    init(_ controller: TelemetryController) { self.controller = controller }
    var consentGiven: Bool { controller.consentGiven }
    var hardOffText: String? { controller.hardOff?.userText }
    func setConsent(_ allowed: Bool) async { await controller.setConsent(allowed) }
    func resetInstallID() async { await controller.resetInstallID() }
    func dataSent() async -> (sent: [Data], queued: [Data]) { await controller.dataSent() }
}
