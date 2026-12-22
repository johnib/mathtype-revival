// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

/// The Debug menu ("Insert Test Equation") is for development and scripted checks (#283): it
/// shows in debug builds, or in a release build after
/// `defaults write <bundle id> MTRShowDebugMenu -bool YES`.
public enum DebugMenu {
    public static let defaultsKey = "MTRShowDebugMenu"

    /// True in a debug build of this module.
    public static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    public static func isShown(debugBuild: Bool = isDebugBuild, defaults: UserDefaults = .standard) -> Bool {
        debugBuild || defaults.bool(forKey: defaultsKey)
    }
}
