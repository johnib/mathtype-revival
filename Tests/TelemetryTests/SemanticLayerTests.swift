// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import Diagnostics
@testable import PagesBridge
@testable import Telemetry

// #317: the semantic layer (docs/telemetry/semantic-layer/*.json) lists every event, span and
// attribute the app can send, with its type, allowed values, unit, when it is absent, its
// source and its privacy class. These tests keep the code and the layer the same, keep every
// sent value closed, keep network code in the exporter, and keep Telemetry out of the CLI and
// the libraries. Render docs/telemetry/semantic-layer.md with:
//   MTR_RENDER_SEMANTIC_LAYER=1 swift test --filter SemanticLayer

// MARK: The layer

struct LayerAttribute: Codable, Equatable {
    var name: String
    var type: String
    var description: String
    var source: String
    var on: [String]
    var absent: String
    var privacy: String
    var status: String
    var values: [String]?
    var token_type: String?
    var unit: String?
}

struct LayerEvent: Codable, Equatable {
    var name: String
    var description: String
    var attributes: [String]
    var status: String
    var source: String
    var note: String
}

struct LayerSpan: Codable, Equatable {
    var name: String
    var kind: String
    var description: String
    var source: String
    var attributes: [String]
}

struct LayerResource: Codable, Equatable {
    var name: String
    var type: String
    var description: String
    var privacy: String
    var source: String
    var values: [String]?
}

/// What scripts/release-stats.sh sends (#330). It is not from the app, so it is not in `events`.
/// scripts/tests/release-stats-test.sh compares it with the script.
struct LayerReleaseStats: Codable, Equatable {
    var events: [LayerEvent]
    var attributes: [LayerAttribute]
}

struct Layer {
    var events: [LayerEvent]
    var spans: [LayerSpan]
    var attributes: [LayerAttribute]
    var resource: [LayerResource]
    var structural: [LayerResource]
    var releaseStats: LayerReleaseStats

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    static let folder = root.appending(path: "docs/telemetry/semantic-layer")
    static let markdown = root.appending(path: "docs/telemetry/semantic-layer.md")

    static func load() throws -> Layer {
        func read<T: Decodable>(_ name: String) throws -> T {
            try JSONDecoder().decode(T.self, from: Data(contentsOf: folder.appending(path: "\(name).json")))
        }
        return Layer(events: try read("events"), spans: try read("spans"), attributes: try read("attributes"),
                     resource: try read("resource"), structural: try read("structural"),
                     releaseStats: try read("release-stats"))
    }

    func attribute(_ name: String) -> LayerAttribute? { attributes.first { $0.name == name } }

    /// docs/telemetry/semantic-layer.md.
    func render() -> String {
        func cell(_ s: String) -> String { s.replacingOccurrences(of: "|", with: "\\|") }
        func row(_ e: LayerEvent) -> String {
            let status = e.status == "emitted" ? "sent" : cell(e.note)
            return "| `\(e.name)` | \(status) | \(e.attributes.map { "`\($0)`" }.joined(separator: ", ")) | \(cell(e.description)) |\n"
        }
        func row(_ a: LayerAttribute) -> String {
            let values = a.values.map { $0.map { "`\($0)`" }.joined(separator: " ") } ?? patternText(a.type)
            let on = a.on.isEmpty ? "-" : a.on.map { "`\($0)`" }.joined(separator: ", ")
            return "| `\(a.name)` | \(a.type) | \(values) | \(a.unit ?? "-") | \(on) | \(cell(a.absent)) | \(a.privacy) | `\(a.source)` |\n"
        }
        var out = """
        # Telemetry semantic layer

        Every name the app can send, generated from `docs/telemetry/semantic-layer/*.json` (the
        source; edit it, then `MTR_RENDER_SEMANTIC_LAYER=1 swift test --filter SemanticLayer`).
        Tests keep it equal to the code (`Tests/TelemetryTests/SemanticLayerTests.swift`).
        Release builds send these until the user turns telemetry off; see [PRIVACY.md](../../PRIVACY.md).

        Privacy classes: `closed-token` one value of a closed list in the code; `number`;
        `flag`; `version` x.y.z; `code-location` frames or a hash of frames of our own binary
        (no names, no paths); `pseudonymous-id` a random ID; `random-id` new at each launch;
        `build` facts of the build or OS; `locale` the language and region codes.

        ## Events (OTLP log records)

        | Event | Status | Attributes | Description |
        |---|---|---|---|

        """
        for e in events { out += row(e) }
        out += """

        ## Spans (OTLP traces)

        Each flow is one trace. Every span has `mtr.outcome`; a failed one has `mtr.error.code` and
        `mtr.error.number`.

        | Span | Kind | Attributes | Description |
        |---|---|---|---|

        """
        for s in spans {
            out += "| `\(s.name)` | \(s.kind) | \(s.attributes.map { "`\($0)`" }.joined(separator: ", ")) | \(cell(s.description)) |\n"
        }
        out += """

        ## Attributes

        | Attribute | Type | Values | Unit | On | Absent when | Privacy | Source |
        |---|---|---|---|---|---|---|---|

        """
        for a in attributes { out += row(a) }
        out += """

        ## Resource (on every event and span)

        | Attribute | Type | Description | Privacy |
        |---|---|---|---|

        """
        for r in resource + structural {
            out += "| `\(r.name)` | \(r.type) | \(cell(r.description)) | \(r.privacy) |\n"
        }
        out += """

        ## Release downloads (from GitHub, not from the app)

        `scripts/release-stats.sh` reads these public counts, and sends them with `--send`. The app and
        its users have no part in it.

        | Event | Status | Attributes | Description |
        |---|---|---|---|

        """
        for e in releaseStats.events { out += row(e) }
        out += """

        | Attribute | Type | Values | Unit | On | Absent when | Privacy | Source |
        |---|---|---|---|---|---|---|---|

        """
        for a in releaseStats.attributes { out += row(a) }
        return out
    }

