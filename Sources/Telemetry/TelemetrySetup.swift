// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import Foundation
import MachO
import os

/// Which build this is (#314). The release workflow writes the plist keys (#326); `swift run`
/// and tests have the fallbacks.
public struct BuildInfo: Sendable, Equatable {
    public enum Channel: String, Sendable { case release, dev }

    public let version: String
    public let build: String
    public let commit: String
    public let channel: Channel

    public init(info: [String: Any]) {
        func value(_ key: String) -> String? { (info[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        version = value("CFBundleShortVersionString") ?? "0.0.0"
        build = value("CFBundleVersion") ?? "0"
        commit = value("MTRGitCommit") ?? "unknown"
        channel = value("MTRChannel").flatMap(Channel.init(rawValue:)) ?? .dev
    }

    /// The version as the user sees it: in the menu of the menu bar icon, in About and in Copy
    /// Diagnostics (#481). Only a build from a release tag has the channel `release`
    /// (`MTR_CHANNEL` in release.yml): each other build has the version number of the last release, so
    /// it shows its commit too.
    public var versionText: String {
        "Version \(version)" + (channel == .release ? "" : " (dev \(commit))")
    }

    public static let current = BuildInfo(info: Bundle.main.infoDictionary ?? [:])
}

/// Where telemetry would go, and with which headers (#314).
public struct TelemetryConfig: Sendable, Equatable {
    public static let defaultEndpoint = URL(string: "https://api.honeycomb.io")!
    public static let keyHeader = "x-honeycomb-team"

    public let endpoint: URL
    public let headers: [String: String]
    /// A built-in key, or the user's own endpoint: somewhere to send to.
    public let hasDestination: Bool

    /// `info`: the app's Info.plist; `env`: the process environment.
    public init(info: [String: Any], env: [String: String]) {
        let key = (info["MTRHoneycombIngestKey"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let custom = env["OTEL_EXPORTER_OTLP_ENDPOINT"].flatMap { $0.isEmpty ? nil : URL(string: $0) }
        let customHeaders = env["OTEL_EXPORTER_OTLP_HEADERS"].map(Self.parseHeaders)
        if let custom {
            // The user's own collector: their headers only. The built-in key goes only to
            // the default endpoint.
            endpoint = custom
            headers = customHeaders ?? [:]
            hasDestination = true
        } else {
            endpoint = Self.defaultEndpoint
            headers = customHeaders ?? key.map { [Self.keyHeader: $0] } ?? [:]
            hasDestination = key != nil
        }
    }

    /// OTEL_EXPORTER_OTLP_HEADERS: "k1=v1,k2=v2", values percent-encoded (OTel spec).
    static func parseHeaders(_ s: String) -> [String: String] {
        var out: [String: String] = [:]
        for pair in s.split(separator: ",") {
            guard let eq = pair.firstIndex(of: "=") else { continue }
            let k = pair[..<eq].trimmingCharacters(in: .whitespaces)
            let v = pair[pair.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard !k.isEmpty else { continue }
            out[k] = v.removingPercentEncoding ?? v
        }
        return out
    }
}

/// Why telemetry is off. Any one of them is enough.
public enum TelemetryOff: String, CaseIterable, Sendable, DiagToken, TelemetryToken {
    case noDestination = "no_destination"
    case otelSDKDisabled = "otel_sdk_disabled"
    case doNotTrack = "do_not_track"
    case disabledByDefault = "disabled_by_default"
    case underTest = "under_test"
    case noConsent = "no_consent"
}

/// The send gate (#314): open only when nothing says off.
public enum SendGate {
    public static let disabledKey = "MTRTelemetryDisabled"

    /// Every reason it is off; empty: open.
    public static func offReasons(config: TelemetryConfig, env: [String: String], disabledDefault: Bool,
                                  underTest: Bool, consent: Bool) -> [TelemetryOff] {
        var off: [TelemetryOff] = []
        if !config.hasDestination { off.append(.noDestination) }
        // Only the value "true" (OTel spec), any case.
        if env["OTEL_SDK_DISABLED"]?.lowercased() == "true" { off.append(.otelSDKDisabled) }
        if env["DO_NOT_TRACK"] == "1" { off.append(.doNotTrack) }
        if disabledDefault { off.append(.disabledByDefault) }
        if underTest { off.append(.underTest) }
        if !consent { off.append(.noConsent) }
        return off
    }

    /// XCTest or Swift Testing is loaded in this process.
    public static var isUnderTest: Bool {
        if NSClassFromString("XCTestCase") != nil { return true }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return true }
        for i in 0..<_dyld_image_count() {
            guard let name = _dyld_get_image_name(i).map({ String(cString: $0) }) else { continue }
            if name.contains("/XCTest.framework/") || name.contains("/Testing.framework/") || name.hasSuffix("/libXCTestSwiftSupport.dylib") {
                return true
            }
        }
        return false
    }
}

/// Consent (#316): the user's choice, kept on this Mac (`TelemetryConsent`). On until a no.
public enum Consent {
    public static func isGiven(_ defaults: UserDefaults = .standard) -> Bool { TelemetryConsent.isGiven(defaults) }
}

/// How long ago this Mac first ran the app, as a range. The date itself stays on the Mac.
public enum InstallAge: String, CaseIterable, Sendable, TelemetryToken {
    case d0, d1_7, d8_30, m1_3, m3_12, y1plus

    public init(days: Int) {
        switch days {
        case ..<1: self = .d0
        case ..<8: self = .d1_7
        case ..<31: self = .d8_30
        case ..<91: self = .m1_3
        case ..<366: self = .m3_12
        default: self = .y1plus
        }
    }
}

/// The IDs (#314): random, never from the hardware.
public enum TelemetryIDs {
    public static let installKey = "MTRTelemetryInstallID"
    public static let firstRunKey = "MTRFirstRunDate"

    /// Stable until `resetInstallID` (or consent off and on, #316).
    public static func installID(_ defaults: UserDefaults) -> UUID {
        if let s = defaults.string(forKey: installKey), let id = UUID(uuidString: s) { return id }
        let id = UUID()
        defaults.set(id.uuidString, forKey: installKey)
        return id
    }

    /// A new install ID, and a new ID of this launch: that one would join the old and the new (#508).
    public static func resetInstallID(_ defaults: UserDefaults) {
        defaults.removeObject(forKey: installKey)
        instance.withLock { $0 = UUID() }
    }

    private static let instance = OSAllocatedUnfairLock(initialState: UUID())
    /// New at each launch, and with each new install ID.
    public static var instanceID: UUID { instance.withLock { $0 } }

    /// Sets the first-run date if there is none; local only.
    public static func firstRun(_ defaults: UserDefaults, now: Date = Date()) -> Date {
        if let d = defaults.object(forKey: firstRunKey) as? Date { return d }
        defaults.set(now, forKey: firstRunKey)
        return now
    }

    public static func installAge(_ defaults: UserDefaults, now: Date = Date()) -> InstallAge {
        let days = Calendar(identifier: .gregorian).dateComponents([.day], from: firstRun(defaults, now: now), to: now).day ?? 0
        return InstallAge(days: days)
    }
}

/// The attributes every event and span carries (#314). No host name, user name, command
/// line or path: only build, OS and locale facts, and the random IDs.
public enum TelemetryResource {
    public static let serviceName = "mathtype-revival" // the product name is not final (#274)

    public static func attributes(build: BuildInfo, defaults: UserDefaults,
                                  locale: Locale = .current) -> [(key: String, value: String)] {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "amd64"
        #endif
        return [
            ("service.name", serviceName),
            ("service.version", build.version),
            ("service.instance.id", TelemetryIDs.instanceID.uuidString),
            ("deployment.environment.name", build.channel.rawValue),
            ("os.type", "darwin"),
            ("os.version", "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"),
            ("host.arch", arch),
            ("device.model.identifier", macModel()),
            ("mtr.build", build.build),
            ("mtr.commit", build.commit),
            ("mtr.channel", build.channel.rawValue),
            ("mtr.install.id", TelemetryIDs.installID(defaults).uuidString),
            ("mtr.install.age", TelemetryIDs.installAge(defaults).rawValue),
            ("mtr.locale.language", locale.language.languageCode?.identifier ?? "und"),
            ("mtr.locale.region", locale.region?.identifier ?? "und"),
        ]
    }
}

/// "Mac14,2": the kind of Mac, the same for all Macs of that kind.
private func macModel() -> String {
    var size = 0
    guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 1 else { return "unknown" }
    var name = [UInt8](repeating: 0, count: size)
    guard sysctlbyname("hw.model", &name, &size, nil, 0) == 0 else { return "unknown" }
    return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
}

extension Telemetry {
    /// Decides at launch whether telemetry can send (#314), and again on each consent change
    /// (#316). Without a key, consent or with any off switch, the sink is `NoopSink`.
    @MainActor
    @discardableResult
    public static func install(info: [String: Any] = Bundle.main.infoDictionary ?? [:],
                               env: [String: String] = ProcessInfo.processInfo.environment,
                               defaults: UserDefaults = .standard) -> [TelemetryOff] {
        let c = TelemetryController(info: info, env: env, defaults: defaults)
        c.onSinkChange = { sink = $0 }
        sink = c.sink
        TelemetryController.shared = c
        return c.offReasons
    }

    /// After the Mac wakes: send what waited (#315).
    public static func flushAfterWake() { (sink as? ExporterSink)?.flushSoon() }

    /// At quit: a last send, 2 s at most.
    public static func flushBeforeQuit() {
        flush()
        (sink as? ExporterSink)?.flush(within: 2)
    }
}
