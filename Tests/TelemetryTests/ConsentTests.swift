// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation
import Testing
@testable import Telemetry

// #316: the telemetry notice and the Privacy switch, through the real gate and exporter. The
// requests go to the in-process `Stub` (ExporterTests.swift) at 127.0.0.1: nothing leaves this
// Mac. The gate is built as in a release with a key and no other switch off (not "under test"),
// so only the user's choice decides.

@MainActor
private final class Rig {
    let id: String
    let stub: Stub.Test
    let folder = FileManager.default.temporaryDirectory.appending(path: "mtr-consent-\(UUID().uuidString)")
    let defaultsDir = FileManager.default.temporaryDirectory.appending(path: "MTRTests.\(UUID().uuidString)")
    let defaults: UserDefaults
    var info: [String: Any] = ["MTRHoneycombIngestKey": "secret-key-123", "CFBundleShortVersionString": "1.0.0"]
    var env: [String: String]

    init() {
        (id, stub) = Stub.register()
        try? FileManager.default.createDirectory(at: defaultsDir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: defaultsDir.appending(path: "settings").path)!
        env = ["OTEL_EXPORTER_OTLP_ENDPOINT": "http://127.0.0.1:9/\(id)",
               "OTEL_EXPORTER_OTLP_HEADERS": "x-honeycomb-team=secret-key-123"]
    }

    func controller() -> TelemetryController {
        TelemetryController(info: info, env: env, defaults: defaults, underTest: false, protocols: [Stub.self], folder: folder)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: defaultsDir.appending(path: "settings").path)
        try? FileManager.default.removeItem(at: defaultsDir)
    }
}

/// Records a few events and spans in `c`'s sink, then sends what its exporter has (if any).
@MainActor
private func recordAndSend(_ c: TelemetryController) async {
    Telemetry.$sinkOverride.withValue(c.sink) {
        Telemetry.record(.appLaunch)
        Telemetry.record(.appActiveDay)
    }
    Flow.$sinkOverride.withValue(c.sink) { Flow.begin(.commit).end() }
    Telemetry.flush()
    guard let e = (c.sink as? ExporterSink)?.exporter else { return }
    // The sink hands items to the exporter in a task: wait until they are there.
    for _ in 0..<500 where await e.buffer.count < 3 { try? await Task.sleep(for: .milliseconds(2)) }
    _ = await e.flush()
}

/// On by default: the requests go before any choice. After "Turn Off", none goes (the no
/// itself included). After a yes in Privacy settings they go again, and one says so.
@MainActor
@Test func itSendsByDefaultAndNothingAfterTurnOff() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    #expect(c.offReasons.isEmpty)
    #expect(c.shouldNotify)
    #expect(c.sink.isEnabled)
    await recordAndSend(c)
    let before = rig.stub.requests.count
    #expect(before > 0, "on by default")

    await c.setConsent(false) // Turn Off
    #expect(c.sink is NoopSink)
    #expect(!c.shouldNotify, "no notice after a no")
    await recordAndSend(c)
    #expect(rig.stub.requests.count == before, "a request after Turn Off (the no itself included)")

    await c.setConsent(true)
    #expect(c.sink.isEnabled)
    await recordAndSend(c)
    let logs = rig.stub.requests.filter { $0.url.lastPathComponent == "logs" }.map { String(decoding: $0.body, as: UTF8.self) }
    #expect(logs.contains { $0.contains("mtr.telemetry.enabled") })
    #expect(rig.stub.requests.allSatisfy { $0.url.host == "127.0.0.1" })
}

/// The notice shows once. A new kind of data (a higher version) shows it again to those who
/// share. A no stays a no in every later version, with no notice.
@MainActor
@Test func theNoticeShowsOnceAndANoStaysANo() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    await rig.controller().setConsent(true) // Keep On
    #expect(!rig.controller().shouldNotify)
    let older = TelemetryConsent.currentVersion - 1
    TelemetryConsent(version: older, allowed: true).save(rig.defaults)
    #expect(rig.controller().shouldNotify && rig.controller().consentGiven)
    TelemetryConsent(version: older, allowed: false).save(rig.defaults)
    #expect(!rig.controller().shouldNotify && !rig.controller().consentGiven, "a new version turned it on again")
}

/// Turning the switch off deletes the queue at once, memory and disk, and the next yes has a
/// new install ID.
@MainActor
@Test func turningConsentOffDeletesTheQueue() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503) // nothing goes: it all waits in the queue
    let c = rig.controller()
    await c.setConsent(true)
    let e = try #require((c.sink as? ExporterSink)?.exporter)
    await recordAndSend(c)
    let queue = await e.queueURL
    #expect(FileManager.default.fileExists(atPath: queue.path))
    #expect(await !e.buffer.isEmpty)
    let id = TelemetryIDs.installID(rig.defaults)
    await c.setConsent(false)
    #expect(!FileManager.default.fileExists(atPath: queue.path), "the queue file is still there")
    #expect(await e.buffer.isEmpty)
    #expect(c.sink is NoopSink)
    #expect(TelemetryIDs.installID(rig.defaults) != id)
}

