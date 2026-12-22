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

/// A copy from another device (Universal Clipboard) comes to this Mac only when a program reads it, and the
/// read waits for that. The editor does not read before the content is here. The app sets `live` at launch;
/// PagesBridge has the work (`ClipboardLoan`).
@MainActor
public struct OtherDevice {
    public static var live: OtherDevice?

    /// A read would wait now.
    var isElsewhere: @MainActor (NSPasteboard) -> Bool
    /// Waits, with the main thread free. Throws when it takes too long.
    var bring: @MainActor (NSPasteboard) async throws -> Void

    public init(isElsewhere: @escaping @MainActor (NSPasteboard) -> Bool,
                bring: @escaping @MainActor (NSPasteboard) async throws -> Void) {
        self.isElsewhere = isElsewhere
        self.bring = bring
    }
}
