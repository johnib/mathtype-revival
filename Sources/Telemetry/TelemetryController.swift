// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation

/// The gate at run time (#316): decides at launch, and again when the user answers the
/// telemetry notice or changes it in Privacy settings. Telemetry is on until the user turns it
/// off. A no sends nothing, not even the no, and deletes the queue at once.
@MainActor
public final class TelemetryController {
    /// The app's (set by `Telemetry.install`).
    public internal(set) static var shared: TelemetryController?

    let info: [String: Any]
    let env: [String: String]
    nonisolated(unsafe) let defaults: UserDefaults
    let underTest: Bool
    /// Tests: in-process protocol classes for the exporter (nil: the real network).
    let protocols: [AnyClass]?
    let folder: URL

    public private(set) var sink: any TelemetrySink = NoopSink()
    public private(set) var offReasons: [TelemetryOff] = []
    /// Called when the sink changes (the app installs it as `Telemetry.sink`).
    var onSinkChange: ((any TelemetrySink) -> Void)?

    public init(info: [String: Any], env: [String: String], defaults: UserDefaults,
                underTest: Bool = SendGate.isUnderTest, protocols: [AnyClass]? = nil, folder: URL? = nil) {
        self.info = info
        self.env = env
        self.defaults = defaults
        self.underTest = underTest
        self.protocols = protocols
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "\(Bundle.main.bundleIdentifier ?? "dev.local.mathtyperevival")/telemetry")
        _ = TelemetryIDs.firstRun(defaults) // local only: for the install age bucket
        decide()
    }

    /// A reason the user cannot change in the Privacy dialog (consent is not one).
    public var hardOff: TelemetryOff? { offReasons.first { $0 != .noConsent } }
    public var consentGiven: Bool { TelemetryConsent.isGiven(defaults) }
    /// Show the notice: not seen for this kind of data, and nothing keeps telemetry off.
    public var shouldNotify: Bool { hardOff == nil && TelemetryConsent.needsNotice(defaults) }

    /// The user's answer (the notice, or the Privacy toggle).
    public func setConsent(_ allowed: Bool) async {
        let before = consentGiven
        TelemetryConsent(allowed: allowed).save(defaults)
        // Off and on again: a new install ID (PRIVACY.md).
        if before && !allowed { TelemetryIDs.resetInstallID(defaults) }
        await decideAgain()
        if allowed && !before && sink.isEnabled {
            Telemetry.$sinkOverride.withValue(sink) { Telemetry.record(.telemetryEnabled) }
        }
    }

    /// The notice was closed, or Keep On pressed: remembers that it was shown. It changes nothing
    /// else: when the user turned telemetry off in Privacy settings meanwhile, it stays off.
    public func acknowledgeNotice() {
        guard consentGiven else { return }
        TelemetryConsent(allowed: true).save(defaults)
    }

    /// Privacy > Reset ID: new random IDs from now on. What waits has the old ID: it is deleted, so
    /// nothing that goes out joins the two (#508).
    public func resetInstallID() async {
        TelemetryIDs.resetInstallID(defaults)
        // The resource carries the ID, and the queue belongs to it: a new exporter with its own queue.
        guard let old = sink as? ExporterSink else { return }
        sink = makeExporter()
        onSinkChange?(sink)
        await close(old)
    }

    /// The last request bodies of the exporters that are closed, for Show Data Sent. Memory only.
    private var sentBefore: [Data] = []

    private func close(_ old: ExporterSink) async {
        await old.close()
        sentBefore = (sentBefore + (await old.exporter.recentBodies)).suffix(OTLPExporter.recentLimit)
    }

    /// Privacy > Show Data Sent: the last request bodies, byte for byte, then what waits.
    public func dataSent() async -> (sent: [Data], queued: [Data]) {
        guard let e = (sink as? ExporterSink)?.exporter else { return (sentBefore, []) }
        let sent = await e.recentBodies
        return ((sentBefore + sent).suffix(OTLPExporter.recentLimit), await e.queuedBodies())
    }

    private func decide() {
        let config = TelemetryConfig(info: info, env: env)
        offReasons = SendGate.offReasons(config: config, env: env, disabledDefault: defaults.bool(forKey: SendGate.disabledKey),
                                         underTest: underTest, consent: TelemetryConsent.isGiven(defaults))
        if offReasons.isEmpty {
            if !(sink is ExporterSink) { sink = makeExporter() }
            Diag.log(.telemetry, .notice, "telemetry on")
        } else {
            sink = NoopSink()
            // Off since a launch before (or that launch ended too early to delete it).
            if !underTest { OTLPExporter.deleteQueues(in: folder) }
            Diag.log(.telemetry, .notice, "telemetry off",
                     fields: ["reasons": .int(offReasons.count), "first": .token(offReasons.first ?? .noConsent)])
        }
    }

    private func decideAgain() async {
        let old = sink as? ExporterSink
        decide()
        // Consent taken back: the queue goes now, from memory and disk.
        if let old, !(sink is ExporterSink) { await close(old) }
        onSinkChange?(sink)
    }

    private func makeExporter() -> ExporterSink {
        let config = TelemetryConfig(info: info, env: env)
        let build = BuildInfo(info: info)
        let resource = TelemetryResource.attributes(build: build, defaults: defaults)
        nonisolated(unsafe) let store = defaults
        return ExporterSink(exporter: OTLPExporter(config: config, resource: resource, version: build.version, folder: folder,
                                                   session: OTLPExporter.makeSession(protocols: protocols), defaults: store))
    }
}

extension TelemetryOff {
    /// Why the Privacy dialog cannot turn it on; nil for consent (the user's own switch).
    public var userText: String? {
        switch self {
        case .noDestination: "Not in this build"
        case .disabledByDefault: "Turned off by your administrator (MTRTelemetryDisabled)"
        case .otelSDKDisabled: "Turned off by OTEL_SDK_DISABLED"
        case .doNotTrack: "Turned off by DO_NOT_TRACK"
        case .underTest: "Off while testing"
        case .noConsent: nil
        }
    }
}
