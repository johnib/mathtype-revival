import Diagnostics
import Foundation
import Testing
@testable import Telemetry

// #316: the consent question and the Privacy switch, through the real gate and exporter. The
// requests go to the in-process `Stub` (ExporterTests.swift) at 127.0.0.1: nothing leaves this
// Mac. The gate is built as in a release with a key and no other switch off (not "under test"),
// so only consent decides.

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

/// No request before consent, none after "Do Not Share"; after "Share", the requests go
/// (and the first says the user said yes).
@MainActor
@Test func nothingIsSentBeforeConsentOrAfterDoNotShare() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    let c = rig.controller()
    #expect(c.offReasons == [.noConsent])
    #expect(c.shouldAsk)
    #expect(c.sink is NoopSink)
    await recordAndSend(c)
    #expect(rig.stub.requests.isEmpty, "a request before consent")

    await c.setConsent(false) // Do Not Share
    #expect(c.sink is NoopSink)
    #expect(!c.shouldAsk, "asked once")
    await recordAndSend(c)
    #expect(rig.stub.requests.isEmpty, "a request after Do Not Share (the no itself included)")

    // The same rig sends once the user says yes: the stub would have seen the requests.
    await c.setConsent(true)
    #expect(c.sink.isEnabled)
    await recordAndSend(c)
    let logs = rig.stub.requests.filter { $0.url.lastPathComponent == "logs" }.map { String(decoding: $0.body, as: UTF8.self) }
    #expect(logs.contains { $0.contains("mtr.telemetry.enabled") })
    #expect(rig.stub.requests.allSatisfy { $0.url.host == "127.0.0.1" })
}

/// A no is remembered: a new start does not ask again. A new kind of data (a higher
/// question version) asks again.
@MainActor
@Test func theQuestionIsAskedOnceUntilANewKindOfData() async {
    let rig = Rig()
    defer { rig.cleanUp() }
    await rig.controller().setConsent(false)
    #expect(!rig.controller().shouldAsk)
    TelemetryConsent(version: TelemetryConsent.currentVersion - 1, allowed: true).save(rig.defaults)
    #expect(rig.controller().shouldAsk)
    #expect(!rig.controller().consentGiven, "a yes to older data is not a yes")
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

/// A hard off (the MTRTelemetryDisabled default, no key, OTEL_SDK_DISABLED): the question
/// is not asked, and the Privacy dialog can say why.
@MainActor
@Test func aHardOffIsNotAskedAndHasItsReason() {
    let rig = Rig()
    defer { rig.cleanUp() }
    rig.defaults.set(true, forKey: SendGate.disabledKey)
    let managed = rig.controller()
    #expect(!managed.shouldAsk)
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
