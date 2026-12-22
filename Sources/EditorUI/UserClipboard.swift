// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// The user's clipboard. Only the app has it: it calls `useGeneral` at launch
/// (`LiveSystem.turnOn`). In every other process, such as a test run, this is a pasteboard of
/// that process, so code that takes the default never reads or replaces what the user copied.
///
/// The only place that names the general pasteboard (`RealSystemSafetyTests`).
@MainActor
public enum UserClipboard {
    private static var isGeneral = false
    private static let own = NSPasteboard(name: .init("dev.barazany.mathtyperevival.\(getpid())"))

    public static var pasteboard: NSPasteboard { isGeneral ? .general : own }

    public static func useGeneral() { isGeneral = true }
}
