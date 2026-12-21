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
    _ = env.reportForm(diagnostics: "d")
    _ = env.preview("d")
    env.tell("Thank you. Report #1 was sent.")
    #expect(presenter.alerts.count == before + 3)
    // Each one activated before its alert ran.
    #expect(alertsWhenActivated == [before, before + 1, before + 2])
}
