// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// Puts the editor's windows, sheets, palette popups and alerts on the screen.
///
/// The editor goes through `Presentation.presenter` for each of them, so tests can put in
/// `OffscreenPresenter`: then `swift test` shows nothing and takes no focus (#86).
@MainActor
public protocol WindowPresenter: AnyObject {
    /// Makes `window` key and puts it in front, also from the Dock (minimized) and in a hidden app.
    func show(_ window: NSWindow)
    /// The user has put `window` away: it is minimized, or the app is hidden.
    func isPutAway(_ window: NSWindow) -> Bool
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

public extension WindowPresenter {
    func isPutAway(_ window: NSWindow) -> Bool { false }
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
    public func show(_ window: NSWindow) {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }
    public func isPutAway(_ window: NSWindow) -> Bool { window.isMiniaturized || NSApp.isHidden }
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
    /// The window that the user has minimized, until it is shown again.
    public weak var putAway: NSWindow?

    public init() {}
    public func isPutAway(_ window: NSWindow) -> Bool { window === putAway }
    public func show(_ window: NSWindow) {
        if window === putAway { putAway = nil }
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
