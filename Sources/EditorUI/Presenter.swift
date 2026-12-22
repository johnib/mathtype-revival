// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// Puts the editor's windows, sheets, palette popups and alerts on the screen.
///
/// The editor goes through `Presentation.presenter` for each of them, so tests can put in
/// `OffscreenPresenter`: then `swift test` shows nothing and takes no focus (#86).
@MainActor
public protocol WindowPresenter: AnyObject {
    /// Makes `window` key and puts it in front.
    func show(_ window: NSWindow)
    /// Takes the keyboard from `window` and leaves it on the screen. The window must not be able
    /// to become key at that moment.
    func releaseKeyboard(of window: NSWindow)
    /// Opens `sheet` on `parent`.
    func beginSheet(_ sheet: NSWindow, on parent: NSWindow)
    /// Puts `child` above `parent` (a palette popup).
    func showChild(_ child: NSWindow, of parent: NSWindow)
    /// Runs `alert` modally and returns the button pressed.
    func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse
}

@MainActor
public enum Presentation {
    /// The presenter the editor uses. Tests set an `OffscreenPresenter`.
    public static var presenter: any WindowPresenter = ScreenPresenter()
}

/// The real screen.
@MainActor
public final class ScreenPresenter: WindowPresenter {
    public init() {}
    public func show(_ window: NSWindow) { window.makeKeyAndOrderFront(nil) }
    public func releaseKeyboard(of window: NSWindow) {
        guard window.isVisible else { return }
        window.orderOut(nil)
        window.orderFront(nil)
    }
    public func beginSheet(_ sheet: NSWindow, on parent: NSWindow) { parent.beginSheet(sheet) }
    public func showChild(_ child: NSWindow, of parent: NSWindow) {
        parent.addChildWindow(child, ordered: .above)
        child.orderFront(nil)
    }
    public func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse { alert.runModal() }
}

/// For tests: nothing goes on the screen. It records what would have been shown, and alerts
/// return `alertResponse` (default: the second button, Cancel).
@MainActor
public final class OffscreenPresenter: WindowPresenter {
    public private(set) var shown: [NSWindow] = []
    /// Each `show` (true) and `releaseKeyboard` (false), in order.
    public private(set) var keyChanges: [(window: NSWindow, takesKeyboard: Bool)] = []
    public private(set) var sheets: [NSWindow] = []
    public private(set) var children: [NSWindow] = []
    public private(set) var alerts: [NSAlert] = []
    public var alertResponse: NSApplication.ModalResponse = .alertSecondButtonReturn

    public init() {}
    public func show(_ window: NSWindow) {
        shown.append(window)
        keyChanges.append((window, true))
    }
    public func releaseKeyboard(of window: NSWindow) { keyChanges.append((window, false)) }
    public func beginSheet(_ sheet: NSWindow, on parent: NSWindow) { sheets.append(sheet) }
    public func showChild(_ child: NSWindow, of parent: NSWindow) { children.append(child) }
    public func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse {
        alerts.append(alert)
        return alertResponse
    }
}
