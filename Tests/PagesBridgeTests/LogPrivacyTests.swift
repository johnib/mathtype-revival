// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import PagesBridge
import Testing

/// #189: the log (stderr and the unified log, public) must never hold the user's content:
/// clipboard text, typed keys, document text or names, the equation's LaTeX. Every log call
/// in the app's sources is read here; an interpolation of a value that can hold such content
/// fails the test. Counts, times, states and our own step names are fine.
@Test func logCallsDoNotInterpolateUserContent() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let dirs = ["Sources/PagesBridge", "Sources/EditorUI", "Sources/MathTypeRevival", "Sources/Diagnostics",
                "Sources/Telemetry"]
    // Names whose value is user content, as they appear inside \( ... ) in a log call. Another
    // app's bundle ID is not ours to log (#309): the front app is logged as pages, self or
    // other (`FrontApp`). Pages' own (`Pages.bundleID`) does not match.
    let forbidden = ["latex", "pasteboard", "pb.", "string(forType", "text", "chars", "characters",
                     "rich", "plain", "title", "documentName", "name", "keys", "body", "clipboard",
                     "bundleIdentifier"]
    let calls = ["Diag.log(", "log?(", "note(", "trace?(", ".notice(", ".info(", ".debug(", ".error(",
                 ".fault(", "NSLog(", "print(", "Telemetry.record("]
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

/// #309: every log line goes through `Diag.log` (categories and levels, the subsystem from
/// the bundle, stderr only when asked): no app-wide `note(`, no log closures, no other logger.
@Test func everyLogLineGoesThroughDiag() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let others = ["note(", "log?(", "trace?(", "Logger(", "NSLog(", "os_log(", "print(",
                  "FileHandle.standardError"]
    var bad: [String] = []
    for dir in ["Sources/PagesBridge", "Sources/EditorUI", "Sources/MathTypeRevival", "Sources/Telemetry"] {
        let url = root.appendingPathComponent(dir)
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in files where file.pathExtension == "swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                let code = line.components(separatedBy: "//").first ?? line
                if let hit = others.first(where: { code.contains($0) }) {
                    bad.append("\(file.lastPathComponent):\(i + 1) [\(hit)]: \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
    }
    #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
}

/// #312: the local diagnostics file gets only what `Diag.log` (its message, checked above)
/// and the flows (closed names, IDs, codes) give it: nothing else in the sources writes to it.
@Test func onlyTheLogAndTheFlowsWriteTheDiagnosticsFile() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    var writers: [String] = []
    for dir in ["Sources/PagesBridge", "Sources/EditorUI", "Sources/MathTypeRevival", "Sources/Diagnostics"] {
        guard let files = FileManager.default.enumerator(at: root.appendingPathComponent(dir),
                                                         includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for line in text.components(separatedBy: "\n")
            where line.contains("file?.record(") || line.contains("currentFile?.record(") || line.contains("File.record(") {
                writers.append(file.lastPathComponent)
            }
        }
    }
    #expect(Set(writers) == ["Diag.swift", "Flow.swift"], "\(writers)")
}

