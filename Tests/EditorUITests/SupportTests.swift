import AppKit
import Foundation
import Testing
import Diagnostics
@testable import EditorUI

// #282, #328: Help, Report a Bug and Copy Diagnostics. No user content in the text; nothing
// is sent anywhere; Report a Bug only opens a browser page after the user's click.

private func inputs(lastError: String? = "MTR-401") -> DiagnosticsReport.Inputs {
    DiagnosticsReport.Inputs(
        appVersion: "0.1.0", build: "396", commit: "abc1234", bundleID: "com.example.mathtyperevival",
        signature: "developer-id", buildKind: "release",
        macOS: "27.3.0", arch: "arm64",
        pagesVersion: "16.0", pagesLanguage: "en", pagesRunning: true,
        accessibility: true, hotKey: "registered", lastErrorReference: lastError,
        fastInsert: false)
}

@Test(.noVisibleWindows) func theReportHasTheVersionsAndStatesAndSaysWhatIsNotThereYet() {
    let text = DiagnosticsReport.make(inputs(), logLines: ["[app] started"])
    for needle in ["0.1.0", "396", "abc1234", "com.example.mathtyperevival", "27.3.0", "arm64", "16.0",
                   "Accessibility: allowed", "Cmd+E: registered", "MTR-401", "Fast insert: off", "[app] started"] {
        #expect(text.contains(needle), "\(needle)")
    }
    #expect(text.contains("Telemetry: not built in"))
    #expect(text.hasPrefix("## \(AppInfo.name) diagnostics"))
}

/// #328: the last flows and errors from diagnostics.jsonl (#312) are in the text, redacted too.
@Test(.noVisibleWindows) func theReportHasTheFlowAndErrorHistory() {
    let h = DiagnosticsHistory(flows: ["2026-12-21T10:00:00.000Z mtr.commit ok 120 ms"],
                               errors: ["2026-12-21T10:01:00.000Z mtr.commit MTR-502 (ax_timeout) /Users/jdoe"])
    let r = Redactor(home: "/Users/jdoe", user: "jdoe", host: "jdoe-mbp.local")
    let text = DiagnosticsReport.make(inputs(), logLines: [], history: h, redactor: r)
    #expect(text.contains("### Last 1 flows\n```\n2026-12-21T10:00:00.000Z mtr.commit ok 120 ms\n```"), "\(text)")
    #expect(text.contains("### Last 1 errors\n```\n2026-12-21T10:01:00.000Z mtr.commit MTR-502 (ax_timeout) ~\n```"))
    #expect(!text.contains("jdoe"))
    #expect(!text.contains("not kept yet"))
    let empty = DiagnosticsReport.make(inputs(), logLines: [])
    #expect(empty.contains("### Last 0 flows\n```\nnone recorded\n```"))
}

/// #328: a home path, a user name, a host name and key patterns in the log lines do not come out.
@Test(.noVisibleWindows) func theReportIsRedacted() {
    let lines = [
        "[open] read /Users/jdoe/Documents/thesis.pages",
        "[app] user jdoe on host jdoe-mbp.local",
        "[telemetry] key sk-ant-api03-AbCdEf0123456789 and ghp_0123456789abcdefABCDEF0123456789abcd",
        "[telemetry] Authorization: Bearer abc.def.ghi",
        "[telemetry] x-honeycomb-team: 1234567890abcdef",
    ]
    let r = Redactor(home: "/Users/jdoe", user: "jdoe", host: "jdoe-mbp.local")
    let text = DiagnosticsReport.make(inputs(), logLines: lines, redactor: r)
    for secret in ["/Users/jdoe", "jdoe", "jdoe-mbp", "sk-ant-api03-AbCdEf0123456789", "ghp_0123456789abcdef",
                   "Bearer abc", "1234567890abcdef"] {
        #expect(!text.contains(secret), "\(secret) leaked:\n\(text)")
    }
    #expect(text.contains("~/Documents/thesis.pages"), "the home folder becomes ~")
}

/// #328: no value of the user's own settings (recent files, function names, keys).
@Test(.ownDefaults, .noVisibleWindows) func theReportHasNoUserSettingsValues() async throws {
    let d = testDefaults("support")
    d.set(["/Users/x/secret-prefs.mtrprefs"], forKey: "MTRRecentPreferenceFiles")
    d.set(["mysecretfunction"], forKey: "MTRFunctionsRecognized")
    d.set(Data("secretkeys".utf8), forKey: "MTRKeyCustomization")
    let text = await DiagnosticsReport.collect(defaults: d, extra: inputs())
    for v in ["secret-prefs", "mysecretfunction", "secretkeys"] { #expect(!text.contains(v)) }
}

/// #328: the text builds off the main thread in less than 2 s.
@Test(.noVisibleWindows) func theReportBuildsQuickly() async {
    let start = ContinuousClock.now
    let text = await DiagnosticsReport.collect(defaults: .standard, extra: inputs())
    #expect(ContinuousClock.now - start < .seconds(2))
    #expect(!text.isEmpty)
}

@Test(.noVisibleWindows) func theBugReportURLIsTheTemplateWithTheVersions() throws {
    let url = try #require(SupportLinks.bugReportURL(inputs()))
    let s = url.absoluteString
    #expect(s.hasPrefix(SupportLinks.repository + "/issues/new?"))
    #expect(s.contains("template=bug_report.yml"))
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ n: String) -> String? { items.first { $0.name == n }?.value }
    #expect(value("app-version") == "0.1.0 (396)")
    #expect(value("macos-version") == "27.3.0")
    #expect(value("pages-version") == "16.0, en")
    #expect(value("extra")?.contains("MTR-401") == true)
    #expect(s.count < 2000)
    #expect(SupportLinks.helpURL.absoluteString.hasSuffix("/blob/main/docs/user-guide.md"))
}

final class FakeSupportEnv: SupportEnvironment {
    var opened: [URL] = []
    var clipboard: String?
    var previewAnswer: String?? = .none
    func open(_ url: URL) { opened.append(url) }
    func copy(_ text: String) { clipboard = text }
    func preview(_ text: String) -> String? {
        if case .some(let a) = previewAnswer { return a }
        return text
    }
}

@MainActor
@Test(.noVisibleWindows) func helpItemsDoTheirOneThingOnlyWhenChosen() async {
    let env = FakeSupportEnv()
    let support = SupportActions(environment: env, inputs: { inputs() }, logLines: { ["[app] x"] })
    #expect(env.opened.isEmpty && env.clipboard == nil, "nothing happens on its own")
    support.openHelp(nil)
    #expect(env.opened == [SupportLinks.helpURL])
    // Copy Diagnostics: the preview can change the text; Cancel copies nothing.
    env.previewAnswer = .some("edited")
    await support.copyDiagnostics()
    #expect(env.clipboard == "edited")
    env.clipboard = nil
    env.previewAnswer = .some(nil)
    await support.copyDiagnostics()
    #expect(env.clipboard == nil)
    // Report a Bug: the diagnostics on the clipboard, then the issue page in the browser.
    env.previewAnswer = .none
    await support.reportBug()
    #expect(env.clipboard?.contains("MTR-401") == true)
    #expect(env.opened.last?.absoluteString.contains("template=bug_report.yml") == true)
}

@MainActor
@Test(.noVisibleWindows) func theHelpMenuHasTheSupportItems() throws {
    let help = try #require(MainMenu.make().item(withTitle: "Help")?.submenu)
    #expect(help.items.map(\.title) == ["\(AppInfo.name) Help", "Report a Bug…", "Copy Diagnostics…"])
    #expect(help.items.allSatisfy { $0.action != nil })
}
