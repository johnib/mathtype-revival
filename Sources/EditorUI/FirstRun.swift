// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import ServiceManagement

/// Launch at Login (#293): `SMAppService.mainApp`, behind a protocol so tests use a fake.
public protocol LoginItemService: AnyObject {
    var isEnabled: Bool { get }
    func setEnabled(_ on: Bool) throws
}

/// The app as a login item (macOS 13+). It works for the app bundle, not for `swift run`.
public final class AppLoginItem: LoginItemService {
    public init() {}
    public var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    public func setEnabled(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

/// The first run (#293): a welcome once, Launch at Login, and plain messages when Pages is not
/// installed or Cmd+E cannot be set up.
public enum FirstRun {
    static let welcomeKey = "MTRWelcomeShown"
    static let pagesMissingKey = "MTRPagesMissingSuppressed"

    public static func shouldShowWelcome(defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: welcomeKey)
    }

    public static func markWelcomeShown(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: welcomeKey)
    }

    public struct Message: Equatable {
        public let title: String
        public let body: String
        public let buttons: [String]
    }

    public static let openAccessibilityTitle = "Open Accessibility Settings"
    public static let launchAtLoginTitle = "Launch at Login"

    /// The welcome: where the app lives, how to use it, the Accessibility step, and, when this
    /// build sends telemetry, that it does and where to turn it off.
    public static func welcome(appName: String, accessibilityGranted: Bool, telemetryOn: Bool = false) -> Message {
        var body = "\(appName) lives in the menu bar, at the top right of the screen (a √ sign). "
            + "In Pages, put the insertion point in the text and press Cmd+E: the editor opens. "
            + "Close it (Cmd+W) and the equation goes into the text. To change it, click it and press "
            + "Cmd+E again. The menu-bar icon has New Equation and the other items."
        if !accessibilityGranted {
            body += "\n\nTo put equations into Pages, the app needs Accessibility permission once: "
                + "System Settings > Privacy & Security > Accessibility, turn on \(appName)."
        }
        if telemetryOn {
            body += "\n\n\(appName) sends anonymous usage and error reports, never your equations or "
                + "documents. To turn this off: Privacy… in the menu of the menu-bar icon."
        }
        return Message(title: "Welcome to \(appName)", body: body,
                       buttons: accessibilityGranted ? ["OK"] : [openAccessibilityTitle, "Later"])
    }

    /// Launch at Login: switches the login item and returns the new state.
    @discardableResult
    public static func toggleLaunchAtLogin(_ service: LoginItemService) throws -> Bool {
        let on = !service.isEnabled
        try service.setEnabled(on)
        return on
    }

    public static func shouldWarnPagesMissing(pagesInstalled: Bool, defaults: UserDefaults = .standard) -> Bool {
        !pagesInstalled && !defaults.bool(forKey: pagesMissingKey)
    }

    public static func suppressPagesMissing(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: pagesMissingKey)
    }

    public static func pagesMissingMessage(appName: String) -> String {
        "Pages is not installed. Cmd+E opens \(appName) only in Pages, so it does nothing now. You can "
            + "still make equations with New Equation (menu-bar icon) and copy them as a picture, LaTeX "
            + "or MathML. Install Pages from the App Store to use Cmd+E."
    }

    /// Cmd+E does not come to the app while Pages is in front, or could not be set up.
    public static func hotKeyFailureMessage(reference: String) -> String {
        "Another app or a shortcut of macOS uses Cmd+E. Quit that app or change its shortcut (for macOS: System "
            + "Settings > Keyboard > Keyboard Shortcuts), then go to Pages and press Cmd+E again. New Equation in the "
            + "menu-bar icon still works: its close puts the equation on the clipboard. (\(reference))"
    }
}
