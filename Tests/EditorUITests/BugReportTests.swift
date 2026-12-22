// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import EditorUI

// #371: Report a Bug sends the report to the relay after the user presses Send. The user never
// sees or needs GitHub. If the relay cannot be reached, the report waits in a local queue and is
// sent later. Tests use a fake relay; nothing goes over the network unless MTR_RELAY_URL is set.

private func inputs() -> DiagnosticsReport.Inputs {
    DiagnosticsReport.Inputs(
        appVersion: "0.1.0", build: "401", commit: "abc1234", bundleID: "dev.barazany.mathtyperevival",
        signature: "developer-id", buildKind: "release", macOS: "27.3.0", arch: "arm64",
        pagesVersion: "16.0", pagesLanguage: "en", pagesRunning: true, accessibility: true,
        hotKey: "registered", lastErrorReference: "MTR-401", fastInsert: false)
}

private let install = "8F14E45F-CEEA-467F-A0E6-35B1B6E5C2A1"
private let redactor = Redactor(home: "/Users/jdoe", user: "jdoe", host: "jdoe-mbp.local")

private func report(_ what: String = "Cmd+E did nothing", diagnostics: String = "## diagnostics") -> BugReport {
    BugReport.make(whatHappened: what, email: "someone@example.com", diagnostics: diagnostics,
                   inputs: inputs(), installID: install, redactor: redactor)
}

/// A fake relay: answers with the next number, or throws the queued errors first.
final class FakeRelay: ReportTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _bodies: [Data] = []
    private var errors: [ReportSendError]
    private var next: Int
    init(errors: [ReportSendError] = [], first: Int = 42) { self.errors = errors; next = first }
    var bodies: [Data] { lock.withLock { _bodies } }
    func failNext(_ e: [ReportSendError]) { lock.withLock { errors = e } }
    func send(_ body: Data) async throws -> Int {
        try lock.withLock {
            _bodies.append(body)
            if !errors.isEmpty { throw errors.removeFirst() }
            next += 1
            return next - 1
        }
    }
}

private func tempDir() -> URL {
    let d = FileManager.default.temporaryDirectory.appending(path: "mtr-reports-\(UUID().uuidString)")
    return d
}

private func queued(_ dir: URL) -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "json" }
}

@Test(.noVisibleWindows) func theReportHasOnlyTheRelaysFieldsAndIsRedactedAndCapped() throws {
    let r = report("crash reading /Users/jdoe/Documents/thesis.pages, token: abc123def",
                   diagnostics: "[open] /Users/jdoe/x\n" + String(repeating: "y", count: 60_000))
    let data = try r.encoded()
    #expect(data.count <= BugReport.maxEncodedBytes)
    let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    // The relay's schema (relay/src/relay.js FIELDS).
    #expect(Set(object.keys) == ["schema", "id", "installID", "createdAt", "whatHappened", "email",
                                 "appVersion", "build", "macOS", "pagesVersion", "lastError", "diagnostics"])
    #expect(object["schema"] as? Int == 1)
    #expect(r.whatHappened.contains("~/Documents/thesis.pages"))
    #expect(!r.whatHappened.contains("jdoe") && !r.whatHappened.contains("abc123def"))
    #expect(!r.diagnostics.contains("/Users/jdoe"))
    #expect(r.diagnostics.count <= BugReport.maxDiagnostics)
    #expect(r.email == "someone@example.com", "the email is the user's own choice: not redacted")
    #expect(r.lastError == "MTR-401" && r.appVersion == "0.1.0" && r.build == "401")
    #expect(UUID(uuidString: r.id) != nil)
    let long = report(String(repeating: "word ", count: 2000))
    #expect(long.whatHappened.count == BugReport.maxWhatHappened)
    #expect(report().email != nil)
    let noEmail = BugReport.make(whatHappened: "x", email: "  ", diagnostics: "d", inputs: inputs(),
                                 installID: install, redactor: redactor)
    #expect(noEmail.email == nil)
}

@Test(.noVisibleWindows) func aSentReportReturnsItsNumberAndLeavesNothingQueued() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let relay = FakeRelay()
    let outbox = ReportOutbox(directory: dir, transport: relay)
    #expect(await outbox.submit(report()) == .sent(42))
    #expect(relay.bodies.count == 1)
    #expect(queued(dir).isEmpty)
}

