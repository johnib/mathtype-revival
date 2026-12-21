import Foundation
import Diagnostics

// Report a Bug (#371): the user writes what happened, sees the diagnostics, and presses Send.
// The app posts the report over HTTPS to the report relay (relay/ in this repository), which
// files it for the developers. The app holds no token, and the user never sees where the
// report goes. If the relay cannot be reached, the report waits in a local queue and is sent
// again later. Nothing is sent before Send.

/// One report, as the relay takes it (schema 1, relay/src/relay.js `FIELDS`).
public struct BugReport: Codable, Sendable, Equatable {
    public var schema = 1
    public var id: String
    public var installID: String
    public var createdAt: String
    public var whatHappened: String
    public var email: String?
    public var appVersion: String
    public var build: String
    public var macOS: String
    public var pagesVersion: String?
    public var lastError: String?
    public var diagnostics: String

    /// The relay's limits, in UTF-16 units as JavaScript counts them.
    public static let maxWhatHappened = 5000
    public static let maxEmail = 254
    public static let maxDiagnostics = 40_000
    /// The relay refuses a larger body.
    public static let maxEncodedBytes = 64 * 1024

    /// The user's text and the diagnostics go through the same redaction as Copy Diagnostics
    /// (#369) and are cut to the relay's limits. The email is the user's own choice: kept as typed.
    public static func make(whatHappened: String, email: String?, diagnostics: String,
                            inputs i: DiagnosticsReport.Inputs, installID: String,
                            id: String = UUID().uuidString, now: Date = Date(),
                            redactor: Redactor = Redactor()) -> BugReport {
        let mail = email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var r = BugReport(
            id: id, installID: installID,
            createdAt: ISO8601DateFormatter().string(from: now),
            whatHappened: cut(redactor.redact(whatHappened.trimmingCharacters(in: .whitespacesAndNewlines)),
                              to: maxWhatHappened),
            email: mail.isEmpty || mail.utf16.count > maxEmail ? nil : mail,
            appVersion: short(i.appVersion), build: short(i.build), macOS: short(i.macOS),
            pagesVersion: i.pagesVersion.map(short),
            lastError: i.lastErrorReference.flatMap { $0.wholeMatch(of: /MTR-\d{3}/) != nil ? $0 : nil },
            diagnostics: cutMiddle(redactor.redact(diagnostics), to: maxDiagnostics))
        // Non-ASCII text takes more bytes than units: shrink the diagnostics until it fits.
        while (try? r.encoded().count) ?? 0 > maxEncodedBytes, r.diagnostics.utf16.count > 100 {
            r.diagnostics = cutMiddle(r.diagnostics, to: r.diagnostics.utf16.count / 2)
        }
        return r
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }

    static func short(_ s: String) -> String { cut(s, to: 40) }

    /// The first `units` UTF-16 units, not splitting a character.
    static func cut(_ s: String, to units: Int) -> String {
        guard s.utf16.count > units else { return s }
        var out = ""
        var n = 0
        for c in s {
            let u = c.utf16.count
            if n + u > units { break }
            out.append(c)
            n += u
        }
        return out
    }

    /// The start (the versions) and the end (the newest log lines), with a mark between.
    static func cutMiddle(_ s: String, to units: Int) -> String {
        guard s.utf16.count > units else { return s }
        let mark = "\n… (cut) …\n"
        let head = cut(s, to: min(4000, units / 4))
        let tailUnits = units - head.utf16.count - mark.utf16.count
        var tail = ""
        var n = 0
        for c in s.reversed() {
            let u = c.utf16.count
            if n + u > tailUnits { break }
            tail.append(c)
            n += u
        }
        return head + mark + String(tail.reversed())
    }
}

/// Why a send failed. Retryable ones keep the report in the queue.
public enum ReportSendError: Error, Equatable, Sendable {
    /// The app has no relay address (a build without `MTRReportEndpoint`).
    case notConfigured
    /// No connection, a timeout or a TLS failure.
    case network
    /// 429 or 5xx: try again later.
    case retry(Int)
    /// Another 4xx: the relay will never take this report.
    case rejected(Int)
    /// A 201 without a report number.
    case badReply

    public var retryable: Bool {
        if case .rejected = self { return false }
        return true
    }
}

/// Where reports go (tests use a fake).
public protocol ReportTransport: Sendable {
    /// Posts the encoded report; returns the report number.
    func send(_ body: Data) async throws -> Int
}

/// The relay over HTTPS. Its address is `MTRReportEndpoint` in Info.plist, set at release time
/// (scripts/bundle.sh, docs/report-relay.md).
public struct RelayTransport: ReportTransport {
    public let endpoint: URL?
    let session: URLSession

    public init(endpoint: URL?, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    /// The address from Info.plist; only https.
    public static func endpoint(info: [String: Any]? = Bundle.main.infoDictionary) -> URL? {
        guard let s = info?["MTRReportEndpoint"] as? String, let url = URL(string: s),
              url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    public func send(_ body: Data) async throws -> Int {
        guard let endpoint else { throw ReportSendError.notConfigured }
        var req = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: req) } catch { throw ReportSendError.network }
        guard let http = response as? HTTPURLResponse else { throw ReportSendError.badReply }
        return try Self.number(status: http.statusCode, data: data)
    }

