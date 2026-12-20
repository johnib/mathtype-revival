import AppKit
import MathCore

/// The editor window: the equation view and the status bar.
@MainActor
public final class EditorWindowController: NSWindowController {
    public static let windowTitle = "Equation"
    static let statusHeight: CGFloat = 22

    public let host: EquationHost
    public let equationView: EquationView
    public let statusLabel: NSTextField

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
        equationView.onCopy = { [weak self] pdf in self?.host.commit(pdf) }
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
}
