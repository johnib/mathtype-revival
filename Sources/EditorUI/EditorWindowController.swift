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

    public let host: EquationHost
    public let equationView: EquationView
    public let statusLabel: NSTextField
    /// Called when the window closes, before the commit starts.
    public var onClose: ((EditorWindowController) -> Void)?
    /// Called after File > Update committed (the host may have taken the focus).
    public var onUpdated: ((EditorWindowController) -> Void)?
    /// Called when a commit fails.
    public var onCommitError: ((EditorWindowController, Error) -> Void)?
    /// The running commit, if any (tests and the app wait on it).
    public private(set) var commitTask: Task<Void, Never>?

    public init(host: EquationHost = StandaloneHost()) {
        self.host = host
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 260),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        window.title = Self.windowTitle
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

        equationView.onChange = { [weak self] view in
            self?.statusLabel.stringValue = StatusText.make(state: view.state, zoom: view.zoom,
                                                               pendingPrefix: view.keys.pendingPrefixDescription)
        }
        window.delegate = self
        equationView.onCopy = { [weak self] pdf in
            guard let pasteboard = self?.host.copyPasteboard else { return }
            EquationClipboard.write(pdf, to: pasteboard)
        }
        if let eq = host.load() { equationView.load(eq) }
        statusLabel.stringValue = StatusText.make(state: equationView.state, zoom: equationView.zoom)
        installPalettes() // Palettes/PaletteInstall.swift: toolbar above the equation, picks to EditorCommand
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeFirstResponder(equationView)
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
        startCommit(pdf) { c in c.onUpdated?(c) }
    }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(updateHost(_:)) { return commitTask == nil && !equationView.state.equation.root.items.isEmpty }
        if let a = item.action, CopyAsText.actions.contains(a) { return !equationView.state.equation.root.items.isEmpty }
        return true
    }

    private func startCommit(_ pdf: EquationPDF, then done: @escaping @MainActor (EditorWindowController) -> Void) {
        let host = host
        commitTask = Task { @MainActor [weak self] in
            do {
                try await host.commit(pdf)
                if let self { done(self) }
            } catch {
                if let self { onCommitError?(self, error) }
            }
            self?.commitTask = nil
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
        let pdf = currentPDF()
        onClose?(self)
        // An empty equation inserts nothing.
        if let pdf { startCommit(pdf) { _ in } }
    }
}
