import AppKit

/// The editor window. Empty in M0.
@MainActor
public final class EditorWindowController: NSWindowController {
    public static let windowTitle = "Equation"

    public init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 260),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        window.title = Self.windowTitle
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 320, height: 160)
        window.backgroundColor = .white
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}