    private func patternText(_ type: String) -> String {
        switch type {
        case "int": "integer"
        case "bool": "true, false"
        case "version": "x.y.z"
        case "frames": "`<UUID>+0x<hex>` list"
        case "hash": "16 hex"
        case "phase": "`<flow>.<step>`, `<flow>`, `idle`"
        default: "-"
        }
    }
}

// MARK: Allowed values: the token type of each token attribute, from the code

/// Each token attribute's raw values, read from its Swift type.
private let tokenTypes: [String: [String]] = {
    func v<T: CaseIterable & RawRepresentable>(_ t: T.Type) -> [String] where T.RawValue == String { T.allCases.map(\.rawValue) }
    return [
        "DiagCode": v(DiagCode.self), "FlowOutcome": v(FlowOutcome.self), "SpanName": v(SpanName.self),
        "FlowStep": v(FlowStep.self), "AXStep": v(AXStep.self), "DurationBucket": v(DurationBucket.self),
        "SizeClass": v(SizeClass.self), "OpenSource": v(OpenSource.self), "OpenMode": v(OpenMode.self),
        "OpenRefusedReason": v(OpenRefusedReason.self), "SelectionState": v(SelectionState.self),
        "PagesVariant": v(PagesVariant.self), "CommitKind": v(CommitKind.self), "CommitTarget": v(CommitTarget.self),
        "BaselinePath": v(BaselinePath.self), "PagesUILanguage": v(PagesUILanguage.self),
        "MenuLookup": v(MenuLookup.self), "MenuReadStage": v(MenuReadStage.self), "PagesAccess": v(PagesAccess.self), "MouseSource": v(MouseSource.self), "FrontApp": v(FrontApp.self), "InstallAge": v(InstallAge.self),
        "AlertAction": v(AlertAction.self), "BuildChannel": v(BuildChannel.self),
        "AXChange": v(AXChange.self), "AXTrigger": v(AXTrigger.self), "MinutesBucket": v(MinutesBucket.self),
        "ErrorSource": v(ErrorSource.self), "Severity": v(Severity.self),
        "EditorOutcome": v(EditorOutcome.self), "EditorWork": v(EditorWork.self), "HoursBucket": v(HoursBucket.self), "SecondsBucket": v(SecondsBucket.self),
        "ExportFormat": v(ExportFormat.self), "PrefsKey": v(PrefsKey.self),
    ]
}()

