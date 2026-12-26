// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import MathCore
import MathLayout
import MathExport
import UniformTypeIdentifiers

/// The editor window: the equation view and the status bar.
///
/// It is its window's delegate. Closing the window (File > Close and Return, Cmd+W, or the
/// close button) commits a non-empty equation to the host; File > Update (Cmd+S) commits it and
/// keeps the window open. Closing with an empty equation asks the host to remove its picture
/// (one put in by Update, or the one opened for editing), as MathType deletes an equation whose
/// window closes empty (#85).
@MainActor
public final class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    public static let windowTitle = "Equation"
    static let statusHeight: CGFloat = 22
    /// About the width of the MathType 6 window in the reference picture (516 pt, #41).
    public static let defaultWidth: CGFloat = 516

    public private(set) var host: EquationHost
    public let equationView: EquationView
    /// The equation area: scrolls the equation view (#155).
    public let equationScrollView: EquationScrollView
    public let statusLabel: NSTextField
    public let settings: EditorSettings
    /// The open Define / Other dialog, if any.
    public private(set) var openDialog: DefineDialog?
    /// Called when the window closes, before the commit starts.
    public var onClose: ((EditorWindowController) -> Void)?
    /// Called after File > Update committed. The editor already has the keyboard back, or left it
    /// to the app that the user switched to: do not take it here.
    public var onUpdated: ((EditorWindowController) -> Void)?
    /// Called when a commit fails. After a failed Close and Return the window is open again
    /// with the equation (#75).
    public var onCommitError: ((EditorWindowController, Error) -> Void)?
    /// False while an app other than the host's and ours is in front: a failed close then
    /// shows the editor without making it key (#195). nil: always may.
    public var mayTakeKeyboard: (() -> Bool)?
    /// The editor takes the keyboard back after a File > Update, directly after this. An editor
    /// that is a normal window (Fast Insert off) has the keyboard only while our app is the active
    /// one: the app makes it active here.
    public var willTakeKeyboardBack: (() -> Void)?
    /// The running commit, or the last queued one (tests and the app wait on it).
    public private(set) var commitTask: Task<Void, Never>? {
        didSet { if commitTask != nil { equationView.stopPasteWait() } }
    }
    private var commitGeneration = 0
    /// The ruler follows the equation area's scroll (`installPalettes`). Removed with the
    /// controller, not on close: a failed commit opens the same window again (#458).
    var scrollObserver: NSObjectProtocol?

    isolated deinit {
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
    }

    /// "Equation in <document>" when the host names a document, else "Equation" (#41).
    public static func title(document: String?) -> String {
        guard let d = document?.trimmingCharacters(in: .whitespaces), !d.isEmpty else { return windowTitle }
        return "\(windowTitle) in \(d)"
    }

    /// Fast insert (#144): the editor is a panel that takes the keyboard without making our
    /// app active, so the host app (Pages) stays in front and answers at once after the close.
    public let keepsHostInFront: Bool

    public init(host: EquationHost = StandaloneHost(), settings: EditorSettings,
                keepsHostInFront: Bool = false) {
        self.host = host
        self.settings = settings
        // A new equation starts from the preferences for new equations (a Define dialog change
        // with "Use for new equations" off was for the last equation only, #159).
        settings.reloadSaved()
        self.keepsHostInFront = keepsHostInFront
        let rect = NSRect(x: 0, y: 0, width: Self.defaultWidth, height: 260)
        let window: NSWindow
        if keepsHostInFront {
            window = EditorPanel(contentRect: rect,
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        } else {
            window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        }
        window.title = Self.title(document: host.documentName)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 320, height: 160)
        window.backgroundColor = .white
        // The equation area is white like MathType's, so the whole window stays light;
        // in Dark Mode the status label would be light gray on white (#20).
        window.appearance = NSAppearance(named: .aqua)

        let content = window.contentView!
        let h = Self.statusHeight
        let b = content.bounds
        equationView = EquationView(frame: NSRect(x: 0, y: 0, width: b.width, height: b.height - h))
        equationView.layoutEngine = settings.layout
        equationView.zoom = settings.zoom
        equationView.workspacePreferences = settings.workspacePreferences
        equationView.keys.setTable(settings.keyTable)
        equationView.fenceDefaults = settings.fenceDefaults
        equationView.showAll = settings.workspace.showAll
        equationView.showNesting = settings.workspace.showNesting
        equationScrollView = EquationScrollView(frame: NSRect(x: 0, y: h, width: b.width, height: b.height - h),
                                                equationView: equationView)
        equationScrollView.autoresizingMask = [.width, .height]
        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.frame = NSRect(x: 8, y: 3, width: b.width - 16, height: h - 6)
        statusLabel.autoresizingMask = [.width]
        statusLabel.setAccessibilityIdentifier("status")
        let separator = NSBox(frame: NSRect(x: 0, y: h - 1, width: b.width, height: 1))
        separator.boxType = .separator
        separator.autoresizingMask = [.width]
        content.addSubview(equationScrollView)
        content.addSubview(separator)
        content.addSubview(statusLabel)
        window.initialFirstResponder = equationView
        window.center()
        super.init(window: window)

        equationView.onChange = { [weak self] view in
            self?.updateStatus()
            self?.syncRulerOrigin()
            view.postAccessibilityChanges()
        }
        equationView.onShortcut = { [weak self] in self?.usage.shortcut() }
        equationView.onUndo = { [weak self] in self?.usage.undo() }
        equationView.onKey = { [weak self] in self?.speed.began(.key, event: $0) }
        equationView.onPointer = { [weak self] in self?.speed.began(.pointer, event: $0) }
        equationView.onWork = { [weak self] in self?.usage.worked($0, ms: $1) }
        speed.isDirty = { [weak self] in self?.equationView.waitsForDraw == true }
        speed.isVisible = { [weak self] in
            guard let window = self?.window else { return false }
            return window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        }
        equationView.onFenceDefaultsChange = { [weak self] in self?.settings.setFenceDefaults($0) }
        window.delegate = self
        connectHost()
        equationView.withDefinitions = { [weak self] in self?.withDefinitions($0) ?? $0 }
        equationView.onLook = { [weak self] in self?.applyLook($0) }
        equationView.onPasted = { [weak self] in self?.applyDefinitions(of: $0) }
        equationView.look = { [weak self] in self?.look ?? EquationLook() }
        equationView.onCopy = { [weak self] pdf, equation in
            guard let self else { return }
            let pasteboard = self.host.copyPasteboard
            // Cut and Copy Preferences (#222): a translation as text, else the equation object.
            if let text = self.settings.copyPreferences.text(for: equation, functions: self.settings.functionNames) {
                CopyAsText.write(text, to: pasteboard)
            } else {
                EquationClipboard.write(pdf, to: pasteboard)
            }
        }
        if let eq = host.load() {
            applyDefinitions(of: eq) // before the layout
            equationView.load(eq)
        }
        // Edit Color Menu > Set as default: a new equation types in that color (#234).
        if equationView.state.equation.root.items.isEmpty, let c = settings.defaultEquationColor { equationView.applyColor(c) }
        lookBefore = look
        settings.onChange = { [weak self] in
            guard let self else { return }
            defer { self.keepLookForUndo() }
            self.equationView.layoutEngine = self.settings.layout
            self.equationView.workspacePreferences = self.settings.workspacePreferences
            self.ruler?.units = self.settings.workspacePreferences.rulerUnits
            if self.paletteToolbar?.scale != self.toolbarScale { self.layoutChrome() }
            let keyTable = self.settings.keyTable
            self.equationView.keys.setTable(keyTable)
            self.paletteToolbar?.shortcuts = keyTable
            self.updateStatus()
        }
        updateStatus()
        installPalettes() // Palettes/PaletteInstall.swift: toolbar above the equation, picks to EditorCommand
        window.center()
        restorePosition()
        layoutChrome(isNew: true)
        tracksPosition = true
        bindMenuTargets()
        kept = withDefinitions(equationView.state.equation)
    }

    private func connectHost() {
        host.editorTakesKeyboardBack = { [weak self] in self?.takeKeyboardBack(if: $0) ?? false }
        equationView.pasteboard = host.copyPasteboard
    }

    /// The equation in the editor goes to `newHost` from now on (#613). Show the editor after this: `newHost` hears
    /// then that the editor gets the keyboard.
    public func changeHost(to newHost: EquationHost) {
        host.editorHasKeyboard(false)
        host.editorTakesKeyboardBack = nil
        host = newHost
        connectHost()
        kept = nil // not in the new place
    }

    // MARK: Window position (#430)

    /// The top-left corner of the last editor window, as `NSStringFromPoint`.
    static let positionKey = "MTREditorWindowTopLeft"
    /// The screens' visible frames (tests replace it).
    nonisolated(unsafe) static var visibleFrames: () -> [NSRect] = { NSScreen.screens.map(\.visibleFrame) }

    /// Opens where the last editor was (its top-left corner; the size follows the toolbar), if
    /// that place is on a screen now: its title bar must be reachable. Else it stays centered.
    func restorePosition() {
        guard let window, let s = settings.defaults.string(forKey: Self.positionKey) else { return }
        let topLeft = NSPointFromString(s)
        // The middle of the title bar, 10 pt below the top edge.
        let grip = NSPoint(x: topLeft.x + min(window.frame.width / 2, 100), y: topLeft.y - 10)
        guard Self.visibleFrames().contains(where: { $0.contains(grip) }) else { return }
        window.setFrameTopLeftPoint(topLeft)
    }

    /// `frame` with all of it on the screen that has the most of `place`: moved, and smaller only when the screen is (#636).
    static func onScreen(_ frame: NSRect, where place: NSRect) -> NSRect {
        guard let screen = screen(of: place) else { return frame }
        let w = min(frame.width, screen.width), h = min(frame.height, screen.height)
        let x = min(max(frame.minX, screen.minX), screen.maxX - w), top = max(min(frame.maxY, screen.maxY), screen.minY + h)
        return NSRect(x: x, y: top - h, width: w, height: h)
    }

    /// The visible frame that has the most of `place`, else the nearest one.
    static func screen(of place: NSRect) -> NSRect? {
        func area(_ s: NSRect) -> CGFloat { let r = s.intersection(place); return r.width * r.height }
        func distance(_ s: NSRect) -> CGFloat { hypot(s.midX - place.midX, s.midY - place.midY) }
        return visibleFrames().max { (area($0), -distance($0)) < (area($1), -distance($1)) }
    }

    /// The width that the window got from `layoutChrome`, and the one that the user gave it since then.
    var chromeWidth: CGFloat?
    var userWidth: CGFloat?

    /// Off while the window is placed at open: its own centering must not be kept.
    private var tracksPosition = false

    /// Keeps the window's top-left corner for the next open.
    func savePosition() {
        guard tracksPosition, let frame = window?.frame else { return }
        settings.defaults.set(NSStringFromPoint(NSPoint(x: frame.minX, y: frame.maxY)), forKey: Self.positionKey)
    }

    public func windowDidMove(_ notification: Notification) { savePosition() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shown and not closed yet (hidden during a native insert still counts). Tests show the
    /// window offscreen, where `window.isVisible` stays false (#86).
    public private(set) var isOpen = false

    /// The equation as it is in the document (with no document: on the clipboard). nil: not known, after a
    /// commit that failed.
    private var kept: Equation?

    /// The editor, open or parked, has an equation that is nowhere else: a quit of the app would lose it (#612).
    public var hasUnsavedEquation: Bool {
        guard isOpen, equationView.hasContent else { return false }
        return equationView.texEntry != nil || withDefinitions(equationView.state.equation) != kept
    }

    /// Out of the way, with its equation, not closed (#192): the next open shows it again.
    public private(set) var isParked = false

    /// Not on the screen while a native insert runs: Pages has the front, and the editor closes or comes back after it.
    private var isInNativeInsert = false

    /// There is an editor with its equation, and the next open shows it again: also a parked or minimized one, or one of
    /// a hidden app. Do not ask `window.isVisible` for that: it is false for each of them (#628).
    public var isThere: Bool { isOpen && !isInNativeInsert }

    /// The user can see it, or find it behind other windows.
    public var isShown: Bool {
        guard isThere, !isParked, let window else { return false }
        return !Presentation.presenter.isPutAway(window)
    }

    /// For a native insert. `showWindow` or a close ends it.
    public func hideForNativeInsert() {
        isInNativeInsert = true
        window?.orderOut(nil)
    }

    /// As for a parked editor: no dialog of the editor stays over Pages.
    public func windowWillMiniaturize(_ notification: Notification) { openDialog?.pressCancel() }

    /// Hides the window without a close or commit, so a Pages dialog behind it can be seen. An open dialog of the editor
    /// goes away as with Cancel: a Define panel would stay over Pages (#579).
    public func park() {
        openDialog?.pressCancel()
        isParked = true
        window?.orderOut(nil)
    }

    /// False for a close by `closeWithoutCommit`.
    private var commitsOnClose = true

    /// This window's feature use, as counts (#322): reported when it closes.
    public private(set) var usage = EditorUsage()
    /// How fast this window answers, while it is open.
    let speed = EditorSpeed()

    public override func showWindow(_ sender: Any?) { open { show($0) } }

    private func open(_ show: (NSWindow) -> Void) {
        if !isOpen { usage = EditorUsage() } // a new open, not a parked editor coming back
        isOpen = true
        isParked = false
        isInNativeInsert = false
        commitsOnClose = true
        speed.usage = usage
        speed.start()
        if let window { show(window) }
        window?.makeFirstResponder(equationView)
        bindMenuTargets()
    }

    /// The host first: the keys can come in as soon as the window has the keyboard, and before we hear
    /// of it (`windowDidBecomeKey`).
    private func show(_ window: NSWindow) {
        host.editorAsksForKeyboard()
        Presentation.presenter.show(window)
        if window.isKeyWindow { host.editorHasKeyboard(true) } // it was key already: nobody tells us
    }

    // MARK: Menu targets

    /// Actions the equation view does. The controller passes them on (see `route`).
    static let viewActions: Set<Selector> = [
        #selector(EquationView.setStyleFromMenu(_:)), #selector(EquationView.setSizeFromMenu(_:)),
        #selector(EquationView.makeSmaller(_:)), #selector(EquationView.makeLarger(_:)),
        #selector(EquationView.resetSmallerLarger(_:)),
        #selector(EquationView.undo(_:)), #selector(EquationView.redo(_:)), #selector(EquationView.copy(_:)),
        #selector(EquationView.cut(_:)), #selector(EquationView.paste(_:)), #selector(EquationView.selectAll(_:)),
        // Format: Align and Matrix (M4).
        #selector(EquationView.alignLeft(_:)), #selector(EquationView.alignCenter(_:)),
        #selector(EquationView.alignRight(_:)), #selector(EquationView.alignAtEquals(_:)),
        #selector(EquationView.alignAtDecimal(_:)), #selector(EquationView.alignAtTop(_:)),
        #selector(EquationView.alignAtCenter(_:)), #selector(EquationView.alignAtBottom(_:)),
        #selector(EquationView.addRowAbove(_:)),
        #selector(EquationView.setColorFromMenu(_:)), #selector(EquationView.otherColor(_:)),
        #selector(EquationView.lineSpacing(_:)), #selector(EquationView.fenceAlignment(_:)),
        #selector(EquationView.toggleInlineEquation(_:)), #selector(EquationView.resetNudge(_:)),
        #selector(EquationView.addRowBelow(_:)), #selector(EquationView.addColumnLeft(_:)),
        #selector(EquationView.addColumnRight(_:)), #selector(EquationView.deleteRow(_:)),
        #selector(EquationView.deleteColumn(_:)), #selector(EquationView.changeMatrix(_:)),
    ]

    /// The view actions that a text field in a dialog or in a panel of macOS does too.
    static let editActions: Set<Selector> = [
        #selector(EquationView.undo(_:)), #selector(EquationView.redo(_:)), #selector(EquationView.cut(_:)),
        #selector(EquationView.copy(_:)), #selector(EquationView.paste(_:)), #selector(EquationView.selectAll(_:)),
    ]

    /// Actions the controller does itself.
    static let ownActions: Set<Selector> = CopyAsText.actions.union([
        #selector(updateHost(_:)), #selector(otherStyle(_:)), #selector(otherSize(_:)),
        #selector(defineStyles(_:)), #selector(defineSizes(_:)), #selector(defineSpacing(_:)),
        #selector(setZoomFromMenu(_:)), #selector(otherZoom(_:)),
        #selector(toggleToolbarPart(_:)), #selector(toggleToolbar(_:)), #selector(toggleRuler(_:)),
        #selector(toggleShowAll(_:)), #selector(toggleShowNesting(_:)),
        #selector(loadFactoryPreferences(_:)), #selector(loadPreferencesForNewEquations(_:)),
        #selector(savePreferencesForNewEquations(_:)),
        #selector(loadPreferencesFromFile(_:)), #selector(savePreferencesToFile(_:)), #selector(loadRecentPreferences(_:)),
        #selector(cutCopyPreferences(_:)), #selector(functionsRecognized(_:)), #selector(workspacePreferences(_:)),
        #selector(editColorMenu(_:)), #selector(customizeKeyboard(_:)),
    ])

    /// Points the main menu's editor items (Style, Size, Format, Edit, File > Update) at this
    /// controller. Items that already have a target are left alone.
    ///
    /// With no target, AppKit looks for one from the key window (then the main window). When the
    /// editor opens while another app or a system dialog is in front, it is neither, so these
    /// items were gray with no check mark until a click in the equation made it key (#57, #63).
    func bindMenuTargets(in menu: NSMenu? = NSApp?.mainMenu) {
        let actions = Self.viewActions.union(Self.ownActions)
        for item in Self.menuItems(menu) where item.target == nil {
            if let a = item.action, actions.contains(a) { item.target = self }
        }
    }

    /// Back to the responder chain when the window closes.
    func unbindMenuTargets(in menu: NSMenu? = NSApp?.mainMenu) {
        for item in Self.menuItems(menu) where item.target === self { item.target = nil }
    }

    /// The items of each top-level menu and of their submenus (Format > Matrix), depth first.
    static func menuItems(_ menu: NSMenu?) -> [NSMenuItem] {
        func walk(_ m: NSMenu) -> [NSMenuItem] { m.items.flatMap { [$0] + ($0.submenu.map(walk) ?? []) } }
        return (menu?.items ?? []).flatMap { $0.submenu.map(walk) ?? [] }
    }

    /// Who does a view action: what the responder chain finds (a text field in an open dialog
    /// keeps Cmd+C and Cmd+Z), else the equation view when no window of ours is key. While a
    /// modal dialog is up, only its own responder chain, never the equation (#265); nil: none. The Colors panel works
    /// while a dialog is up: with the keyboard, it is the one.
    ///
    /// The Save and Open panels show a view of another process, which answers no action itself: AppKit gets the
    /// target for it from `supplementalTarget`, and so do we (#600).
    private func routeTarget(_ action: Selector, from sender: Any?) -> AnyObject? {
        if let modal = modalWindow() {
            let window = keyWindow().flatMap { $0.worksWhenModal ? $0 : nil } ?? modal
            var r: NSResponder? = window.firstResponder
            while let responder = r {
                if responder.responds(to: action) { return responder }
                if Self.editActions.contains(action),
                   let target = responder.supplementalTarget(forAction: action, sender: sender) { return target as AnyObject }
                r = responder.nextResponder
            }
            return window.responds(to: action) ? window : nil
        }
        if let t = NSApp?.target(forAction: action, to: nil, from: sender) as AnyObject?, t !== self { return t }
        return equationView
    }

    private func route(_ action: Selector, _ sender: Any?) {
        speed.menuCommand()
        guard let target = routeTarget(action, from: sender) else { NSSound.beep(); return }
        // In a modal session the app does not send to the dialog's field editor (tested): ask it.
        if modalWindow() != nil {
            if let r = target as? NSResponder {
                if !r.tryToPerform(action, with: sender) { NSSound.beep() }
            } else {
                _ = target.perform(action, with: sender) // the target for a view of another process is no responder
            }
            return
        }
        NSApp?.sendAction(action, to: target, from: sender)
    }

    /// The main menu's items have this controller as their target (#57). AppKit turns such items
    /// off while a modal dialog runs unless the target works when modal, so Cmd+A, Cmd+C… did
    /// not reach a dialog's text field (#265). `validateMenuItem` keeps every item that the
    /// dialog cannot take off.
    @objc public var worksWhenModal: Bool { true }

    private func validateRouted(_ item: NSMenuItem, action: Selector) -> Bool {
        // A text field writes the name of its last step into the item, such as Undo Paste, and nobody takes it away (#601).
        if action == #selector(undo(_:)) { item.title = MainMenu.undoTitle }
        if action == #selector(redo(_:)) { item.title = MainMenu.redoTitle }
        guard let t = routeTarget(action, from: item) else { return false }
        // By the method and not by the protocol: the target for a view of another process does not declare it.
        return t.validateMenuItem?(item) ?? t.validateUserInterfaceItem?(item) ?? true
    }

    @objc public func setStyleFromMenu(_ sender: NSMenuItem) { route(#selector(EquationView.setStyleFromMenu(_:)), sender) }
    @objc public func setSizeFromMenu(_ sender: NSMenuItem) { route(#selector(EquationView.setSizeFromMenu(_:)), sender) }
    @objc public func makeSmaller(_ sender: Any?) { route(#selector(EquationView.makeSmaller(_:)), sender) }
    @objc public func makeLarger(_ sender: Any?) { route(#selector(EquationView.makeLarger(_:)), sender) }
    @objc public func resetSmallerLarger(_ sender: Any?) { route(#selector(EquationView.resetSmallerLarger(_:)), sender) }
    @objc public func undo(_ sender: Any?) { route(#selector(EquationView.undo(_:)), sender) }
    @objc public func redo(_ sender: Any?) { route(#selector(EquationView.redo(_:)), sender) }
    @objc public func copy(_ sender: Any?) { route(#selector(EquationView.copy(_:)), sender) }
    @objc public func cut(_ sender: Any?) { route(#selector(EquationView.cut(_:)), sender) }
    @objc public func paste(_ sender: Any?) { route(#selector(EquationView.paste(_:)), sender) }
    @objc public override func selectAll(_ sender: Any?) { route(#selector(EquationView.selectAll(_:)), sender) }
    @objc public func alignLeft(_ sender: Any?) { route(#selector(EquationView.alignLeft(_:)), sender) }
    @objc public func alignCenter(_ sender: Any?) { route(#selector(EquationView.alignCenter(_:)), sender) }
    @objc public func alignRight(_ sender: Any?) { route(#selector(EquationView.alignRight(_:)), sender) }
    @objc public func lineSpacing(_ sender: Any?) { route(#selector(EquationView.lineSpacing(_:)), sender) }
    @objc public func fenceAlignment(_ sender: Any?) { route(#selector(EquationView.fenceAlignment(_:)), sender) }
    @objc public func toggleInlineEquation(_ sender: Any?) { route(#selector(EquationView.toggleInlineEquation(_:)), sender) }
    @objc public func resetNudge(_ sender: Any?) { route(#selector(EquationView.resetNudge(_:)), sender) }
    @objc public func setColorFromMenu(_ sender: NSMenuItem) { route(#selector(EquationView.setColorFromMenu(_:)), sender) }
    @objc public func otherColor(_ sender: Any?) { route(#selector(EquationView.otherColor(_:)), sender) }
    @objc public func alignAtEquals(_ sender: Any?) { route(#selector(EquationView.alignAtEquals(_:)), sender) }
    @objc public func alignAtDecimal(_ sender: Any?) { route(#selector(EquationView.alignAtDecimal(_:)), sender) }
    @objc public func alignAtTop(_ sender: Any?) { route(#selector(EquationView.alignAtTop(_:)), sender) }
    @objc public func alignAtCenter(_ sender: Any?) { route(#selector(EquationView.alignAtCenter(_:)), sender) }
    @objc public func alignAtBottom(_ sender: Any?) { route(#selector(EquationView.alignAtBottom(_:)), sender) }
    @objc public func addRowAbove(_ sender: Any?) { route(#selector(EquationView.addRowAbove(_:)), sender) }
    @objc public func addRowBelow(_ sender: Any?) { route(#selector(EquationView.addRowBelow(_:)), sender) }
    @objc public func addColumnLeft(_ sender: Any?) { route(#selector(EquationView.addColumnLeft(_:)), sender) }
    @objc public func addColumnRight(_ sender: Any?) { route(#selector(EquationView.addColumnRight(_:)), sender) }
    @objc public func deleteRow(_ sender: Any?) { route(#selector(EquationView.deleteRow(_:)), sender) }
    @objc public func deleteColumn(_ sender: Any?) { route(#selector(EquationView.deleteColumn(_:)), sender) }
    @objc public func changeMatrix(_ sender: Any?) { route(#selector(EquationView.changeMatrix(_:)), sender) }

    /// Sets the title for the document the editor was opened from (nil: "Equation").
    public func setDocumentName(_ name: String?) {
        window?.title = Self.title(document: name)
    }

    /// The status bar text for the current state.
    public var statusText: String {
        StatusText.make(state: equationView.state, zoom: equationView.zoom, sizes: settings.sizes,
                        pendingPrefix: equationView.texEntryInOneLine.map { "TeX: \($0)" } ?? equationView.keys.pendingPrefixDescription, functions: settings.functionNames,
                        colorNames: settings.menuColors)
    }

    /// What the user has to do in the host's app before the close (#480). It is in the status bar in
    /// place of the status text, until the user goes to another app.
    public var hint: String? {
        didSet { updateStatus() }
    }

    /// The window with the keyboard, and the dialog or panel that runs modally (tests replace them).
    var keyWindow: @MainActor () -> NSWindow? = { NSApp?.keyWindow }
    var modalWindow: @MainActor () -> NSWindow? = { NSApp?.modalWindow }

    /// A window of ours is key (tests replace it).
    var weHaveTheKeyboard: @MainActor () -> Bool = { NSApp?.keyWindow != nil }
    private(set) var afterResign: Task<Void, Never>?

    /// The keyboard goes to a dialog of ours or to another app: that is known only after the resign.
    private func dropTheHintIfTheUserLeft() {
        guard hint != nil else { return }
        afterResign = Task { [weak self] in
            if self?.weHaveTheKeyboard() == false { self?.hint = nil }
        }
    }

    /// The status text, with the Color swatch (■) drawn in the color (#164).
    func updateStatus() {
        let hint = equationView.texNote.map { "\($0) TeX: \(equationView.texEntryInOneLine ?? "")" } ?? equationView.pasteNote?.text ?? hint
        statusLabel.toolTip = hint
        // A TeX entry or the first key of a shortcut shows only in the status text.
        if let hint, equationView.texNote != nil
            || equationView.texEntry == nil && equationView.keys.pendingPrefixDescription == nil {
            statusLabel.attributedStringValue = NSAttributedString(string: hint, attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium),
                .foregroundColor: NSColor.labelColor,
            ])
            return
        }
        let text = statusText
        let s = NSMutableAttributedString(string: text, attributes: [
            .font: statusLabel.font ?? .systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        if let r = text.range(of: StatusText.swatch, options: .backwards) {
            let colors = equationView.state.currentColors
            let c = colors.count == 1 ? colors.first! ?? .black : .black
            s.addAttribute(.foregroundColor, value: NSColor(cgColor: Renderer.cgColor(c)) ?? .black,
                           range: NSRange(r, in: text))
        }
        statusLabel.attributedStringValue = s
    }

    // MARK: View > Zoom

    /// Sets the equation zoom (1 = 100%), keeps it in user defaults and shows it (#84).
    public func setZoom(_ zoom: CGFloat) {
        settings.setZoom(zoom)
        equationView.zoom = settings.zoom
        ruler?.zoom = settings.zoom
        syncRulerOrigin()
        updateStatus()
    }

    /// View > Zoom > 100%, 200%, 400%, 800% (the item tag is the percent).
    @objc public func setZoomFromMenu(_ sender: NSMenuItem) {
        setZoom(CGFloat(sender.tag) / 100)
        FeatureUse.prefsChanged(.zoom)
    }

    /// View > Zoom > Other…
    @objc public func otherZoom(_ sender: Any?) {
        let d = OtherZoomDialog(settings: settings, initial: equationView.zoom)
        d.onChoose = { [weak self] in self?.setZoom($0) }
        present(d)
    }

    // MARK: View > toolbar parts and ruler (#159)

    /// View > Symbol Palettes … Small Tabbed Bar (the item tag is the index in `ToolbarPart.allCases`).
    @objc public func toggleToolbarPart(_ sender: NSMenuItem) {
        guard ToolbarPart.allCases.indices.contains(sender.tag) else { return }
        let part = ToolbarPart.allCases[sender.tag]
        var w = settings.workspace
        if w.parts.contains(part) { w.parts.remove(part) } else { w.parts.insert(part) }
        setWorkspace(w)
        FeatureUse.prefsChanged(.toolbarPart, value: w.parts.contains(part))
    }

    /// View > Toolbar: the whole toolbar.
    @objc public func toggleToolbar(_ sender: Any?) {
        var w = settings.workspace
        w.toolbar.toggle()
        setWorkspace(w)
        FeatureUse.prefsChanged(.toolbar, value: w.toolbar)
    }

    /// View > Ruler.
    @objc public func toggleRuler(_ sender: Any?) {
        var w = settings.workspace
        w.ruler.toggle()
        setWorkspace(w)
        FeatureUse.prefsChanged(.ruler, value: w.ruler)
    }

    /// View > Show All (Shift+Cmd+Y): MathType spaces in gray, in the editor only (#220).
    @objc public func toggleShowAll(_ sender: Any?) {
        var w = settings.workspace
        w.showAll.toggle()
        setWorkspace(w)
        FeatureUse.prefsChanged(.showAll, value: w.showAll)
    }

    /// View > Show Nesting (Shift+Cmd+N): gray, recessed slot backgrounds, in the editor only (#220).
    @objc public func toggleShowNesting(_ sender: Any?) {
        var w = settings.workspace
        w.showNesting.toggle()
        setWorkspace(w)
        FeatureUse.prefsChanged(.showNesting, value: w.showNesting)
    }

    /// Shows the toolbar parts, the ruler and the Show modes of `workspace` and keeps it for the
    /// next window.
    public func setWorkspace(_ workspace: EditorSettings.Workspace) {
        settings.setWorkspace(workspace)
        equationView.showAll = workspace.showAll
        equationView.showNesting = workspace.showNesting
        layoutChrome()
    }

    // MARK: Preferences > Equation Preferences (#159)

    /// Load from Default Settings…: the factory styles, sizes and spacing for this equation,
    /// after a confirm.
    @objc public func loadFactoryPreferences(_ sender: Any?) {
        let alert = AppAlert.editorDialog()
        alert.messageText = "Load the default settings?"
        alert.informativeText = "This equation gets the factory styles, sizes and spacing. "
            + "The preferences for new equations do not change."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        guard Presentation.presenter.runModal(alert) == .alertFirstButtonReturn else { return }
        settings.loadFactory()
    }

    /// Load from Preferences for New Equations.
    @objc public func loadPreferencesForNewEquations(_ sender: Any?) { settings.reloadSaved() }

    /// Save to Preferences for New Equations.
    @objc public func savePreferencesForNewEquations(_ sender: Any?) { settings.saveForNewEquations() }

    /// Asks where to save a preferences file (nil: cancelled). Tests replace it.
    public var savePreferencesPrompt: () -> URL? = { EditorWindowController.askWhereToSavePreferences(with: NSSavePanel()) }

    /// The file type makes the panel add the extension to a name without it, before it asks to replace a file (#594).
    static func askWhereToSavePreferences(with panel: some SavePanel) -> URL? {
        panel.nameFieldStringValue = "Equation Preferences." + EditorSettings.preferencesFileExtension
        panel.allowedContentTypes = [UTType(filenameExtension: EditorSettings.preferencesFileExtension)].compactMap { $0 }
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Asks for a preferences file to load (nil: cancelled). Tests replace it. It takes each file, with no file type:
    /// version 0.2.1 could save one with no extension (#594).
    public var openPreferencesPrompt: () -> URL? = {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Equation Preferences > Save to File… (MN7): this equation's styles, sizes and spacing (#222).
    @objc public func savePreferencesToFile(_ sender: Any?) {
        guard let url = savePreferencesPrompt() else { return }
        do {
            try settings.preferencesFileData().write(to: url, options: .atomic)
            settings.noteRecentPreferenceFile(url)
        } catch { showError("The preferences file could not be saved.") }
    }

    /// Equation Preferences > Load from File… (MN7): the file's styles, sizes and spacing for this
    /// equation and for new equations (MathType 7: only Shift with a recent file limits it to this
    /// equation) (#222).
    @objc public func loadPreferencesFromFile(_ sender: Any?) {
        guard let url = openPreferencesPrompt() else { return }
        loadPreferences(from: url, forNewEquations: true)
    }

    /// Preferences > a recent preference file: loads it; with Shift, for this equation only (MN7).
    @objc public func loadRecentPreferences(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        let shift = NSApp?.currentEvent?.modifierFlags.contains(.shift) == true
        loadPreferences(from: URL(fileURLWithPath: path), forNewEquations: !shift)
    }

    private func loadPreferences(from url: URL, forNewEquations: Bool) {
        let data: Data
        do { data = try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile {
            settings.forgetRecentPreferenceFile(url)
            showError("The file “\(url.lastPathComponent)” is not there.",
                      "It was moved, renamed or deleted. It is not in the Preferences menu any more.")
            return
        } catch {
            // It stays in the list: the user can give the permission back (#578).
            showError("The file “\(url.lastPathComponent)” cannot be opened.",
                      (error as NSError).localizedFailureReason ?? error.localizedDescription)
            return
        }
        guard (try? settings.loadPreferencesFile(data, forNewEquations: forNewEquations)) != nil else {
            showError("This file is not an equation preferences file.")
            return
        }
        settings.noteRecentPreferenceFile(url)
    }

    private func showError(_ text: String, _ more: String = "") {
        let alert = AppAlert.editorDialog()
        alert.messageText = text
        alert.informativeText = more
        alert.addButton(withTitle: "OK")
        _ = Presentation.presenter.runModal(alert)
    }

    /// Preferences > Customize Keyboard… (#234).
    @objc public func customizeKeyboard(_ sender: Any?) { present(CustomizeKeyboardDialog(settings: settings)) }

    /// Format > Color > Edit Color Menu… (#234).
    @objc public func editColorMenu(_ sender: Any?) { present(EditColorMenuDialog(settings: settings)) }

    @objc public func functionsRecognized(_ sender: Any?) { present(FunctionsRecognizedDialog(settings: settings)) }
    @objc public func cutCopyPreferences(_ sender: Any?) { present(CutCopyPreferencesDialog(settings: settings)) }
    @objc public func workspacePreferences(_ sender: Any?) { present(WorkspacePreferencesDialog(settings: settings)) }

    // MARK: Define and Other dialogs

    private func present(_ dialog: DefineDialog) {
        speed.panelOpens()
        openDialog = dialog
        dialogsOpened += 1
        // OK or Apply in a preference dialog (#322): only which one, never what it holds.
        if let key = Self.prefsKey(of: dialog) { dialog.onApplied = { FeatureUse.prefsChanged(key) } }
        dialog.onClose = { [weak self, weak dialog] in
            guard let self else { return }
            if self.openDialog === dialog { self.openDialog = nil }
            self.window?.makeFirstResponder(self.equationView)
            self.updateStatus()
        }
        // The editor's top above the equation area: the title bar and the toolbar (#451).
        let toolbar = window.map { w in w.frame.height - (equationScrollView.frame.maxY) } ?? 0
        dialog.show(on: window, toolbarHeight: max(toolbar, 0))
    }

    @objc public func defineStyles(_ sender: Any?) { present(DefineStylesDialog(settings: settings)) }
    @objc public func defineSizes(_ sender: Any?) { present(DefineSizesDialog(settings: settings)) }
    @objc public func defineSpacing(_ sender: Any?) { present(DefineSpacingDialog(settings: settings)) }

    @objc public func otherStyle(_ sender: Any?) {
        guard equationView.completeTeXEntry() else { return }
        var initial: FontChoice?
        if case .other(let f)? = equationView.currentStyleChoice { initial = f }
        let d = OtherStyleDialog(settings: settings, initial: initial)
        d.onChoose = { [weak self] in self?.equationView.applyStyle(.other($0)) }
        present(d)
    }

    @objc public func otherSize(_ sender: Any?) {
        guard equationView.completeTeXEntry() else { return }
        var initial = settings.sizes.fullPoints
        if case .other(let p)? = equationView.currentSizeChoice { initial = p }
        let d = OtherSizeDialog(settings: settings, initial: initial)
        d.onChoose = { [weak self] in self?.equationView.applySize(.other($0)) }
        present(d)
    }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // A modal dialog is up: only the actions its fields take (Edit menu), nothing for the equation.
        if modalWindow() != nil {
            guard let a = item.action, Self.viewActions.contains(a) else { return false }
            return validateRouted(item, action: a)
        }
        if item.action == #selector(updateHost(_:)) {
            return openDialog == nil && commitTask == nil && equationView.hasContent
        }
        if let a = item.action, Self.viewActions.contains(a) { return validateRouted(item, action: a) }
        if let a = item.action, CopyAsText.actions.contains(a) {
            return openDialog == nil && equationView.hasContent
        }
        switch item.action {
        case #selector(otherStyle(_:)):
            if case .other? = equationView.currentStyleChoice { item.state = .on } else { item.state = .off }
        case #selector(otherSize(_:)):
            if case .other? = equationView.currentSizeChoice { item.state = .on } else { item.state = .off }
        case #selector(setZoomFromMenu(_:)):
            item.state = item.tag == zoomPercent ? .on : .off
        case #selector(otherZoom(_:)):
            item.state = MainMenu.zoomLevels.contains { $0.percent == zoomPercent } ? .off : .on
        case #selector(toggleToolbarPart(_:)):
            let part = ToolbarPart.allCases.indices.contains(item.tag) ? ToolbarPart.allCases[item.tag] : nil
            item.state = part.map(settings.workspace.parts.contains) == true ? .on : .off
            return openDialog == nil && settings.workspace.toolbar
        case #selector(toggleToolbar(_:)):
            item.state = settings.workspace.toolbar ? .on : .off
        case #selector(toggleRuler(_:)):
            item.state = settings.workspace.ruler ? .on : .off
        case #selector(toggleShowAll(_:)):
            item.state = settings.workspace.showAll ? .on : .off
        case #selector(toggleShowNesting(_:)):
            item.state = settings.workspace.showNesting ? .on : .off
        default: break
        }
        return openDialog == nil
    }

    /// The zoom in whole percent, as the status bar shows it.
    var zoomPercent: Int { Int((equationView.zoom * 100).rounded()) }

    /// Makes the picture of an equation; tests make it fail (#308).
    var makePDF: (Equation, LinearLayout) throws -> EquationPDF = { try PDFWriter.make($0, layout: $1) }

    /// The current equation's picture: none for an empty equation, or it could not be made.
    public enum Picture {
        case empty
        case made(EquationPDF)
        /// Not an empty equation: nothing may be removed for it (#308).
        case failed
    }

    /// The equation with its own style, size and spacing definitions (#429, #436) and function names (#526), for the
    /// picture and for Edit > Copy and Cut (#437).
    func withDefinitions(_ equation: Equation) -> Equation {
        var eq = equation
        eq.styles = settings.equationStyles
        eq.sizes = settings.equationSizes
        eq.spacing = settings.equationSpacing
        eq.functions = eq.recognizedNames(from: settings.functionNames)
        return eq
    }

    /// The definitions that `equation` brings, for this equation only (#429, #436, #526).
    private func applyDefinitions(of equation: Equation) {
        applyLook(EquationLook(equation, names: settings.functionNamesForNewEquations))
    }

    private var look: EquationLook {
        EquationLook(styles: settings.equationStyles, sizes: settings.equationSizes, spacing: settings.equationSpacing,
                     functionNames: settings.functionNames)
    }

    /// The look after the last change of the settings. Nil while the look follows the equation: at an Undo, a paste or an
    /// open, which are no steps of their own.
    private var lookBefore: EquationLook?

    /// The user changed the styles, sizes, spacing or names of this equation, in a dialog or with a file: Undo takes that
    /// back, and not what new equations get (#637).
    private func keepLookForUndo() {
        guard let old = lookBefore else { return }
        let new = look
        guard new != old else { return }
        lookBefore = new
        equationView.lookChanged(from: old, to: new, in: openDialog == nil ? nil : dialogsOpened)
    }

    /// Counts the dialogs: the changes of one are one step.
    private var dialogsOpened = 0

    private func applyLook(_ look: EquationLook) {
        guard look != EquationLook() else { return }
        let keeps = lookBefore != nil
        lookBefore = nil
        defer { if keeps { lookBefore = self.look } }
        if let own = look.styles { settings.applyEquationStyles(own) }
        settings.applyEquationSizes(look.sizes, spacing: look.spacing)
        if let names = look.functionNames { settings.applyFunctionNames(names) }
        equationView.layoutEngine = settings.layout
    }

    public func currentPicture() -> Picture {
        let eq = withDefinitions(equationView.state.equation)
        guard !eq.root.items.isEmpty else { return .empty }
        guard let pdf = try? makePDF(eq, equationView.layoutEngine) else { return .failed }
        return .made(pdf)
    }

    /// File > Update: commit and keep editing.
    @objc public func updateHost(_ sender: Any?) {
        let asked = CommitAsked()
        guard commitTask == nil else { NSSound.beep(); return }
        guard equationView.completeTeXEntry() else { return }
        let pdf: EquationPDF
        switch asked.picture(currentPicture) {
        case .empty: NSSound.beep(); return
        case .failed: onCommitError?(self, PictureNotMade()); return
        case .made(let p): pdf = p
        }
        host.willCommit(closing: false)
        giveKeyboardToHost() // after willCommit: the host holds the user's keys from there on
        startCommit(pdf, asked: asked, reopenOnError: false) { c in
            // A close while the commit ran: the window stays closed.
            if c.isOpen { c.onUpdated?(c) }
        }
    }

    /// Fast insert: the host's app had the keyboard for an Update, so the user could change
    /// its selection.
    public private(set) var gaveKeyboardToHost = false

    /// The host's app has the keyboard for a File > Update.
    private var hostHasKeyboard = false

    /// Fast Insert off: the commit makes Pages the active app, nothing to do here.
    ///
    /// Fast insert: the open panel has the keyboard, although Pages is the active app, and Pages
    /// takes the commit's keys only while it has the keyboard itself. On a close the panel goes
    /// away and Pages gets it. For an Update the panel goes off the screen and comes back at
    /// once, not key; a click does not make it key until `takeKeyboardBack`.
    ///
    /// A host with no app of its own never asks for the keyboard: the editor keeps it.
    private func giveKeyboardToHost() {
        guard host.editorTakesKeyboardBack != nil else { return }
        hostHasKeyboard = true
        guard let panel = window as? EditorPanel else { return }
        gaveKeyboardToHost = true
        releaseKeyboard(of: panel)
    }

    /// The panel stays on the screen, not key and not able to be key.
    private func releaseKeyboard(of panel: EditorPanel) {
        panel.givesKeyboardAway = true
        paletteToolbar?.closePopup()
        Presentation.presenter.releaseKeyboard(of: panel)
    }

    /// The Update's commit is over: the open editor takes the keyboard again, if no other app is
    /// in front. True when the held keys are for the editor.
    private func takeKeyboardBack(if hostHasFront: () -> Bool) -> Bool {
        guard hostHasKeyboard, let window else { return false }
        updateIsOver()
        guard isOpen, !isParked else { return false }
        // The live answer last, directly before the take. An editor that the user has put away stays away.
        guard mayTakeKeyboard?() != false, isShown, hostHasFront() else { return true }
        willTakeKeyboardBack?()
        show(window)
        return true
    }

    /// Fast insert: another app came to the front in the same moment as the panel took the
    /// keyboard. The panel does not lose it by itself then: it gives it to that app. A click in the
    /// panel takes it again.
    public func giveKeyboardUp() {
        guard isOpen, !isParked, !hostHasKeyboard, let panel = window as? EditorPanel else { return }
        releaseKeyboard(of: panel)
        panel.givesKeyboardAway = false
    }

    private func updateIsOver() {
        hostHasKeyboard = false
        (window as? EditorPanel)?.givesKeyboardAway = false
    }

    /// Closes the window with no commit and no removal: the equation went into the document
    /// another way (a native Pages equation).
    public func closeWithoutCommit() {
        commitsOnClose = false
        window?.performClose(nil)
    }

    /// An empty equation on close: the host takes out its picture, after a running commit.
    private func startRemove() {
        let host = host
        let previous = commitTask
        commitGeneration += 1
        let generation = commitGeneration
        commitTask = Task { @MainActor [weak self] in
            await previous?.value
            // Its own trace, begun when it runs (after a queued commit, #74, #311).
            let flow = Flow.begin(.remove)
            flow.set(.fastInsert, .bool(self?.keepsHostInFront == true))
            do {
                try await Flow.$current.withValue(flow) { try await host.removeEquation() }
                flow.end()
            } catch {
                flow.end(error: error)
                if let self {
                    failedFlow = flow
                    onCommitError?(self, error)
                }
            }
            if let self, self.commitGeneration == generation { self.commitTask = nil }
        }
    }

    /// The picture could not be made on close (#308): nothing goes to the host, and the
    /// editor comes back with the equation, after any running commit, as for a failed commit.
    private func startPictureNotMade() {
        let previous = commitTask
        commitGeneration += 1
        let generation = commitGeneration
        commitTask = Task { @MainActor [weak self] in
            await previous?.value
            let flow = Flow.begin(.commit)
            flow.end(error: PictureNotMade())
            guard let self else { return }
            self.failedFlow = flow
            if self.commitGeneration == generation { self.commitTask = nil }
            self.reopen()
            self.onCommitError?(self, PictureNotMade())
        }
    }

    /// Shows the editor again after a failed close. Another app in front (the user switched):
    /// without taking the keyboard from that app (#195).
    private func reopen() {
        if mayTakeKeyboard?() == false { open { $0.orderFront(nil) } } else { showWindow(nil) }
    }

    /// The trace of the last commit or removal that failed, for the alert's reference (#321).
    public private(set) var failedFlow: Span?

    /// Runs `work` as the running commit, after any before it: Cmd+E's edit-again, File >
    /// Update and a close wait for it (the native Pages insert, #243).
    public func runAsCommit(_ work: @escaping @MainActor () async throws -> Void) async throws {
        openDialog?.pressCancel() // the editor hides for the insert: no panel stays over Pages (#579)
        let previous = commitTask
        commitGeneration += 1
        let generation = commitGeneration
        var failure: Error?
        let task = Task { @MainActor in
            await previous?.value
            do { try await work() } catch { failure = error }
            self.kept = failure == nil ? self.withDefinitions(self.equationView.state.equation) : nil
        }
        commitTask = task
        await task.value
        if commitGeneration == generation { commitTask = nil }
        if let failure { throw failure }
    }

    /// Commits are serialized: one waits for the one before it (#74). A close during File >
    /// Update then commits after it, against the picture that Update put in, and each commit
    /// takes and restores the user's clipboard on its own.
    ///
    /// `reopenOnError` (Close and Return): if the commit fails, the window comes back with the
    /// equation before `onCommitError`, so nothing is lost (#75).
    private func startCommit(_ pdf: EquationPDF, asked: CommitAsked, reopenOnError: Bool,
                             then done: @escaping @MainActor (EditorWindowController) -> Void) {
        let host = host
        let equation = withDefinitions(equationView.state.equation)
        let itemCount = equation.root.items.count
        let fastInsert = keepsHostInFront
        let previous = commitTask
        commitGeneration += 1
        let generation = commitGeneration
        commitTask = Task { @MainActor [weak self] in
            await previous?.value
            // Its own trace, begun when it runs: a commit queued behind another (#74) is not
            // part of that one's trace (#311).
            let flow = Flow.begin(.commit)
            // What kind of commit and how big the equation is (a class, never its content).
            flow.set(.commitKind, .token(reopenOnError ? CommitKind.close : .update))
            flow.set(.equationSize, .token(SizeClass(itemCount)))
            flow.set(.fastInsert, .bool(fastInsert))
            asked.report(to: flow)
            var failure: Error?
            do {
                try await Flow.$current.withValue(flow) { try await host.commit(pdf) }
            } catch {
                failure = error
            }
            flow.end(error: failure)
            guard let self else { return }
            if self.host === host { self.kept = failure == nil ? equation : nil }
            // Another app in front: the host did not ask for the keyboard back. A click takes it.
            self.updateIsOver()
            // Over before the callbacks: the app's alert must not keep the commit busy (#99).
            // A later commit may be queued: leave its task in place.
            if self.commitGeneration == generation { self.commitTask = nil }
            if let failure {
                self.failedFlow = flow
                if reopenOnError { self.reopen() }
                self.onCommitError?(self, failure)
            } else {
                done(self)
            }
        }
    }

    // MARK: NSWindowDelegate

    public func windowDidResignKey(_ notification: Notification) {
        host.editorHasKeyboard(false)
        dropTheHintIfTheUserLeft()
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        speed.keyboardCame()
        host.editorHasKeyboard(true)
        // File > Close and Return carries the host's name ("Close and Return to Pages").
        for top in NSApp?.mainMenu?.items ?? [] {
            for item in top.submenu?.items ?? [] where item.action == #selector(NSWindow.performClose(_:)) {
                item.title = host.returnTitle
            }
        }
    }

    /// An open TeX entry goes into the equation; if it cannot, the editor stays open with it (#499).
    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        !commitsOnClose || equationView.completeTeXEntry()
    }

    public func windowWillClose(_ notification: Notification) {
        let asked = CommitAsked()
        savePosition()
        speed.stop()
        isOpen = false
        isParked = false
        isInNativeInsert = false
        unbindMenuTargets()
        openDialog?.pressCancel() // a Define panel would change the next equation (#565)
        paletteToolbar?.closePopup() // Cmd+W with a palette open: its event monitors stayed (#458)
        let picture = asked.picture(currentPicture)
        // Before onClose gives Pages the front: a key typed with Cmd+W must be held (#181).
        // Not when nothing goes to the host: no commit would release the hold.
        var sendsToHost = commitsOnClose
        if case .failed = picture { sendsToHost = false }
        if sendsToHost { host.willCommit(closing: true) }
        host.editorHasKeyboard(false) // this controller can be gone when the window resigns key
        onClose?(self)
        usage.closed(Self.outcome(standalone: host is StandaloneHost, commits: commitsOnClose, picture: picture),
                     items: equationView.state.equation.root.items.count)
        guard commitsOnClose else { return }
        switch picture {
        case .made(let pdf): startCommit(pdf, asked: asked, reopenOnError: true) { _ in }
        // An empty equation inserts nothing and removes the host's picture (#85).
        case .empty: startRemove()
        // Not empty: the old picture stays (#308).
        case .failed: startPictureNotMade()
        }
    }
}

/// The editor window for fast insert: a non-activating panel that floats over the host app
/// and takes the keyboard (checked on screen with Pages: typing goes in, Pages stays in front
/// and answers AX in under 30 ms after the close, #144).
public class EditorPanel: NSPanel {
    override public init(contentRect: NSRect, styleMask: NSWindow.StyleMask,
                         backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        level = .floating
    }

    /// Pages has the keyboard for a File > Update: not key until the commit is over.
    var givesKeyboardAway = false

    override public var canBecomeKey: Bool { !givesKeyboardAway }
    override public var canBecomeMain: Bool { true }
    /// Cmd+H. macOS does not hide our app while Pages is in front with this panel open, also not when another program
    /// asks (measured, #646). So the editor goes to the Dock, as with Cmd+M.
    @objc func hide(_ sender: Any?) { performMiniaturize(sender) }
}

/// The picture of a non-empty equation could not be made (#308). A fixed text: it goes to the
/// log and the alert, and never says anything about the equation.
public struct PictureNotMade: Error, Equatable, CustomStringConvertible, DiagnosableError {
    public init() {}
    public var description: String {
        "the picture of the equation could not be made; nothing in the document was changed"
    }

    public var code: DiagCode { .pdfBuildFailed }
    public var outcome: FlowOutcome { .nothingInserted }
}

// MARK: Feature use (#322)

extension EditorWindowController {
    /// How the window ended, for `mtr.editor.closed`.
    static func outcome(standalone: Bool, commits: Bool, picture: Picture) -> EditorOutcome {
        if standalone { return .standalone }
        guard commits else { return .noCommit }
        switch picture {
        case .made: return .commit
        case .empty: return .emptyRemove
        case .failed: return .noCommit
        }
    }

    /// The counted preference a dialog changes; nil for the others (Other Style, Other Size...).
    static func prefsKey(of dialog: DefineDialog) -> PrefsKey? {
        switch dialog {
        case is DefineStylesDialog: .defineStyles
        case is DefineSizesDialog: .defineSizes
        case is DefineSpacingDialog: .defineSpacing
        case is FunctionsRecognizedDialog: .functionsRecognized
        case is CustomizeKeyboardDialog: .customizeKeyboard
        case is CutCopyPreferencesDialog: .cutCopy
        case is WorkspacePreferencesDialog: .workspace
        case is EditColorMenuDialog: .editColorMenu
        case is OtherZoomDialog: .zoom
        default: nil
        }
    }
}

/// What the app uses of `NSSavePanel`. A test gives another one: the real panel shows on the screen.
@MainActor
protocol SavePanel: AnyObject {
    var nameFieldStringValue: String { get set }
    var allowedContentTypes: [UTType] { get set }
    var url: URL? { get }
    func runModal() -> NSApplication.ModalResponse
}

extension NSSavePanel: SavePanel {}

/// When the user asked for a commit (a close or File > Update), for the wait before it runs: the
/// picture, the window that goes away, and a commit before this one.
@MainActor
private final class CommitAsked {
    private let start = ContinuousClock.now
    private var pictureTime: Duration = .zero

    func picture<T>(_ make: () -> T) -> T {
        let t = ContinuousClock.now
        defer { pictureTime = ContinuousClock.now - t }
        return make()
    }

    /// Called as the commit begins.
    func report(to flow: Span) {
        flow.set(.commitWaitMs, .int(Int((ContinuousClock.now - start) / .milliseconds(1))))
        flow.set(.commitPictureMs, .int(Int(pictureTime / .milliseconds(1))))
    }
}
