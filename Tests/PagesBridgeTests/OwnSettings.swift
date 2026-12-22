// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
@testable import EditorUI

/// Settings of this test's own, from the factory ones, removed when it ends. `.noVisibleWindows` gives the place for them.
///
/// Two copies, in `EditorUITests` and `PagesBridgeTests`. Change both together.
@MainActor func ownSettings() -> EditorSettings { EditorSettings(defaults: testDefaults("editor")) }

extension EditorWindowController {
    /// For a test that says nothing about the settings.
    convenience init(host: any EquationHost = StandaloneHost(), keepsHostInFront: Bool = false) {
        self.init(host: host, settings: ownSettings(), keepsHostInFront: keepsHostInFront)
    }
}