/// A sample value of each attribute, of its real type (test 3).
private func sample(_ a: LayerAttribute) -> TelemetryValue? {
    switch a.type {
    case "int": return .int(7)
    case "bool": return .bool(true)
    case "version": return .version(AppVersion(major: 1, minor: 2, patch: 3))
    case "frames": return .frames([FrameRef(image: UUID(), offset: 0x1f2e)])
    case "hash": return .token(StackHash(rawValue: "0123456789abcdef")!)
    case "phase": return .token(FlowPhase(.commit, .baseline))
    case "token":
        switch a.token_type {
        case "DiagCode": return .token(DiagCode.noCopyAnswer)
        case "FlowOutcome": return .token(FlowOutcome.nothingInserted)
        case "SpanName": return .token(SpanName.commit)
        case "FlowStep": return .token(FlowStep.paste)
        case "AXStep": return .token(AXStep.allCases[0])
        case "DurationBucket": return .token(DurationBucket.under500)
        case "SizeClass": return .token(SizeClass.m)
        case "OpenSource": return .token(OpenSource.hotKey)
        case "OpenMode": return .token(OpenMode.allCases[0])
        case "OpenRefusedReason": return .token(OpenRefusedReason.allCases[0])
        case "SelectionState": return .token(SelectionState.allCases[0])
        case "PagesVariant": return .token(PagesVariant.allCases[0])
        case "CommitKind": return .token(CommitKind.close)
        case "CommitTarget": return .token(CommitTarget.allCases[0])
        case "BaselinePath": return .token(BaselinePath.menu)
        case "PagesUILanguage": return .token(PagesUILanguage.allCases[0])
        case "MenuLookup": return .token(MenuLookup.allCases[0])
        case "MouseSource": return .token(MouseSource.eventTap)
        case "MenuReadStage": return .token(MenuReadStage.menuBar)
        case "PagesAccess": return .token(PagesAccess.notForPages)
        case "FrontApp": return .token(FrontApp.pages)
        case "AlertAction": return .token(AlertAction.ok)
        case "BuildChannel": return .token(BuildChannel.release)
        case "AXChange": return .token(AXChange.grantedLater)
        case "AXTrigger": return .token(AXTrigger.hotkey)
        case "MinutesBucket": return .token(MinutesBucket.under5)
        case "ErrorSource": return .token(ErrorSource.keyhold)
        case "Severity": return .token(Severity.fault)
        case "EditorOutcome": return .token(EditorOutcome.commit)
        case "EditorWork": return .token(EditorWork.panel)
        case "HoursBucket": return .token(HoursBucket.under8)
        case "SecondsBucket": return .token(SecondsBucket.under60)
        case "ExportFormat": return .token(ExportFormat.latex)
        case "PrefsKey": return .token(PrefsKey.fastInsert)
        default: return nil // planned, with no token type yet
        }
    default: return nil
    }
}

// MARK: 1. The rendered markdown

@Test func semanticLayerMarkdownIsTheRenderOfTheJSON() throws {
    let rendered = try Layer.load().render()
    if ProcessInfo.processInfo.environment["MTR_RENDER_SEMANTIC_LAYER"] == "1" {
        try rendered.write(to: Layer.markdown, atomically: true, encoding: .utf8)
    }
    let committed = try String(contentsOf: Layer.markdown, encoding: .utf8)
    #expect(committed == rendered, "run MTR_RENDER_SEMANTIC_LAYER=1 swift test --filter SemanticLayer")
}

// MARK: 2. Code and layer list the same names

