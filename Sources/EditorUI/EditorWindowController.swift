import AppKit
import MathCore
import MathExport

/// The editor window: the equation view and the status bar.
///
/// It is its window's delegate. Closing the window (File > Close and Return, Cmd+W, or the
/// close button) commits a non-empty equation to the host; File > Update (Cmd+S) commits it and
/// keeps the window open.
@MainActor
public final class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    public static let windowTitle = "Equation"
    static let statusHeight: CGFloat = 22
    /// About the width of the MathType 6 window in the reference picture (516 pt, #41).
    public static let defaultWidth: CGFloat = 516

    public let host: EquationHost
    public let equationView: EquationView
    public let statusLabel: NSTextField
    public let settings: EditorSettings
    /// The open Define / Other dialog, if any.
    public private(set) var openDialog: DefineDialog?
    /// Called when the window closes, before the commit starts.
    public var onClose: ((EditorWindowController) -> Void)?
    /// Called after File > Update committed (the host may have taken the focus).
    public var onUpdated: ((EditorWindowController) -> Void)?
    /// Called when a commit fails. After a failed Close and Return the window is open again
    /// with the equation (#75).
    public var onCommitError: ((EditorWindowController, Error) -> Void)?
    /// The running commit, or the last queued one (tests and the app wait on it).
    public private(set) var commitTask: Task<Void, Never>?
    private var commitGeneration = 0

    /// "Equation in <document>" when the host names a document, else "Equation" (#41).
    public static func title(document: String?) -> String {
        guard let d = document?.trimmingCharacters(in: .whitespaces), !d.isEmpty else { return windowTitle }
        return "\(windowTitle) in \(d)"
    }

    public init(host: EquationHost = StandaloneHost(), settings: EditorSettings = .shared) {
        self.host = host
        self.settings = settings
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.defaultWidth, height: 260),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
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
        equationView = EquationView(frame: NSRect(x: 0, y: h, width: b.width, height: b.height - h))
        equationView.autoresizingMask = [.width, .height]
        equationView.layoutEngine = settings.layout
        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.frame = NSRect(x: 8, y: 3, width: b.width - 16, height: h - 6)
        statusLabel.autoresizingMask = [.width]
        statusLabel.setAccessibilityIdentifier("status")
        let separator = NSBox(frame: NSRect(x: 0, y: h - 1, width: b.width, height: 1))
        separator.boxType = .separator
        separator.autoresizingMask = [.width]
        content.addSubview(equationView)
        content.addSubview(separator)
        content.addSubview(statusLabel)
        window.initialFirstResponder = equationView
        window.center()
        super.init(window: window)

        equationView.onChange = { [weak self] _ in self?.updateStatus() }
        window.delegate = self
        equationView.onCopy = { [weak self] pdf in
            guard let pasteboard = self?.host.copyPasteboard else { return }
            EquationClipboard.write(pdf, to: pasteboard)
        }
        equationView.pasteboard = host.copyPasteboard
        if let eq = host.load() { equationView.load(eq) }
        settings.onChange = { [weak self] in
            guard let self else { return }
            self.equationView.layoutEngine = self.settings.layout
        }
        updateStatus()
        installPalettes() // Palettes/PaletteInstall.swift: toolbar above the equation, picks to EditorCommand
        window.center()
        bindMenuTargets()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeFirstResponder(equationView)
        bindMenuTargets()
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
        #selector(EquationView.alignRight(_:)), #selector(EquationView.addRowAbove(_:)),
        #selector(EquationView.addRowBelow(_:)), #selector(EquationView.addColumnLeft(_:)),
        #selector(EquationView.addColumnRight(_:)), #selector(EquationView.deleteRow(_:)),
        #selector(EquationView.deleteColumn(_:)), #selector(EquationView.changeMatrix(_:)),
    ]

    /// Actions the controller does itself.
    static let ownActions: Set<Selector> = CopyAsText.actions.union([
        #selector(updateHost(_:)), #selector(otherStyle(_:)), #selector(otherSize(_:)),
        #selector(defineStyles(_:)), #selector(defineSizes(_:)), #selector(defineSpacing(_:)),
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
    /// keeps Cmd+C and Cmd+Z), else the equation view when no window of ours is key.
    private func routeTarget(_ action: Selector, from sender: Any?) -> AnyObject {
        if let t = NSApp?.target(forAction: action, to: nil, from: sender) as AnyObject?, t !== self { return t }
        return equationView
    }

    private func route(_ action: Selector, _ sender: Any?) {
        NSApp?.sendAction(action, to: routeTarget(action, from: sender), from: sender)
    }

    private func validateRouted(_ item: NSMenuItem, action: Selector) -> Bool {
        let t = routeTarget(action, from: item)
        if let v = t as? NSMenuItemValidation { return v.validateMenuItem(item) }
        if let v = t as? NSUserInterfaceValidations { return v.validateUserInterfaceItem(item) }
        return true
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
                        pendingPrefix: equationView.keys.pendingPrefixDescription)
    }

    func updateStatus() { statusLabel.stringValue = statusText }

    // MARK: Define and Other dialogs

    private func present(_ dialog: DefineDialog) {
        openDialog = dialog
        dialog.onClose = { [weak self, weak dialog] in
            guard let self else { return }
            if self.openDialog === dialog { self.openDialog = nil }
            self.window?.makeFirstResponder(self.equationView)
            self.updateStatus()
        }
        dialog.show(on: window)
    }

    @objc public func defineStyles(_ sender: Any?) { present(DefineStylesDialog(settings: settings)) }
    @objc public func defineSizes(_ sender: Any?) { present(DefineSizesDialog(settings: settings)) }
    @objc public func defineSpacing(_ sender: Any?) { present(DefineSpacingDialog(settings: settings)) }

    @objc public func otherStyle(_ sender: Any?) {
        var initial: FontChoice?
        if case .other(let f)? = equationView.currentStyleChoice { initial = f }
        let d = OtherStyleDialog(settings: settings, initial: initial)
        d.onChoose = { [weak self] in self?.equationView.applyStyle(.other($0)) }
        present(d)
    }

    @objc public func otherSize(_ sender: Any?) {
        var initial = settings.sizes.fullPoints
        if case .other(let p)? = equationView.currentSizeChoice { initial = p }
        let d = OtherSizeDialog(settings: settings, initial: initial)
        d.onChoose = { [weak self] in self?.equationView.applySize(.other($0)) }
        present(d)
    }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(updateHost(_:)) {
            return openDialog == nil && commitTask == nil && !equationView.state.equation.root.items.isEmpty
        }
        if let a = item.action, Self.viewActions.contains(a) { return validateRouted(item, action: a) }
        if let a = item.action, CopyAsText.actions.contains(a) {
            return openDialog == nil && !equationView.state.equation.root.items.isEmpty
        }
        switch item.action {
        case #selector(otherStyle(_:)):
            if case .other? = equationView.currentStyleChoice { item.state = .on } else { item.state = .off }
        case #selector(otherSize(_:)):
            if case .other? = equationView.currentSizeChoice { item.state = .on } else { item.state = .off }
        default: break
        }
        return openDialog == nil
    }

    /// The picture of the current equation, or nil when it is empty.
    public func currentPDF() -> EquationPDF? {
        let eq = equationView.state.equation
        guard !eq.root.items.isEmpty else { return nil }
        return try? PDFWriter.make(eq, layout: equationView.layoutEngine)
    }

    /// File > Update: commit and keep editing.
    @objc public func updateHost(_ sender: Any?) {
        guard commitTask == nil, let pdf = currentPDF() else { NSSound.beep(); return }
        startCommit(pdf, reopenOnError: false) { c in
            // A close while the commit ran: the window stays closed.
            if c.window?.isVisible == true { c.onUpdated?(c) }
        }
    }

    /// Commits are serialized: one waits for the one before it (#74). A close during File >
    /// Update then commits after it, against the picture that Update put in, and each commit
    /// takes and restores the user's clipboard on its own.
    ///
    /// `reopenOnError` (Close and Return): if the commit fails, the window comes back with the
    /// equation before `onCommitError`, so nothing is lost (#75).
    private func startCommit(_ pdf: EquationPDF, reopenOnError: Bool,
                             then done: @escaping @MainActor (EditorWindowController) -> Void) {
        let host = host
        let previous = commitTask
        commitGeneration += 1
        let generation = commitGeneration
        commitTask = Task { @MainActor [weak self] in
            await previous?.value
            do {
                try await host.commit(pdf)
                if let self { done(self) }
            } catch {
                if let self {
                    if reopenOnError {
                        self.showWindow(nil)
                        self.window?.makeKeyAndOrderFront(nil)
                    }
                    self.onCommitError?(self, error)
                }
            }
            // A later commit may be queued: leave its task in place.
            if let self, self.commitGeneration == generation { self.commitTask = nil }
        }
    }

    // MARK: NSWindowDelegate

    public func windowDidBecomeKey(_ notification: Notification) {
        // File > Close and Return carries the host's name ("Close and Return to Pages").
        for top in NSApp?.mainMenu?.items ?? [] {
            for item in top.submenu?.items ?? [] where item.action == #selector(NSWindow.performClose(_:)) {
                item.title = host.returnTitle
            }
        }
    }

    public func windowWillClose(_ notification: Notification) {
        unbindMenuTargets()
        let pdf = currentPDF()
        onClose?(self)
        // An empty equation inserts nothing.
        if let pdf { startCommit(pdf, reopenOnError: true) { _ in } }
    }
}
