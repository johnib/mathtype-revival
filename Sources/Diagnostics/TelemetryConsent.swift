import Foundation

/// The user's answer to "Share anonymous usage and error reports" (#316), kept on this Mac
/// only: `MTRTelemetryConsent = {version, allowed, date}`. No answer means no.
public struct TelemetryConsent: Equatable, Sendable {
    public static let key = "MTRTelemetryConsent"
    /// Raised when a new kind of data is added: the question is asked again.
    public static let currentVersion = 1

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

    /// Yes, for the data of this version.
    public static func isGiven(_ defaults: UserDefaults) -> Bool {
        guard let c = load(defaults) else { return false }
        return c.allowed && c.version == currentVersion
    }

    /// Never answered, or answered before a new kind of data was added.
    public static func needsAsking(_ defaults: UserDefaults) -> Bool {
        (load(defaults)?.version ?? 0) < currentVersion
    }
}
