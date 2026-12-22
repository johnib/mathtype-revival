// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import EditorUI

// The support windows open from the menu-bar icon's menu while another app (Pages) is in
// front. They bring the app to the front first, so the user can type at once (screen check
// of #377: the Report a Bug form opened behind Pages' focus).

@MainActor
@Test(.noVisibleWindows) func supportWindowsBringTheAppToTheFrontFirst() {
    let presenter = NoVisibleWindows.presenter
    var alertsWhenActivated: [Int] = []
    let env = SystemSupportEnvironment(activate: { alertsWhenActivated.append(presenter.alerts.count) })
    let before = presenter.alerts.count
    _ = env.reportForm(ReportForm(whatHappened: "", email: "", diagnostics: "d"), problem: nil)
    _ = env.preview("d")
    env.tell("Thank you. Report #1 was sent.")
    #expect(presenter.alerts.count == before + 3)
    // Each one activated before its alert ran.
    #expect(alertsWhenActivated == [before, before + 1, before + 2])
}

final class FrontEnv: SupportEnvironment {
    var events: [String] = []
    func open(_ url: URL) {}
    func copy(_ text: String) {}
    func preview(_ text: String) -> String? { events.append("preview"); return nil }
    func reportForm(_ start: ReportForm, problem: String?) -> ReportForm? { events.append("form"); return nil }
    func tell(_ message: String) {}
    func bringToFront() { events.append("front") }
}

/// #397: macOS lets the app come to the front only while the click is fresh. The form and the
/// preview open after the diagnostics are collected (off the main thread), too late; so the menu
/// items bring the app to the front at the click, before that work starts.
@MainActor
@Test(.noVisibleWindows) func menuItemsBringTheAppToTheFrontAtTheClick() async {
    let env = FrontEnv()
    let support = SupportActions(environment: env, version: "Version 0.1.0", inputs: { DiagnosticsReport.Inputs(
        appVersion: "1", build: "1", commit: "c", bundleID: "b", signature: "s", buildKind: "debug", macOS: "27",
        arch: "arm64", pagesVersion: nil, pagesLanguage: nil, pagesRunning: false, accessibility: false,
        hotKey: "?", lastErrorReference: nil, fastInsert: false) }, logLines: { [] })
    support.reportBugFromMenu(nil)
    #expect(env.events == ["front"], "at the click, before the form")
    support.copyDiagnosticsFromMenu(nil)
    #expect(env.events == ["front", "front"])
}