@Test(.noVisibleWindows) func offlineReportsWaitInTheQueueAndAreSentLater() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let relay = FakeRelay(errors: [.network, .retry(503)])
    let outbox = ReportOutbox(directory: dir, transport: relay)
    #expect(await outbox.submit(report("first")) == .queued)
    #expect(queued(dir).count == 1)
    // The queued file holds the redacted report, nothing more.
    let saved = try String(contentsOf: try #require(queued(dir).first), encoding: .utf8)
    #expect(!saved.contains("/Users/jdoe"))
    // Still failing: stays queued, in order.
    #expect(await outbox.flush() == [])
    #expect(queued(dir).count == 1)
    #expect(await outbox.submit(report("second")) == .sent(42), "a new report goes first")
    #expect(await outbox.flush() == [43])
    #expect(queued(dir).isEmpty)
    #expect(await outbox.pendingCount() == 0)
}

/// A relay whose first answer waits until another part of the test has run.
private final class SlowRelay: ReportTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _bodies: [Data] = []
    var bodies: [Data] { lock.withLock { _bodies } }
    /// Runs during the first send.
    nonisolated(unsafe) var during: (() async -> Void)?
    func send(_ body: Data) async throws -> Int {
        let n = lock.withLock { _bodies.append(body); return _bodies.count }
        if n == 1 { await during?() }
        return 41 + n
    }
}

/// #511: the send at launch, the one every 30 minutes and the one after a new report can overlap.
/// Each waiting report goes out one time, and the next send still works.
@Test(.noVisibleWindows) func twoSendsAtOnceSendAQueuedReportOneTime() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let offline = ReportOutbox(directory: dir, transport: FakeRelay(errors: [.network, .network]))
    #expect(await offline.submit(report("first")) == .queued)
    #expect(await offline.submit(report("second")) == .queued)
    let relay = SlowRelay()
    let outbox = ReportOutbox(directory: dir, transport: relay)
    relay.during = { #expect(await outbox.flush() == [], "the send that runs has them") }
    #expect(await outbox.flush() == [42, 43])
    let sent = try relay.bodies.map { try JSONDecoder().decode(BugReport.self, from: $0).whatHappened }
    #expect(sent == ["first", "second"])
    #expect(queued(dir).isEmpty)
    // The next send is not blocked by the one before.
    #expect(await ReportOutbox(directory: dir, transport: FakeRelay(errors: [.network])).submit(report("third")) == .queued)
    #expect(await outbox.flush() == [44])
}

@Test(.noVisibleWindows) func aRefusedReportIsNotQueued() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let relay = FakeRelay(errors: [.rejected(400)])
    let outbox = ReportOutbox(directory: dir, transport: relay)
    #expect(await outbox.submit(report()) == .refused)
    #expect(queued(dir).isEmpty)
    // A queued report the relay later refuses is not sent again, and the next one still goes.
    relay.failNext([.network, .network])
    #expect(await outbox.submit(report("a")) == .queued)
    #expect(await outbox.submit(report("b")) == .queued)
    relay.failNext([.rejected(422)])
    #expect(await outbox.flush() == [42])
    #expect(queued(dir).isEmpty)
    #expect(await outbox.flush() == [])
    #expect(relay.bodies.count == 5, "no other send of the refused one")
    #expect(await outbox.nextRefused()?.report.whatHappened == "a")
}

@Test(.noVisibleWindows) func theQueueKeepsAtMostItsLimit() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let relay = FakeRelay(errors: Array(repeating: .network, count: 40))
    let outbox = ReportOutbox(directory: dir, transport: relay, limit: 5)
    for i in 0..<8 { #expect(await outbox.submit(report("r\(i)")) == .queued) }
    #expect(queued(dir).count == 5)
    relay.failNext([])
    let sent = await outbox.flush()
    #expect(sent.count == 5)
    // The newest five were kept, sent oldest first.
    let texts = try relay.bodies.suffix(5).map { try JSONDecoder().decode(BugReport.self, from: $0).whatHappened }
    #expect(texts == ["r3", "r4", "r5", "r6", "r7"], "\(texts)")
}

