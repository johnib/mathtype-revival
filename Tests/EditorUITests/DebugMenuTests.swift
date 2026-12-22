// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import EditorUI

// #283: the Debug menu shows in debug builds, or when the hidden defaults key is set.

@Test(.noVisibleWindows, .ownDefaults) func debugMenuShowsOnlyInDebugBuildsOrWithTheKey() {
    let d = testDefaults("debugMenu")
    #expect(!DebugMenu.isShown(debugBuild: false, defaults: d), "a release build has no Debug menu")
    #expect(DebugMenu.isShown(debugBuild: true, defaults: d))
    d.set(true, forKey: DebugMenu.defaultsKey)
    #expect(DebugMenu.isShown(debugBuild: false, defaults: d), "the hidden key turns it on")
    #expect(DebugMenu.defaultsKey == "MTRShowDebugMenu")
}
