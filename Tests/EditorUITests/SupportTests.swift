// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
import Diagnostics
@testable import EditorUI

// #282, #328: Help, Report a Bug and Copy Diagnostics. No user content in the text; nothing
// is sent anywhere by these items (Report a Bug: BugReportTests).

private func inputs(lastError: String? = "MTR-401") -> DiagnosticsReport.Inputs {
    DiagnosticsReport.Inputs(
        appVersion: "0.1.0", build: "396", commit: "abc1234", bundleID: "dev.barazany.mathtyperevival",
        signature: "developer-id", buildKind: "release",
        macOS: "27.3.0", arch: "arm64",
        pagesVersion: "16.0", pagesLanguage: "en", pagesRunning: true,
        accessibility: true, hotKey: "registered", lastErrorReference: lastError,
        fastInsert: false)
}

@Test(.noVisibleWindows) func theReportHasTheVersionsAndStatesAndSaysWhatIsNotThereYet() {
    let text = DiagnosticsReport.make(inputs(), logLines: ["[app] started"])
    for needle in ["0.1.0", "396", "abc1234", "dev.barazany.mathtyperevival", "27.3.0", "arm64", "16.0",
                   "Accessibility: allowed", "Cmd+E: registered", "MTR-401", "Fast insert: off", "[app] started"] {
        #expect(text.contains(needle), "\(needle)")
    }
    #expect(text.contains("Telemetry: off"))
    #expect(text.contains("Key hold (event tap): not used yet"))
    #expect(text.contains("Session ID: none") && text.contains("Install ID: none"))
    #expect(text.contains("### Crash and hang reports from macOS (0)"))
    #expect(text.contains("none: macOS (MetricKit) gave the app no report. After a crash it comes at the next launch or later."))
    #expect(text.contains("~/Library/Logs/DiagnosticReports"))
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

/// #328: the text builds off the main thread: it is done while this test holds the main thread.
/// (`readingTwoFullFilesIsQuick` is about the time.)
@MainActor
@Test(.noVisibleWindows) func theReportBuildsOffTheMainThread() {
    let done = DispatchSemaphore(value: 0)
    let facts = inputs()
    let settings = testDefaults("diagnostics")
    Task.detached {
        _ = await DiagnosticsReport.collect(defaults: settings, extra: facts)
        done.signal()
    }
    #expect(done.wait(timeout: .now() + 30) == .success, "the report waited for the main thread")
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
    func reportForm(_ start: ReportForm, problem: String?) -> ReportForm? { nil }
    func tell(_ message: String) {}
    var about: [String] = []
    func showAbout(version: String) { about.append(version) }
}

/// #481: the version line of the menu bar icon's menu copies its text. About and Copy Diagnostics
/// have the same text.
@MainActor
@Test(.noVisibleWindows) func theVersionIsTheSameInTheMenuInAboutAndInTheDiagnostics() async throws {
    let env = FakeSupportEnv()
    let version = "Version 0.2.1 (dev 72f6a48)"
    let support = SupportActions(environment: env, version: version, inputs: { inputs() }, logLines: { [] })
    let line = support.versionItem()
    #expect(line.title == version)
    let copy = try #require(line.action)
    #expect(line.target === support && support.responds(to: copy))
    support.perform(copy, with: line)
    #expect(env.clipboard == version)

    let menu = MainMenu.make()
    support.showAboutFrom(menu)
    let about = try #require(menu.items.first?.submenu?.items.first)
    #expect(about.title == "About \(AppInfo.name)")
    let show = try #require(about.action)
    #expect(about.target === support && support.responds(to: show))
    support.perform(show, with: about)
    #expect(env.about == [version])

    #expect(await support.text().contains("- App: \(version), build 396, commit abc1234, release\n"))
}

/// #274: About shows the trademark notice, with the same text as NOTICE, which ships in the app.
@MainActor
@Test(.noVisibleWindows) func aboutNamesTheOwnerOfTheMathTypeTrademark() throws {
    let options = AboutPanel.options(version: "Version 0.2.1 (dev 72f6a48)")
    #expect(options[.applicationVersion] as? String == "0.2.1 (dev 72f6a48)")
    #expect(options[.version] as? String == "", "no second version in parentheses")
    let credits = try #require(options[.credits] as? NSAttributedString).string
    #expect(credits.contains("MathType is a trademark of WIRIS."))
    #expect(credits.contains("not connected with, or endorsed by, WIRIS"))
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let notice = try String(contentsOf: root.appending(path: "NOTICE"), encoding: .utf8)
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(notice.contains(credits))
}

@MainActor
@Test(.noVisibleWindows) func helpItemsDoTheirOneThingOnlyWhenChosen() async {
    let env = FakeSupportEnv()
    let support = SupportActions(environment: env, version: "Version 0.1.0", inputs: { inputs() }, logLines: { ["[app] x"] })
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
}

@MainActor
@Test(.noVisibleWindows) func theHelpMenuHasTheSupportItems() throws {
    let help = try #require(MainMenu.make().item(withTitle: "Help")?.submenu)
    #expect(help.items.map(\.title) == ["\(AppInfo.name) Help", "Report a Bug…", "Copy Diagnostics…"])
    #expect(help.items.allSatisfy { $0.action != nil })
}

/// #328: the telemetry state with its reasons, the session and install IDs (kept whole: a UUID
/// is not taken for a key), the event tap state and the MetricKit summaries; a key-like value
/// still comes out redacted.
@Test(.noVisibleWindows) func theReportHasTelemetryIDsTapAndMetricKit() {
    var i = inputs()
    i.telemetry = "off (no_destination, no_consent)"
    i.sessionID = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
    i.installID = "0E984725-C51C-4BF4-9960-E1C80E27ABA0"
    i.eventTap = "ready"
    i.crashReports = { ["2026-12-21 21:00 UTC: hang, 2500 ms, app 0.1.0, 3 frames of ours"] }
    let text = DiagnosticsReport.make(i, logLines: ["x-honeycomb-team: FAKEVALUEFORTEST"])
    #expect(text.contains("Telemetry: off (no_destination, no_consent)"))
    #expect(text.contains("Session ID: 6F9619FF-8B86-D011-B42D-00C04FC964FF"))
    #expect(text.contains("Install ID: 0E984725-C51C-4BF4-9960-E1C80E27ABA0"))
    #expect(text.contains("Key hold (event tap): ready"))
    #expect(text.contains("### Crash and hang reports from macOS (1)") && text.contains("hang, 2500 ms"))
    #expect(!text.contains("FAKEVALUEFORTEST"), "an ingest key header in a log line is redacted")
}

/// #509: a short user or host name is also a part of other words. Only the whole word is the name.
@Test(.noVisibleWindows) func aShortUserNameIsNotTakenOutOfOtherWords() {
    let r = Redactor(home: "/Users/tim", user: "tim", host: "mac")
    #expect(r.redact("time, sentiment, tim, tim_x /Users/tim/a file:///Volumes/tim/b")
            == "time, sentiment, <user>, <user>_x ~/a file:///Volumes/<user>/b")
    #expect(r.redact("macOS on mac, mac.local") == "macOS on <host>, <host>.local")
    // A name in letters that are not ASCII, and one with characters that a regular expression reads.
    #expect(Redactor(home: "", user: "\u{5D3}\u{5DF}", host: "").redact("\u{5D3}\u{5DF} a\u{5D3}\u{5DF}") == "<user> a\u{5D3}\u{5DF}")
    #expect(Redactor(home: "", user: "a.b", host: "").redact("a.b axb") == "<user> axb")
    // A long name is taken out in each place, also joined to other letters.
    #expect(Redactor(home: "", user: "someone", host: "").redact("someones-mac") == "<user>s-mac")
}

/// The redactor keeps a UUID but still takes out a long key-like run.
@Test(.noVisibleWindows) func aUUIDIsNotAKey() {
    let r = Redactor(home: "/Users/someone", user: "someone", host: "mac.local")
    #expect(r.redact("id 6F9619FF-8B86-D011-B42D-00C04FC964FF") == "id 6F9619FF-8B86-D011-B42D-00C04FC964FF")
    #expect(r.redact("k AbCdEfGhIjKlMnOpQrStUvWxYz0123456789") == "k <redacted>")
}
