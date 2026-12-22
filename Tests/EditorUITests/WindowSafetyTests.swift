// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing

/// #339: a test run must not take the keyboard from the app in front. The editor shows its
/// windows through `Presentation.presenter`; only the `.noVisibleWindows` trait puts in the
/// offscreen one, so a test without it (run before any test with it) put real editor windows
/// on the screen and made them key. Every test in this target runs with the trait, and no test
/// makes a window key or activates the test process itself.
@Test func everyEditorUITestHidesItsWindows() throws {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "WindowSafetyTests.swift" }
    var missing: [String] = []
    var forbidden: [String] = []
    let calls = ["makeKeyAndOrderFront(", ".makeKey()", "orderFrontRegardless(", ".activate(", "activateIgnoringOtherApps"]
    for file in files {
        let text = try String(contentsOf: file, encoding: .utf8)
        // A suite with the trait: its tests are in `extension <Suite>` and inherit it.
        let suiteHasTrait = text.contains("@Suite(.noVisibleWindows")
        for (i, line) in text.components(separatedBy: "\n").enumerated() {
            let code = line.components(separatedBy: "//").first ?? ""
            let at = "\(file.lastPathComponent):\(i + 1)"
            if !suiteHasTrait, code.contains("@Test"), !code.contains(".noVisibleWindows") { missing.append(at) }
            if let c = calls.first(where: { code.contains($0) }) { forbidden.append("\(at) \(c)") }
        }
    }
    #expect(files.count > 20, "the scan found the test files")
    #expect(missing.isEmpty, "tests without .noVisibleWindows:\n\(missing.joined(separator: "\n"))")
    #expect(forbidden.isEmpty, "tests that make a window key or activate the process:\n\(forbidden.joined(separator: "\n"))")
}