/// A hard off (the MTRTelemetryDisabled default, no key, OTEL_SDK_DISABLED): the notice
/// does not show, and the Privacy dialog can say why.
@MainActor
@Test func aHardOffIsNotAskedAndHasItsReason() {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.defaults.set(true, forKey: SendGate.disabledKey)
    let managed = rig.controller()
    #expect(!managed.shouldNotify)
    #expect(managed.hardOff == .disabledByDefault)
    #expect(managed.hardOff?.userText?.hasPrefix("Turned off by your administrator") == true)
    rig.defaults.removeObject(forKey: SendGate.disabledKey)
    rig.info = [:]
    rig.env = [:]
    #expect(rig.controller().hardOff?.userText == "Not in this build")
    rig.env = ["OTEL_SDK_DISABLED": "true", "OTEL_EXPORTER_OTLP_ENDPOINT": "http://127.0.0.1:9/x"]
    #expect(rig.controller().hardOff?.userText == "Turned off by OTEL_SDK_DISABLED")
    #expect(TelemetryOff.noConsent.userText == nil)
}

/// Show Data Sent gets the request bodies byte for byte, as the endpoint got them.
@MainActor
@Test func theDataSentAreTheRequestBodies() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    await c.setConsent(true)
    await recordAndSend(c)
    let (sent, queued) = await c.dataSent()
    #expect(!sent.isEmpty)
    #expect(sent == rig.stub.requests.map(\.body))
    #expect(queued.isEmpty)
}

/// The notice is not modal: the user can turn telemetry off in Privacy settings while it is
/// open. Closing it afterwards must not turn telemetry on again.
@MainActor
@Test func closingTheNoticeAfterTurnOffKeepsItOff() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    #expect(c.shouldNotify)
    await c.setConsent(false) // Privacy settings, with the notice open
    c.acknowledgeNotice() // the notice closes
    #expect(!c.consentGiven && c.sink is NoopSink)
    #expect(!rig.controller().consentGiven, "the next start turned it on again")
}

/// Keep On, or closing the notice: telemetry goes on, the notice does not come back, and no
/// event says that the user turned it on.
@MainActor
@Test func theNoticeIsRememberedWithoutAnEvent() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    c.acknowledgeNotice()
    #expect(c.sink.isEnabled && !c.shouldNotify && !rig.controller().shouldNotify)
    await recordAndSend(c)
    let bodies = rig.stub.requests.map { String(decoding: $0.body, as: UTF8.self) }
    #expect(!bodies.isEmpty && !bodies.contains { $0.contains("mtr.telemetry.enabled") })
}

/// A stored choice that cannot be read is a no, not the default.
@Test func aDamagedChoiceIsANo() {
    let dir = FileManager.default.temporaryDirectory.appending(path: "MTRTests.\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let suite = dir.appending(path: "settings").path
    let d = UserDefaults(suiteName: suite)!
    defer { UserDefaults().removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: dir) }
    #expect(TelemetryConsent.isGiven(d) && TelemetryConsent.needsNotice(d))
    d.set(["allowed": false], forKey: TelemetryConsent.key)
    #expect(!TelemetryConsent.isGiven(d) && !TelemetryConsent.needsNotice(d))
    d.set("?", forKey: TelemetryConsent.key)
    #expect(!TelemetryConsent.isGiven(d) && !TelemetryConsent.needsNotice(d))
}

/// Turn Off while the traces request is on its way: the logs request does not follow, and the
/// queue file does not come back.
@MainActor
@Test func turnOffInTheMiddleOfASendStopsTheRest() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    let e = try #require((c.sink as? ExporterSink)?.exporter)
    rig.stub.lock.withLock {
        rig.stub.onRequest = { _ in
            let closed = DispatchSemaphore(value: 0)
            Task.detached { await e.close(); closed.signal() }
            closed.wait()
        }
    }
    let queue = await e.queueURL
    await recordAndSend(c)
    #expect(rig.stub.requests.map(\.url.lastPathComponent) == ["traces"])
    #expect(!FileManager.default.fileExists(atPath: queue.path))
}

/// The string value of resource attribute `key` in a request body.
private func resourceValue(_ key: String, in body: Data) -> String? {
    let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    let list = (root?["resourceLogs"] ?? root?["resourceSpans"]) as? [[String: Any]]
    let attributes = (list?.first?["resource"] as? [String: Any])?["attributes"] as? [[String: Any]]
    let value = attributes?.first { $0["key"] as? String == key }?["value"] as? [String: Any]
    return value?["stringValue"] as? String
}

/// The files in the telemetry folder.
@MainActor
private func queueFiles(_ rig: Rig) -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: rig.folder.path)) ?? []
}