@Test(.noVisibleWindows) func theRelayRepliesMapToSentRetryOrRefused() throws {
    #expect(try RelayTransport.number(status: 201, data: Data(#"{"number":7}"#.utf8)) == 7)
    for (status, expected) in [(429, ReportSendError.retry(429)), (502, .retry(502)), (503, .retry(503)),
                               (400, .rejected(400)), (413, .rejected(413)), (404, .rejected(404))] {
        #expect(throws: expected) { try RelayTransport.number(status: status, data: Data()) }
    }
    #expect(throws: ReportSendError.badReply) { try RelayTransport.number(status: 201, data: Data("x".utf8)) }
    #expect(ReportSendError.rejected(400).retryable == false)
    #expect(ReportSendError.network.retryable && ReportSendError.notConfigured.retryable)
}

@Test(.noVisibleWindows) func withoutAnEndpointTheReportWaits() async throws {
    let t = RelayTransport(endpoint: nil)
    await #expect(throws: ReportSendError.notConfigured) { try await t.send(Data()) }
    #expect(RelayTransport.endpoint(info: ["MTRReportEndpoint": "https://r.example/report"])?.absoluteString
            == "https://r.example/report")
    #expect(RelayTransport.endpoint(info: ["MTRReportEndpoint": "http://r.example/report"]) == nil, "https only")
    #expect(RelayTransport.endpoint(info: [:]) == nil)
}

/// The owner's rule: the user never sees GitHub.
@MainActor
@Test(.noVisibleWindows) func noWordOfGitHubInWhatTheUserSees() {
    let seen = [ReportMessages.sent(12), ReportMessages.queued, ReportMessages.refused, ReportMessages.notSaved,
                ReportMessages.refusedLater, ReportMessages.refusedTitle, ReportMessages.formTitle, ReportMessages.formText, ReportMessages.whatLabel,
                ReportMessages.emailLabel, ReportMessages.diagnosticsLabel, ReportMessages.send,
                SupportActions.reportBugTitle]
    for s in seen {
        #expect(!s.localizedCaseInsensitiveContains("github") && !s.localizedCaseInsensitiveContains("issue"), "\(s)")
    }
    #expect(ReportMessages.sent(12) == "Thank you. Report #12 was sent.")
    #expect(ReportMessages.queued == "Your report will be sent when you are online.")
}

@Test(.ownDefaults, .noVisibleWindows) func theInstallIDIsMadeOnceAndKept() {
    let d = testDefaults("install")
    let a = ReportIdentity.installID(defaults: d)
    #expect(UUID(uuidString: a) != nil)
    #expect(ReportIdentity.installID(defaults: d) == a)
}

final class FakeReportEnv: SupportEnvironment {
    var opened: [URL] = []
    var clipboard: String?
    var formAnswer: ReportForm?
    var formShownWith: String?
    var told: [String] = []
    func open(_ url: URL) { opened.append(url) }
    func copy(_ text: String) { clipboard = text }
    func preview(_ text: String) -> String? { text }
    /// Runs in place of `formAnswer`: what the form shows, and the answer.
    var form: ((ReportForm, String?) -> ReportForm?)?
    func reportForm(_ start: ReportForm, problem: String?) -> ReportForm? {
        formShownWith = start.diagnostics
        return form.map { $0(start, problem) } ?? formAnswer
    }
    func tell(_ message: String) { told.append(message) }
}

/// A report ends in the public bug list: the form has no telemetry install ID (PRIVACY.md).
@MainActor
@Test(.noVisibleWindows) func theReportFormHasNoTelemetryInstallID() async {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let env = FakeReportEnv()
    let id = "0E984725-C51C-4BF4-9960-E1C80E27ABA0"
    let support = SupportActions(environment: env, version: "Version 0.1.0", inputs: { var i = inputs(); i.installID = id; return i },
                                 logLines: { [] }, outbox: ReportOutbox(directory: dir, transport: FakeRelay()),
                                 installID: { install })
    await support.reportBug()
    #expect(env.formShownWith?.contains(id) == false)
    #expect(await support.text().contains(id), "Copy Diagnostics keeps it: the user sees where it goes")
}

