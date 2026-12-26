// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

/// The user's choice for "Share anonymous usage and error reports" (#316), kept on this Mac
/// only: `MTRTelemetryConsent = {version, allowed, date}`. Telemetry is on by default (owner
/// decision, 2026-12-22): no choice means yes, and a no stays a no in every later version.
public struct TelemetryConsent: Equatable, Sendable {
    public static let key = "MTRTelemetryConsent"
    /// Raised when a new kind of data is added: the notice shows again to those who share.
    /// 2: how fast the editor answers (0.3.4).
    public static let currentVersion = 2

    public var version: Int
    public var allowed: Bool
    public var date: Date

    public init(version: Int = TelemetryConsent.currentVersion, allowed: Bool, date: Date = Date()) {
        (self.version, self.allowed, self.date) = (version, allowed, date)
    }

    public static func load(_ defaults: UserDefaults) -> TelemetryConsent? {
        guard let d = defaults.dictionary(forKey: key), let v = d["version"] as? Int,
              let a = d["allowed"] as? Bool, let t = d["date"] as? Date else { return nil }
        return TelemetryConsent(version: v, allowed: a, date: t)
    }

    public func save(_ defaults: UserDefaults) {
        defaults.set(["version": version, "allowed": allowed, "date": date] as [String: Any], forKey: Self.key)
    }

    /// On, unless the user turned it off. A stored choice that cannot be read counts as a no.
    public static func isGiven(_ defaults: UserDefaults) -> Bool {
        guard defaults.object(forKey: key) != nil else { return true }
        return defaults.dictionary(forKey: key)?["allowed"] as? Bool ?? false
    }

    /// The notice was not shown yet, or a new kind of data was added since. Never after a no.
    public static func needsNotice(_ defaults: UserDefaults) -> Bool {
        guard isGiven(defaults) else { return false }
        return (load(defaults)?.version ?? 0) < currentVersion
    }
}
