// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import EditorUI

// #293: the first run: a welcome once, Launch at Login, and messages for a missing Pages and
// a Cmd+E that cannot be set up.

final class FakeLoginItem: LoginItemService {
    var isEnabled = false
    var fail = false
    func setEnabled(_ on: Bool) throws {
        if fail { throw NSError(domain: "test", code: 1) }
        isEnabled = on
    }
}

@Test(.noVisibleWindows, .ownDefaults) func theWelcomeShowsOnce() {
    let d = testDefaults("welcome")
    #expect(FirstRun.shouldShowWelcome(defaults: d))
    FirstRun.markWelcomeShown(defaults: d)
    #expect(!FirstRun.shouldShowWelcome(defaults: d))
}

@Test(.noVisibleWindows) func theWelcomeExplainsTheMenuBarIconAndAccessibility() {
    let w = FirstRun.welcome(appName: "App", accessibilityGranted: false)
    #expect(w.title.contains("App"))
    #expect(w.body.contains("menu bar") && w.body.contains("Cmd+E") && w.body.contains("Accessibility"))
    #expect(w.buttons.first == "Open Accessibility Settings")
    let granted = FirstRun.welcome(appName: "App", accessibilityGranted: true)
    #expect(granted.buttons == ["OK"], "nothing to allow")
    #expect(!granted.body.contains("usage"), "a build that sends nothing does not say it does")
    let telemetry = FirstRun.welcome(appName: "App", accessibilityGranted: true, telemetryOn: true)
    #expect(telemetry.body.contains("anonymous usage") && telemetry.body.contains("turn this off"))
}

@Test(.noVisibleWindows) func launchAtLoginTogglesTheService() throws {
    let s = FakeLoginItem()
    #expect(try FirstRun.toggleLaunchAtLogin(s) == true && s.isEnabled)
    #expect(try FirstRun.toggleLaunchAtLogin(s) == false && !s.isEnabled)
    s.fail = true
    #expect(throws: (any Error).self) { try FirstRun.toggleLaunchAtLogin(s) }
}

@Test(.noVisibleWindows, .ownDefaults) func pagesMissingIsShownUntilTheUserSaysNotAgain() {
    let d = testDefaults("pagesMissing")
    #expect(FirstRun.shouldWarnPagesMissing(pagesInstalled: false, defaults: d))
    #expect(!FirstRun.shouldWarnPagesMissing(pagesInstalled: true, defaults: d))
    FirstRun.suppressPagesMissing(defaults: d)
    #expect(!FirstRun.shouldWarnPagesMissing(pagesInstalled: false, defaults: d))
    #expect(FirstRun.pagesMissingMessage(appName: "App").contains("Pages"))
}

@Test(.noVisibleWindows) func hotKeyFailureNamesTheReference() {
    let m = FirstRun.hotKeyFailureMessage(reference: "MTR-102")
    #expect(m.contains("Cmd+E") && m.contains("MTR-102"))
}
