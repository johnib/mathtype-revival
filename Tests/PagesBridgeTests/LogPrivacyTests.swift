import Foundation
import Testing

/// #189: the log (stderr and the unified log, public) must never hold the user's content:
/// clipboard text, typed keys, document text or names, the equation's LaTeX. Every log call
/// in the app's sources is read here; an interpolation of a value that can hold such content
/// fails the test. Counts, times, states and our own step names are fine.
@Test func logCallsDoNotInterpolateUserContent() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let dirs = ["Sources/PagesBridge", "Sources/EditorUI", "Sources/MathTypeRevival"]
    // Names whose value is user content, as they appear inside \( ... ) in a log call.
    let forbidden = ["latex", "pasteboard", "pb.", "string(forType", "text", "chars", "characters",
                     "rich", "plain", "title", "documentName", "name", "keys", "body", "clipboard"]
    let calls = ["log?(", "note(", "trace?(", ".notice(", ".info(", ".debug(", "NSLog(", "print("]
    var bad: [String] = []
    var seen = 0
    for dir in dirs {
        let url = root.appendingPathComponent(dir)
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in files where file.pathExtension == "swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (i, line) in lines.enumerated() where calls.contains(where: { line.contains($0) }) && line.contains("\\(") {
                seen += 1
                var rest = Substring(line)
                while let r = rest.range(of: "\\(") {
                    let inner = rest[r.upperBound...].prefix { $0 != ")" && $0 != "\"" }
                    // A count of it, or our own number formatting, is fine.
                    let allowed = inner.hasSuffix(".count") || inner.contains("fieldText(points")
                    if !allowed, let hit = forbidden.first(where: { inner.lowercased().contains($0.lowercased()) }) {
                        bad.append("\(file.lastPathComponent):\(i + 1) [\(hit)]: \(line.trimmingCharacters(in: .whitespaces))")
                    }
                    rest = rest[r.upperBound...]
                }
            }
        }
    }
    #expect(seen > 10, "the scan found the log calls")
    #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
}