@MainActor
@Test(.noVisibleWindows) func reportABugSendsOnlyAfterSendAndSaysThankYou() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let relay = FakeRelay()
    let env = FakeReportEnv()
    let support = SupportActions(environment: env, version: "Version 0.1.0", inputs: { inputs() }, logLines: { ["[app] x"] },
                                 outbox: ReportOutbox(directory: dir, transport: relay),
                                 installID: { install })
    // Cancel: nothing sent, nothing said.
    await support.reportBug()
    #expect(env.formShownWith?.contains("MTR-401") == true, "the form shows the diagnostics")
    #expect(relay.bodies.isEmpty && env.told.isEmpty)
    // Send.
    env.formAnswer = ReportForm(whatHappened: "It froze", email: "", diagnostics: "edited diagnostics")
    await support.reportBug()
    let sent = try JSONDecoder().decode(BugReport.self, from: try #require(relay.bodies.first))
    #expect(sent.whatHappened == "It froze" && sent.diagnostics == "edited diagnostics" && sent.email == nil)
    #expect(sent.installID == install)
    #expect(env.told == ["Thank you. Report #42 was sent."])
    #expect(env.opened.isEmpty && env.clipboard == nil, "no browser, no clipboard")
    // Offline: the user hears it will be sent later.
    relay.failNext([.network])
    await support.reportBug()
    #expect(env.told.last == ReportMessages.queued)
}

/// #549: a folder that cannot be written, as with a full disk. Here a file is in its place.
@Test(.noVisibleWindows) func aReportThatCannotBeSavedIsNotCalledQueued() async throws {
    let file = tempDir()
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("x".utf8).write(to: file)
    let relay = FakeRelay(errors: [.network, .notConfigured])
    for directory in [file, file.appending(path: "Reports")] {
        let outbox = ReportOutbox(directory: directory, transport: relay)
        #expect(await outbox.submit(report()) == .notSaved)
        #expect(await outbox.pendingCount() == 0)
    }
    #expect(await ReportOutbox(directory: file, transport: relay).submit(report()) == .sent(42), "a send needs no folder")
}

/// The form is back with all that the user typed, and says why. The next Send can work.
@MainActor
@Test(.noVisibleWindows) func theFormKeepsAReportThatIsNotSentAndNotSaved() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    try Data("x".utf8).write(to: dir)
    let relay = FakeRelay(errors: [.network, .network, .network])
    let env = FakeReportEnv()
    let support = SupportActions(environment: env, version: "Version 0.1.0", inputs: { inputs() }, logLines: { ["[app] x"] },
                                 outbox: ReportOutbox(directory: dir, transport: relay), installID: { install })
    let typed = ReportForm(whatHappened: "It froze in /Users/me", email: "me@example.com", diagnostics: "edited")
    var shown: [(ReportForm, String?)] = []
    env.form = { start, problem in
        shown.append((start, problem))
        if shown.count == 1 { return typed }
        if shown.count == 3 { try? FileManager.default.removeItem(at: dir) } // the user made room on the disk
        return start
    }
    await support.reportBug()
    #expect(shown.map(\.1) == [nil, ReportMessages.notSaved, ReportMessages.notSaved])
    #expect(shown.dropFirst().map(\.0) == [typed, typed])
    #expect(env.told == [ReportMessages.queued] && queued(dir).count == 1, "one message, and it is true")
    // Cancel ends it.
    try FileManager.default.removeItem(at: dir)
    try Data("x".utf8).write(to: dir)
    relay.failNext([.network])
    shown = []
    env.form = { start, problem in
        shown.append((start, problem))
        return shown.count == 1 ? typed : nil
    }
    await support.reportBug()
    #expect(shown.count == 2 && env.told.count == 1 && relay.bodies.count == 4)
}

