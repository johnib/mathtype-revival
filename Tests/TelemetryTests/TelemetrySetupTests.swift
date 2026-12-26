// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation
import Testing
@testable import Telemetry

/// A defaults suite of this test's own, in a temporary directory (as #269).
private func freshDefaults() -> (UserDefaults, URL) {
    let dir = FileManager.default.temporaryDirectory.appending(path: "MTRTests.\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return (UserDefaults(suiteName: dir.appending(path: "settings").path)!, dir)
}

private func cleanUp(_ d: UserDefaults, _ dir: URL) {
    UserDefaults().removePersistentDomain(forName: dir.appending(path: "settings").path)
    try? FileManager.default.removeItem(at: dir)
}

private let withKey = TelemetryConfig(info: ["MTRHoneycombIngestKey": "k-123"], env: [:])

private func reasons(_ config: TelemetryConfig = withKey, env: [String: String] = [:], disabled: Bool = false,
                     underTest: Bool = false, consent: Bool = true) -> [TelemetryOff] {
    SendGate.offReasons(config: config, env: env, disabledDefault: disabled, underTest: underTest, consent: consent)
}

/// #314: each off switch closes the gate on its own, and any one of them wins.
@Test func eachOffSwitchClosesTheGateAndAnyOneWins() {
    #expect(reasons().isEmpty, "key, consent and no switch: open")
    #expect(reasons(TelemetryConfig(info: [:], env: [:])) == [.noDestination])
    #expect(reasons(env: ["OTEL_SDK_DISABLED": "true"]) == [.otelSDKDisabled])
    #expect(reasons(env: ["OTEL_SDK_DISABLED": "TRUE"]) == [.otelSDKDisabled])
    #expect(reasons(env: ["DO_NOT_TRACK": "1"]) == [.doNotTrack])
    #expect(reasons(disabled: true) == [.disabledByDefault])
    #expect(reasons(underTest: true) == [.underTest])
    #expect(reasons(consent: false) == [.noConsent])
    // All at once: all of them, still off.
    #expect(Set(reasons(TelemetryConfig(info: [:], env: [:]), env: ["OTEL_SDK_DISABLED": "true", "DO_NOT_TRACK": "1"],
                        disabled: true, underTest: true, consent: false)) == Set(TelemetryOff.allCases))
}

/// Only the exact values turn a switch on (OTel: only "true").
@Test func onlyTheDocumentedValuesTurnASwitchOff() {
    #expect(reasons(env: ["OTEL_SDK_DISABLED": "1"]).isEmpty)
    #expect(reasons(env: ["OTEL_SDK_DISABLED": "false"]).isEmpty)
    #expect(reasons(env: ["DO_NOT_TRACK": "0"]).isEmpty)
}

/// With no key in the plist and no custom endpoint, nothing can send: the sink is NoopSink.
@MainActor
@Test func withNoKeyTheSinkIsTheNoopSink() {
    let (d, dir) = freshDefaults()
    defer { cleanUp(d, dir) }
    let off = Telemetry.install(info: [:], env: [:], defaults: d)
    #expect(off.contains(.noDestination))
    #expect(off.contains(.underTest))
    #expect(Telemetry.sink is NoopSink)
    #expect(!Telemetry.sink.isEnabled)
}

/// On by default: with a key and no choice of the user, only the test process keeps it off.
/// A no closes the gate.
@MainActor
@Test func aKeyAloneOpensTheGateAndANoClosesIt() {
    let (d, dir) = freshDefaults()
    defer { cleanUp(d, dir) }
    let info: [String: Any] = ["MTRHoneycombIngestKey": "k-123"]
    #expect(Telemetry.install(info: info, env: [:], defaults: d) == [.underTest])
    TelemetryConsent(allowed: false).save(d)
    #expect(Telemetry.install(info: info, env: [:], defaults: d) == [.underTest, .noConsent])
    #expect(Telemetry.sink is NoopSink)
}

