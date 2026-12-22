// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
import MathCore
import MathLayout

// Seeded property and fuzz tests. Every case comes from a fixed seed, so a failure
// message (seed + minimal JSON or op list) is a repro. Local knobs (environment):
//   PROPERTY_SEEDS=20000  more seeds per property (CI: 500)
//   PROPERTY_SEED=n       editor property: run only seed n
//   PROPERTY_TRACE=1      editor property: print each seed (find the seed of a crash)
//   PROPERTY_TRACE_OPS=1  editor property: print each op and the state before it
// A trap ends the test process, so it cannot be shrunk in-process: find the seed with
// PROPERTY_TRACE, then shrink by hand (or with an exit test) and add a KnownCrash.

enum Debug {
    static let env = ProcessInfo.processInfo.environment
    static let seed = env["PROPERTY_SEED"].flatMap(UInt64.init)
    static let traceSeeds = env["PROPERTY_TRACE"] != nil
    static let traceOps = env["PROPERTY_TRACE_OPS"] != nil
    static func log(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
}

/// A failure that has an open issue: matching cases are recorded as known issues.
struct KnownFailure: Sendable {
    /// e.g. "#73".
    var issue: String
    var matches: @Sendable (_ equation: Equation, _ failure: String) -> Bool
}

/// An equation that crashes the process (a trap cannot be caught): it is not run.
struct KnownCrash: Sendable {
    var issue: String
    var matches: @Sendable (_ equation: Equation) -> Bool
}

/// Runs `property` on one generated equation per seed. A failing case is shrunk to a
/// minimal equation and reported with its seed and JSON. Failures that match a
/// `KnownFailure` are recorded inside `withKnownIssue`, so CI stays green until the fix.
func checkProperty(_ name: String,
                   seeds: [UInt64] = Seeds.all,
                   generator: EquationGenerator = EquationGenerator(),
                   known: [KnownFailure] = [],
                   crashes: [KnownCrash] = [],
                   sourceLocation: SourceLocation = #_sourceLocation,
                   _ run: (Equation) -> String?) {
    let crashPrefix = "known crash "
    func property(_ eq: Equation) -> String? {
        if let c = crashes.first(where: { $0.matches(eq) }) { return crashPrefix + c.issue + " (not run)" }
        return run(eq)
    }
    var reported = 0
    var seen: Set<String> = []
    for seed in seeds {
        var rng = SeededRNG(seed: seed)
        let eq = generator.equation(&rng)
        guard let failure = property(eq) else { continue }
        if failure.hasPrefix(crashPrefix) {
            // Not run, so nothing to shrink: one known issue per crash kind.
            guard seen.insert(failure).inserted else { continue }
            let issue = String(failure.dropFirst(crashPrefix.count).prefix { $0 != " " })
            withKnownIssue("\(issue): \(name)", isIntermittent: true) {
                Issue.record(Comment(rawValue: "\(name), seed \(seed): \(failure)\nJSON: \(eq.json)"), sourceLocation: sourceLocation)
            }
            continue
        }
        // Shrink only the first few failures; the rest are usually the same bug.
        let stillFails: (Equation) -> Bool = { e in property(e).map { !$0.hasPrefix(crashPrefix) } ?? false }
        let minimal = reported < 5 ? Shrink.minimize(eq, stillFails) : eq
        let minFailure = property(minimal) ?? failure
        let key = minimal.json
        guard seen.insert(key).inserted else { continue }
        reported += 1
        let message = "\(name) failed, seed \(seed): \(minFailure)\nminimal JSON: \(key)"
        if let k = known.first(where: { $0.matches(minimal, minFailure) || $0.matches(eq, failure) }) {
            withKnownIssue("\(k.issue): \(name)", isIntermittent: true) {
                Issue.record(Comment(rawValue: message), sourceLocation: sourceLocation)
            }
        } else {
            Issue.record(Comment(rawValue: message), sourceLocation: sourceLocation)
        }
    }
}

/// A finite, non-negative value.
func isSane(_ v: Double) -> Bool { v.isFinite && v >= 0 }
func isFinite(_ r: CGRect) -> Bool {
    r.origin.x.isFinite && r.origin.y.isFinite && r.size.width.isFinite && r.size.height.isFinite
}

/// Loads every font the generator can ask for on one thread, before the parallel
/// chunks start: many first-time CoreText lookups at once can stall on the font
/// server (seen locally: every chunk waiting in XTCopyFontWithName).
enum FontWarmup {
    static let done: Bool = {
        FontTable.warmUp()
        var items: [Item] = Style.allCases.map { .char(Char("x", style: $0)) }
        for family in EquationGenerator.fontFamilies {
            for (b, i) in [(false, false), (true, false), (false, true), (true, true)] {
                items.append(.char(Char("x", font: FontChoice(family: family, bold: b, italic: i))))
            }
        }
        for k in TemplateKind.allCases { items.append(.template(Template(k))) }
        let engine = LinearLayout()
        for role in SizeRole.allCases { _ = engine.layout(Slot(items: items, size: role)) }
        return true
    }()
}