@Test(.ownDefaults) func semanticLayerListsEveryEventSpanAndAttributeOfTheCode() throws {
    let layer = try Layer.load()
    #expect(layer.events.map(\.name) == TelemetryEvent.allCases.map(\.rawValue))
    #expect(layer.attributes.map(\.name) == TelemetryAttribute.allCases.map(\.rawValue))
    #expect(layer.spans.map(\.name) == SpanName.allCases.map(\.rawValue) + FlowStep.allCases.map(\.rawValue))
    let resourceKeys = TelemetryResource.attributes(build: BuildInfo(info: [:]), defaults: testDefaults("layer"))
        .map(\.key)
    #expect(layer.resource.map(\.name) == resourceKeys)
    // Every attribute an event or span names is in the layer.
    let names = Set(layer.attributes.map(\.name))
    for e in layer.events { #expect(Set(e.attributes).isSubset(of: names), "\(e.name)") }
    for s in layer.spans { #expect(Set(s.attributes).isSubset(of: names), "\(s.name)") }
}

@Test func semanticLayerTokenValuesAreTheCodesValues() throws {
    let layer = try Layer.load()
    for a in layer.attributes where a.type == "token" {
        guard let t = a.token_type else {
            #expect(a.status == "planned", "\(a.name): a token attribute needs its token_type")
            continue
        }
        let code = try #require(tokenTypes[t], "\(a.name): unknown token type \(t)")
        #expect(a.values == code, "\(a.name): the layer's values are not \(t)'s")
    }
    #expect(layer.resource.first { $0.name == "mtr.install.age" }?.values == tokenTypes["InstallAge"])
}

/// A value has no case for free text (#313): the cases of `TelemetryValue` are exactly these.
@Test func telemetryValueHasNoFreeTextCase() throws {
    let source = try String(contentsOf: Layer.root.appending(path: "Sources/Diagnostics/Telemetry.swift"), encoding: .utf8)
    let body = try #require(source.range(of: "public enum TelemetryValue: Sendable {").map { source[$0.upperBound...] })
    let decl = body[..<(body.range(of: "\n}")?.lowerBound ?? body.endIndex)]
    let cases = decl.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { $0.hasPrefix("case ") }
    #expect(cases == ["case int(Int)", "case double(Double)", "case bool(Bool)", "case token(any TelemetryToken)",
                      "case version(AppVersion)", "case frames([FrameRef])"],
            "a new TelemetryValue case needs the semantic layer and this test first")
}

// MARK: 3. Encoded samples hold only layer names and allowed values