/// The built-in key goes only to the default endpoint: a custom endpoint with no headers
/// gets no x-honeycomb-team.
@Test func aCustomEndpointNeverGetsTheBuiltInKey() {
    let info: [String: Any] = ["MTRHoneycombIngestKey": "k-123"]
    let custom = TelemetryConfig(info: info, env: ["OTEL_EXPORTER_OTLP_ENDPOINT": "https://collector.example:4318"])
    #expect(custom.endpoint.absoluteString == "https://collector.example:4318")
    #expect(custom.headers.isEmpty)
    #expect(custom.hasDestination)
    let customWithHeaders = TelemetryConfig(info: info, env: ["OTEL_EXPORTER_OTLP_ENDPOINT": "https://collector.example:4318",
                                                             "OTEL_EXPORTER_OTLP_HEADERS": "api-key=abc%3D1, x-team = t"])
    #expect(customWithHeaders.headers == ["api-key": "abc=1", "x-team": "t"])
    #expect(withKey.endpoint == TelemetryConfig.defaultEndpoint)
    #expect(withKey.headers == ["x-honeycomb-team": "k-123"])
    // Headers from the environment replace the built-in key's.
    let replaced = TelemetryConfig(info: info, env: ["OTEL_EXPORTER_OTLP_HEADERS": "x-honeycomb-team=mine"])
    #expect(replaced.headers == ["x-honeycomb-team": "mine"])
}

/// The resource has no host name, user name, command line or path.
@Test func theResourceNamesNoHostUserOrPath() {
    let (d, dir) = freshDefaults()
    defer { cleanUp(d, dir) }
    let attrs = TelemetryResource.attributes(build: BuildInfo(info: [:]), defaults: d)
    let keys = Set(attrs.map(\.key))
    for k in ["host.name", "user.name", "process.command_args", "process.executable.path", "host.id"] {
        #expect(!keys.contains(k), "\(k)")
    }
    #expect(keys == ["service.name", "service.version", "service.instance.id", "deployment.environment.name",
                     "os.type", "os.version", "host.arch", "device.model.identifier", "mtr.build", "mtr.commit", "mtr.channel",
                     "mtr.install.id", "mtr.install.age", "mtr.locale.language", "mtr.locale.region"])
    let values = attrs.map(\.value)
    let host = ProcessInfo.processInfo.hostName.components(separatedBy: ".").first ?? "?"
    for secret in [NSUserName(), NSFullUserName(), host, NSHomeDirectory()] where secret.count > 2 {
        #expect(!values.contains { $0.localizedCaseInsensitiveContains(secret) }, "the resource holds \(secret.count) characters of the user's")
    }
}

/// The install ID is random and stable until reset; the first-run date is set once and
/// only its bucket goes out.
@Test func theInstallIDIsStableUntilReset() {
    let (d, dir) = freshDefaults()
    defer { cleanUp(d, dir) }
    let a = TelemetryIDs.installID(d)
    #expect(TelemetryIDs.installID(d) == a)
    TelemetryIDs.resetInstallID(d)
    #expect(TelemetryIDs.installID(d) != a)
    let first = Date(timeIntervalSince1970: 1_700_000_000)
    #expect(TelemetryIDs.firstRun(d, now: first) == first)
    #expect(TelemetryIDs.firstRun(d, now: first.addingTimeInterval(86_400)) == first, "set once")
    #expect(TelemetryIDs.installAge(d, now: first.addingTimeInterval(10 * 86_400)) == .d8_30)
    #expect([0, 1, 7, 8, 30, 31, 90, 91, 365, 366].map { InstallAge(days: $0) }
            == [.d0, .d1_7, .d1_7, .d8_30, .d8_30, .m1_3, .m1_3, .m3_12, .m3_12, .y1plus])
}