    /// 201 {"number": N} is sent; 429 and 5xx are worth another try; any other status is final.
    static func number(status: Int, data: Data) throws -> Int {
        switch status {
        case 201:
            struct Reply: Decodable { let number: Int }
            guard let r = try? JSONDecoder().decode(Reply.self, from: data) else { throw ReportSendError.badReply }
            return r.number
        case 429, 500...599: throw ReportSendError.retry(status)
        default: throw ReportSendError.rejected(status)
        }
    }
}

/// What happened to a report.
public enum ReportOutcome: Equatable, Sendable {
    case sent(Int)
    case queued
    case refused
}

/// Sends reports, and keeps the ones that could not be sent (one JSON file each, already
/// redacted and capped) to send again later. Keeps at most `limit`, dropping the oldest.
public actor ReportOutbox {
    let directory: URL
    let transport: ReportTransport
    let limit: Int
    private var sequence = 0

    public init(directory: URL = ReportOutbox.defaultDirectory, transport: ReportTransport, limit: Int = 20) {
        self.directory = directory
        self.transport = transport
        self.limit = limit
    }

    /// ~/Library/Application Support/<bundle id>/Reports.
    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: Bundle.main.bundleIdentifier ?? "com.example.mathtyperevival")
            .appending(path: "Reports")
    }

    public func submit(_ report: BugReport) async -> ReportOutcome {
        guard let body = try? report.encoded() else { return .refused }
        do {
            let n = try await transport.send(body)
            Diag.log(.diagnostics, .notice, "report sent (#\(n))")
            return .sent(n)
        } catch let e as ReportSendError where !e.retryable {
            Diag.log(.diagnostics, .error, "report refused (\(e))")
            return .refused
        } catch {
            save(body)
            Diag.log(.diagnostics, .notice, "report queued (\(error))")
            return .queued
        }
    }

    /// Sends the queued reports, oldest first; stops at the first one worth trying again later.
    /// Returns the numbers of the ones sent.
    @discardableResult
    public func flush() async -> [Int] {
        var sent: [Int] = []
        for file in files() {
            guard let body = try? Data(contentsOf: file) else { remove(file); continue }
            do {
                sent.append(try await transport.send(body))
                remove(file)
            } catch let e as ReportSendError where !e.retryable {
                Diag.log(.diagnostics, .error, "queued report refused (\(e)): dropped")
                remove(file)
            } catch {
                break
            }
        }
        if !sent.isEmpty { Diag.log(.diagnostics, .notice, "queued reports sent: \(sent.count)") }
        return sent
    }

    public func pendingCount() -> Int { files().count }

    private func files() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func save(_ body: Data) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        sequence += 1
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        func padded(_ n: Int, _ width: Int) -> String {
            let d = String(n)
            return String(repeating: "0", count: max(0, width - d.count)) + d
        }
        // Sorted by name = sorted by time, then by order within this run.
        let name = "\(padded(ms, 15))-\(padded(sequence, 6))-\(UUID().uuidString).json"
        try? body.write(to: directory.appending(path: name), options: .atomic)
        for old in files().dropLast(limit) { remove(old) }
    }

    private func remove(_ file: URL) { try? FileManager.default.removeItem(at: file) }
}

/// A random ID for this Mac's copy of the app, made on the first report. The relay uses it
/// only to limit how many reports one copy can send; it is never published.
public enum ReportIdentity {
    public static let key = "MTRInstallID"

    public static func installID(defaults: UserDefaults = .standard) -> String {
        if let s = defaults.string(forKey: key), UUID(uuidString: s) != nil { return s }
        let s = UUID().uuidString
        defaults.set(s, forKey: key)
        return s
    }
}

/// What the user fills in.
public struct ReportForm: Sendable, Equatable {
    public var whatHappened: String
    public var email: String
    public var diagnostics: String

    public init(whatHappened: String, email: String, diagnostics: String) {
        self.whatHappened = whatHappened
        self.email = email
        self.diagnostics = diagnostics
    }
}

/// Everything the user reads about a report. It says "report", never where it goes.
public enum ReportMessages {
    public static func sent(_ n: Int) -> String { "Thank you. Report #\(n) was sent." }
    public static let queued = "Your report will be sent when you are online."
    public static let refused = "The report could not be sent. Please try again later."
    public static let formTitle = "Report a Bug"
    public static let formText = "Say what happened. The report is sent to the developers when you "
        + "press Send, with the diagnostics below (versions, states and the app's last log lines; "
        + "no equation, document or clipboard content)."
    public static let whatLabel = "What happened?"
    public static let emailLabel = "Your email (optional, only to reply to you; it is not made public):"
    public static let diagnosticsLabel = "Diagnostics sent with the report (you can change them):"
    public static let send = "Send"
}