/// #508: Reset ID joins nothing. The events that wait are deleted, and no ID of a request before the
/// reset is in a request after it: not the install ID, and not the ID of this launch.
@MainActor
@Test func resetIDDeletesWhatWaitsAndJoinsNoIDs() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    await recordAndSend(c)
    let before = rig.stub.requests
    #expect(before.count == 2)
    let old = try #require((c.sink as? ExporterSink)?.exporter)
    await old.add([ExportItem(event: TelemetryRecord(event: .hotkeyRegisterFailed, attributes: [:], time: Date()))])
    #expect(queueFiles(rig).count == 1)

    await c.resetInstallID()
    #expect(queueFiles(rig).isEmpty)
    _ = await old.flush() // for example the timer, or the wake of the Mac
    #expect(c.sink.isEnabled)
    await recordAndSend(c)
    let after = rig.stub.requests.dropFirst(before.count)
    #expect(after.count == 2)
    for key in ["mtr.install.id", "service.instance.id"] {
        let a = Set(before.map { resourceValue(key, in: $0.body) }), b = Set(after.map { resourceValue(key, in: $0.body) })
        #expect(a.count == 1 && b.count == 1 && !a.contains(nil) && !b.contains(nil), "\(key)")
        #expect(a.isDisjoint(with: b), "\(key) joins the requests before and after Reset ID")
    }
    #expect(!rig.stub.requests.contains { String(decoding: $0.body, as: UTF8.self).contains("hotkey") }, "a waiting event went out")
}

/// #508: a flow or an event from before the reset, that ends after it, does not go out either.
@MainActor
@Test func whatBeganBeforeResetIDDoesNotGoOutAfterIt() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    let old = c.sink
    let flow = Flow.$sinkOverride.withValue(old) { Flow.begin(.commit) }
    Telemetry.$sinkOverride.withValue(old) { Telemetry.record(.appLaunch) }
    await c.resetInstallID()
    flow.end()
    Telemetry.flush()
    let e = try #require((old as? ExporterSink)?.exporter)
    await e.add([ExportItem(event: TelemetryRecord(event: .appLaunch, attributes: [:], time: Date()))])
    _ = await e.flush()
    #expect(await e.buffer.isEmpty)
    #expect(rig.stub.requests.isEmpty)
    #expect(queueFiles(rig).isEmpty)
}

/// #508: Reset ID while a request is on its way, and the server says "later": the event does not come
/// back to the queue, with the old ID or the new one.
@MainActor
@Test func resetIDDuringASendDoesNotKeepTheEvents() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.stub.answer(503)
    let c = rig.controller()
    let old = try #require((c.sink as? ExporterSink)?.exporter)
    rig.stub.onRequest = { _ in
        let reset = DispatchSemaphore(value: 0)
        Task { @MainActor in await c.resetInstallID(); reset.signal() }
        reset.wait()
    }
    await old.add([ExportItem(event: TelemetryRecord(event: .appLaunch, attributes: [:], time: Date()))])
    _ = await old.flush()
    #expect(rig.stub.requests.count == 1)
    #expect(await old.buffer.isEmpty)
    #expect(queueFiles(rig).isEmpty)
    let new = try #require((c.sink as? ExporterSink)?.exporter)
    await new.load()
    #expect(await new.buffer.isEmpty)
}

/// #508: Turn Off directly after Reset ID wins.
@MainActor
@Test func turnOffDuringResetIDStaysOff() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    async let reset: Void = c.resetInstallID()
    async let off: Void = c.setConsent(false)
    _ = await (reset, off)
    #expect(c.sink is NoopSink)
}

/// #508: Show Data Sent lists the last requests, also those from before Reset ID and Turn Off.
@MainActor
@Test func theDataSentStayInTheListAfterResetIDAndTurnOff() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    await recordAndSend(c)
    await c.resetInstallID()
    #expect(await c.dataSent().sent == rig.stub.requests.map(\.body))
    await recordAndSend(c)
    await c.setConsent(false)
    #expect(rig.stub.requests.count == 4)
    #expect(await c.dataSent().sent == rig.stub.requests.map(\.body))
}

/// Off and on again is a new start too: the ID of this launch changes with the install ID.
@MainActor
@Test func offAndOnAgainChangesTheIDOfThisLaunch() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    let old = TelemetryIDs.instanceID
    await c.setConsent(false)
    await c.setConsent(true)
    #expect(TelemetryIDs.instanceID != old)
}

/// #508: the app quit before Turn Off deleted the queue, or another switch keeps telemetry off: the
/// next launch deletes what waits.
@MainActor
@Test func aLaunchWithTelemetryOffDeletesTheQueue() async throws {
    let rig = Rig()
    defer { rig.cleanUp() }
    try FileManager.default.createDirectory(at: rig.folder, withIntermediateDirectories: true)
    try Data("{}\n".utf8).write(to: rig.folder.appending(path: "queue-X.jsonl"))
    TelemetryConsent(allowed: false).save(rig.defaults)
    #expect(rig.controller().sink is NoopSink)
    #expect(queueFiles(rig).isEmpty)
}