/// The build identity, from the plist, or the fallbacks for `swift run`.
@Test func buildInfoComesFromThePlistOrFallsBack() {
    let fallback = BuildInfo(info: [:])
    #expect(fallback == BuildInfo(info: ["MTRChannel": "nightly", "MTRGitCommit": ""]))
    #expect(fallback.version == "0.0.0" && fallback.build == "0" && fallback.commit == "unknown" && fallback.channel == .dev)
    let release = BuildInfo(info: ["CFBundleShortVersionString": "1.2.0", "CFBundleVersion": "42",
                                   "MTRGitCommit": "abc1234", "MTRChannel": "release"])
    #expect(release.version == "1.2.0" && release.build == "42" && release.commit == "abc1234" && release.channel == .release)
}

/// #481: what the user sees. Only the release workflow, which runs for a release tag, sets the
/// channel to release: each other build also says its commit.
@Test func theVersionTextTellsAReleaseFromADevBuild() {
    func text(_ channel: String?) -> String {
        var info = ["CFBundleShortVersionString": "0.2.1", "CFBundleVersion": "466", "MTRGitCommit": "72f6a48"]
        info["MTRChannel"] = channel
        return BuildInfo(info: info).versionText
    }
    #expect(text("release") == "Version 0.2.1")
    #expect(text("dev") == "Version 0.2.1 (dev 72f6a48)")
    #expect(text(nil) == "Version 0.2.1 (dev 72f6a48)")
    #expect(text("nightly") == "Version 0.2.1 (dev 72f6a48)")
}

/// Tests never send: the test process is detected.
@Test func theTestProcessIsDetected() {
    #expect(SendGate.isUnderTest)
}

/// No network API anywhere in the sources (#314), except the exporter (#315) in
/// Sources/Telemetry/Export/, the only place allowed to have one (#317), besides
/// the report relay client that sends a bug report the user sent (#371).
@Test func noSourceHasNetworkCodeOutsideTheExporter() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let network = ["URLSession", "URLRequest", "NWConnection", "import Network", "CFStream", "CFSocket", "socket(",
                   "NSURLConnection"]
    var hits: [String] = []
    let sources = root.appending(path: "Sources")
    guard let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) else {
        Issue.record("no sources"); return
    }
    for case let file as URL in files where file.pathExtension == "swift" && !file.path.contains("/Sources/Telemetry/Export/")
        && !file.path.hasSuffix("/Sources/EditorUI/ReportRelay.swift") {
        let text = try String(contentsOf: file, encoding: .utf8)
        for word in network where text.contains(word) { hits.append("\(file.lastPathComponent): \(word)") }
    }
    #expect(hits.isEmpty, "\(hits)")
}

// #326: forks, `swift build`, CI and `swift test` have no key in the plist, so the gate is
// closed and the sink sends nothing.

@Test func aBuildWithoutTheKeyHasNoDestinationAndSendsNothing() {
    // The plist as scripts/telemetry-plist.sh writes it without MTR_HONEYCOMB_INGEST_KEY.
    let info: [String: Any] = ["CFBundleShortVersionString": "0.2.0", "MTRGitCommit": "abc1234", "MTRChannel": "dev"]
    let config = TelemetryConfig(info: info, env: [:])
    #expect(!config.hasDestination)
    #expect(config.headers.isEmpty)
    let off = SendGate.offReasons(config: config, env: [:], disabledDefault: false, underTest: false, consent: true)
    #expect(off == [.noDestination], "even with consent, no key means nothing is sent")
    #expect(BuildInfo(info: info).channel == .dev)
}

@MainActor
@Test func swiftTestSeesNoKeyAndGetsTheNoopSink() {
    let (d, dir) = freshDefaults()
    defer { cleanUp(d, dir) }
    let off = Telemetry.install(info: Bundle.main.infoDictionary ?? [:], env: ProcessInfo.processInfo.environment,
                                defaults: d)
    #expect(off.contains(.underTest))
    #expect((Bundle.main.infoDictionary?["MTRHoneycombIngestKey"] as? String) == nil)
    #expect(Telemetry.sink is NoopSink)
}