/// #557: the same for a report that is refused. Nothing goes out again until the user presses Send.
@MainActor
@Test(.noVisibleWindows) func theFormKeepsAReportThatIsRefused() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let relay = FakeRelay(errors: [.rejected(400), .rejected(413)])
    let env = FakeReportEnv()
    let support = SupportActions(environment: env, version: "Version 0.1.0", inputs: { inputs() }, logLines: { ["[app] x"] },
                                 outbox: ReportOutbox(directory: dir, transport: relay), installID: { install })
    let typed = ReportForm(whatHappened: "It froze", email: "me@example.com", diagnostics: "long")
    let changed = ReportForm(whatHappened: "It froze", email: "", diagnostics: "short")
    var shown: [(ReportForm, String?)] = [], sentBefore: [Int] = []
    env.form = { start, problem in
        shown.append((start, problem))
        sentBefore.append(relay.bodies.count)
        return shown.count == 1 ? typed : changed
    }
    await support.reportBug()
    #expect(shown.map(\.1) == [nil, ReportMessages.refused, ReportMessages.refused])
    #expect(shown.dropFirst().map(\.0) == [typed, changed])
    #expect(sentBefore == [0, 1, 2], "one send for each press")
    #expect(env.told == ["Thank you. Report #42 was sent."] && queued(dir).isEmpty)
    // Cancel ends it, with no other message.
    relay.failNext([.rejected(400)])
    shown = []
    env.form = { start, problem in
        shown.append((start, problem))
        return shown.count == 1 ? typed : nil
    }
    await support.reportBug()
    #expect(shown.count == 2 && env.told.count == 1 && relay.bodies.count == 4)
}

/// #615: a report waits for a connection, and is refused then. The menu says so, and the next form has its text.
@MainActor
@Test(.noVisibleWindows, arguments: [true, false]) func aReportThatIsRefusedLaterComesBackInTheForm(sendsAgain: Bool) async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let relay = FakeRelay(errors: [.network]), env = FakeReportEnv()
    func start() -> SupportActions { // also after a new start of the app
        SupportActions(environment: env, version: "Version 0.1.0", inputs: { inputs() }, logLines: { ["[app] x"] },
                       outbox: ReportOutbox(directory: dir, transport: relay), installID: { install })
    }
    let typed = ReportForm(whatHappened: "It froze", email: "me@example.com", diagnostics: "short")
    env.formAnswer = typed
    var support = start()
    await support.reportBug()
    #expect(env.told == [ReportMessages.queued])
    #expect(support.refusedItem.isHidden)
    relay.failNext([.rejected(400)])
    await support.sendWaitingReports()
    #expect(!support.refusedItem.isHidden)
    #expect(env.told.count == 1, "nothing takes the front")
    support = start()
    await support.sendWaitingReports()
    #expect(!support.refusedItem.isHidden)
    #expect(relay.bodies.count == 2, "not sent again")

    var shown: [(ReportForm, String?)] = []
    env.form = { start, problem in
        shown.append((start, problem))
        return sendsAgain ? start : nil
    }
    await support.reportBug()
    #expect(shown.map(\.0) == [typed])
    #expect(shown.map(\.1) == [ReportMessages.refusedLater])
    #expect(env.told.count == (sendsAgain ? 2 : 1))
    #expect(relay.bodies.count == (sendsAgain ? 3 : 2))
    // The next form is a new one.
    #expect(support.refusedItem.isHidden)
    await support.reportBug()
    #expect(shown.last?.0.whatHappened == "" && shown.last?.1 == nil)
}

/// The real form has the text again, and the problem before its usual text.
@MainActor
@Test(.noVisibleWindows) func theRealFormShowsTheTextAndTheProblem() throws {
    let presenter = NoVisibleWindows.presenter
    let env = SystemSupportEnvironment(activate: {})
    let typed = ReportForm(whatHappened: "It froze", email: "me@example.com", diagnostics: "edited")
    let old = presenter.alertResponse
    presenter.alertResponse = .alertFirstButtonReturn
    defer { presenter.alertResponse = old }
    #expect(env.reportForm(typed, problem: ReportMessages.notSaved) == typed)
    #expect(presenter.alerts.last?.informativeText == ReportMessages.notSaved + "\n\n" + ReportMessages.formText)
    #expect(env.reportForm(typed, problem: nil) == typed)
    #expect(presenter.alerts.last?.informativeText == ReportMessages.formText)
}

/// The live check against `wrangler dev` (relay/): MTR_RELAY_URL=http://127.0.0.1:8787/report.
@Test(.noVisibleWindows, .enabled(if: ProcessInfo.processInfo.environment["MTR_RELAY_URL"] != nil))
func liveRelaySend() async throws {
    let url = try #require(URL(string: ProcessInfo.processInfo.environment["MTR_RELAY_URL"]!))
    let t = RelayTransport(endpoint: url)
    let n = try await t.send(try report("live check from the Swift test").encoded())
    #expect(n > 0)
}