/// #206: a failed commit logs its error (`note("commit failed: \(error)")`, public), so no error
/// may carry the user's content. Every `PagesBridgeError` the sources throw is read here: an
/// argument that names a value that can hold such content fails the test (a count of it is
/// fine). The text of a string literal is ours; only its interpolations and the plain
/// arguments are checked.
@Test func errorsDoNotCarryUserContent() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let forbidden = ["latex", "pasteboard", "pb.", "string(forType", "text", "chars", "characters",
                     "rich", "plain", "title", "documentName", "name", "keys", "body", "clipboard",
                     "kAXValueAttribute"]
    // Known to be ours: Pages' own menu title, and the Baseline Shift field's point values
    // (`text` there is `fieldText(points:)`).
    let allowed = ["equationMenuTitle", "BaselineShifter.swift: valueMismatch(expected: text"]
    var bad: [String] = []
    var seen = 0
    let url = root.appendingPathComponent("Sources/PagesBridge")
    guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else {
        Issue.record("no sources"); return
    }
    for case let file as URL in files where file.pathExtension == "swift" {
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        for (i, line) in lines.enumerated() {
            guard let r = line.range(of: "PagesBridgeError."),
                  let open = line[r.upperBound...].firstIndex(of: "(") else { continue }
            let call = line[r.upperBound...]
            // Only a construction with arguments: `.case(` right after the name.
            guard call[..<open].allSatisfy({ $0.isLetter || $0.isNumber }) else { continue }
            seen += 1
            // A count of it is fine. So is a case of one of our closed enums written as
            // `.name` (`AXStep`, `FinishStage`, #310): a name, never a value (`x.text` stays).
            let code = codeOutsideLiterals(line[line.index(after: open)...])
                .replacingOccurrences(of: #"[A-Za-z_][\w.]*(\([^()]*\))?\.count\b"#, with: "",
                                      options: .regularExpression)
                .replacingOccurrences(of: #"(?<![\w)\]])\.[A-Za-z_]\w*"#, with: "", options: .regularExpression)
            for hit in forbidden where code.lowercased().contains(hit.lowercased()) {
                let site = "\(file.lastPathComponent): \(call)"
                if allowed.contains(where: { code.contains($0) || site.contains($0) }) { continue }
                bad.append("\(file.lastPathComponent):\(i + 1) [\(hit)]: \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
    #expect(seen > 10, "the scan found the throws")
    #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
}

/// The code of `s`: plain code and the inside of each `\( ... )`, without the literal text.
private func codeOutsideLiterals(_ s: Substring) -> String {
    var out = ""
    var inString = false
    var depth = 0 // open parens of an interpolation inside the literal
    var i = s.startIndex
    while i < s.endIndex {
        let c = s[i]
        let next = s.index(after: i)
        if inString && depth == 0 {
            if c == "\\", next < s.endIndex, s[next] == "(" {
                depth = 1; i = s.index(after: next); continue
            }
            if c == "\\" { i = next < s.endIndex ? s.index(after: next) : next; continue }
            if c == "\"" { inString = false }
        } else {
            if c == "\"" && depth == 0 { inString = true; i = next; continue }
            if inString {
                if c == "(" { depth += 1 } else if c == ")" { depth -= 1; if depth == 0 { i = next; continue } }
            }
            out.append(c)
        }
        i = next
    }
    return out
}

/// #206: the LaTeX that did not read back in Pages' equation dialog: the error says how long,
/// never what.
@Test func theEquationTextErrorDoesNotCarryTheText() {
    let e = PagesBridgeError.equationTextNotTaken(expectedLength: 16, actualLength: 3)
    let logged = "commit failed: \(e)"
    #expect(logged.contains("16"))
    #expect(!logged.contains("secret"))
}

/// #317: a telemetry event never carries an error's text: no `\(error)` and no
/// `String(describing:` in a `Telemetry.record(` call (values are closed types; this catches
/// a conversion that would slip one in).
@Test func telemetryRecordCallsCarryNoErrorText() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    var bad: [String] = []
    var seen = 0
    for dir in ["Sources/PagesBridge", "Sources/EditorUI", "Sources/MathTypeRevival", "Sources/Diagnostics",
                "Sources/Telemetry"] {
        guard let files = FileManager.default.enumerator(at: root.appendingPathComponent(dir),
                                                         includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in files where file.pathExtension == "swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (i, line) in lines.enumerated() where line.contains("Telemetry.record(") && !line.contains("func record") {
                seen += 1
                if line.contains("\\(error") || line.contains("String(describing:") {
                    bad.append("\(file.lastPathComponent):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
    }
    #expect(seen > 0, "the scan found the record calls")
    #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
}
