import AppKit
import MathCore

/// The editor window: the equation view and the status bar.
@MainActor
public final class EditorWindowController: NSWindowController, NSMenuItemValidation {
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
        equationView.onCopy = { [weak self] pdf in self?.host.commit(pdf) }
        if let eq = host.load() { equationView.load(eq) }
        settings.onChange = { [weak self] in
            guard let self else { return }
            self.equationView.layoutEngine = self.settings.layout
        }
        updateStatus()
        installPalettes() // Palettes/PaletteInstall.swift: toolbar above the equation, picks to EditorCommand
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeFirstResponder(equationView)
    }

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
        switch item.action {
        case #selector(otherStyle(_:)):
            if case .other? = equationView.currentStyleChoice { item.state = .on } else { item.state = .off }
        case #selector(otherSize(_:)):
            if case .other? = equationView.currentSizeChoice { item.state = .on } else { item.state = .off }
        default: break
        }
        return openDialog == nil
    }
}