@Test(.ownDefaults) func encodedSamplesHoldOnlyLayerNamesAndAllowedValues() throws {
    let layer = try Layer.load()
    var items: [ExportItem] = []
    for e in layer.events {
        var attrs: [TelemetryAttribute: TelemetryValue] = [:]
        for name in e.attributes {
            let a = try #require(layer.attribute(name))
            if let v = sample(a) { attrs[TelemetryAttribute(rawValue: name)!] = v }
        }
        items.append(ExportItem(event: TelemetryRecord(event: TelemetryEvent(rawValue: e.name)!, attributes: attrs, time: Date())))
    }
    let resource = OTLP.resource(TelemetryResource.attributes(build: BuildInfo(info: [:]),
                                                             defaults: testDefaults("layer")))
    let scope = OTLP.Scope(name: "test", version: "1")
    let logs = try JSONSerialization.jsonObject(with: OTLP.logs(items, resource: resource, scope: scope)) as! [String: Any]
    let records = (((logs["resourceLogs"] as! [[String: Any]])[0]["scopeLogs"] as! [[String: Any]])[0]["logRecords"] as! [[String: Any]])
    #expect(records.count == layer.events.count)
    let known = Set(layer.attributes.map(\.name) + layer.structural.map(\.name))
    let eventNames = Set(layer.events.map(\.name))
    for r in records {
        for kv in r["attributes"] as! [[String: Any]] {
            let key = kv["key"] as! String
            #expect(known.contains(key), "\(key) is not in the semantic layer")
            let value = kv["value"] as! [String: Any]
            let strings = (value["stringValue"] as? String).map { [$0] }
                ?? ((value["arrayValue"] as? [String: Any])?["values"] as? [[String: Any]])?.compactMap { $0["stringValue"] as? String } ?? []
            for s in strings { #expect(allowed(s, for: key, layer: layer, events: eventNames), "\(key) = \(s)") }
        }
    }
}

private func allowed(_ s: String, for key: String, layer: Layer, events: Set<String>) -> Bool {
    if key == "event.name" { return events.contains(s) }
    guard let a = layer.attribute(key) else { return false }
    switch a.type {
    case "token": return a.values?.contains(s) ?? false
    case "version": return s.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil
    case "frames": return s.range(of: #"^[0-9A-F-]{36}\+0x[0-9a-f]+$"#, options: .regularExpression) != nil
    case "hash": return s.range(of: #"^[0-9a-f]{16}$"#, options: .regularExpression) != nil
    case "phase": return FlowPhase(rawValue: s) != nil
    default: return false
    }
}

// MARK: 4. Network code only in the exporter

@Test func networkCodeIsOnlyInTheExporterAndTheReportRelay() throws {
    let patterns = ["URLSession", "NWConnection", "CFNetwork", "NSURLConnection", "import Network"]
    var bad: [String] = []
    let sources = Layer.root.appending(path: "Sources")
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
    // Report a Bug (#371) sends what the user submits to the report relay: user-started, not
    // telemetry, and named here so a new network call elsewhere still fails.
    let allowed = ["/Sources/Telemetry/Export/", "/Sources/EditorUI/ReportRelay.swift"]
    for case let file as URL in files where file.pathExtension == "swift" {
        guard !allowed.contains(where: { file.path.contains($0) }) else { continue }
        let text = try String(contentsOf: file, encoding: .utf8)
        for p in patterns where text.contains(p) { bad.append("\(file.path.replacingOccurrences(of: Layer.root.path + "/", with: "")): \(p)") }
    }
    #expect(bad.isEmpty, "network code outside Sources/Telemetry/Export:\n\(bad.joined(separator: "\n"))")
}

// MARK: 5. The CLI and the libraries do not depend on Telemetry

@Test func onlyTheAppDependsOnTelemetry() throws {
    let package = try String(contentsOf: Layer.root.appending(path: "Package.swift"), encoding: .utf8)
    // name -> dependencies, from `.target(name: "X", dependencies: [...])` and its variants.
    var deps: [String: [String]] = [:]
    let regex = try NSRegularExpression(pattern: #"\.(?:executableTarget|target)\(\s*name:\s*"(\w+)"(?:,\s*dependencies:\s*\[([^\]]*)\])?"#)
    for m in regex.matches(in: package, range: NSRange(package.startIndex..., in: package)) {
        let name = String(package[Range(m.range(at: 1), in: package)!])
        let list = Range(m.range(at: 2), in: package).map { String(package[$0]) } ?? ""
        deps[name] = list.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"\n")) }
            .filter { !$0.isEmpty }
    }
    #expect(deps["Telemetry"] != nil, "the parse found the targets")
    func reaches(_ target: String, _ seen: Set<String> = []) -> Bool {
        guard !seen.contains(target) else { return false }
        return (deps[target] ?? []).contains { $0 == "Telemetry" || reaches($0, seen.union([target])) }
    }
    for t in ["mtr", "MathCore", "MathLayout", "MathExport", "EditorUI", "PagesBridge", "Diagnostics"] {
        #expect(deps[t] != nil, "\(t) is in Package.swift")
        #expect(!reaches(t), "\(t) depends on Telemetry")
    }
}

// MARK: 6. No ingest key in the repository

@Test func noIngestKeyIsInTheRepository() throws {
    let git = Process()
    git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    git.arguments = ["-C", Layer.root.path, "ls-files", "-z"]
    let pipe = Pipe()
    git.standardOutput = pipe
    try git.run()
    let listing = pipe.fileHandleForReading.readDataToEndOfFile()
    git.waitUntilExit()
    let files = String(decoding: listing, as: UTF8.self).split(separator: "\0").map(String.init)
    #expect(files.count > 50, "git listed the tracked files")
    // An ingest key, or a value after the header name in an OTEL_EXPORTER_OTLP_HEADERS string.
    // The tests' made-up keys ("secret-key-...", "dummy...") are fine.
    let patterns = [#"hcaik_[A-Za-z0-9]{8,}"#, #"x-honeycomb-team=(?!secret-key|dummy)[A-Za-z0-9_]{6,}"#]
    var bad: [String] = []
    for f in files where !f.hasSuffix(".png") && !f.hasSuffix(".pdf") {
        guard let text = try? String(contentsOf: Layer.root.appending(path: f), encoding: .utf8) else { continue }
        for p in patterns where text.range(of: p, options: .regularExpression) != nil { bad.append("\(f): \(p)") }
    }
    #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
}

// MARK: 7. What users read (#327)

/// PRIVACY.md names each event of the layer, and the README links PRIVACY.md.
@Test func privacyNamesEveryEventAndTheReadmeLinksIt() throws {
    let privacy = try String(contentsOf: Layer.root.appending(path: "PRIVACY.md"), encoding: .utf8)
    for e in try Layer.load().events {
        #expect(privacy.contains("`\(e.name)`"), "PRIVACY.md does not name \(e.name)")
    }
    let readme = try String(contentsOf: Layer.root.appending(path: "README.md"), encoding: .utf8)
    #expect(readme.contains("](PRIVACY.md"))
    #expect(readme.contains("## Telemetry"))
}
