// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

// The only network code outside the telemetry exporter (#371): it posts a bug report that the
// user sent with Report a Bug to the report relay. TelemetrySetupTests allows this one file.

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
