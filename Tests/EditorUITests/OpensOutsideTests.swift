// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation
import Testing
@testable import EditorUI

/// PRIVACY.md says all that the app opens outside. A new way to open something is one more line there and here (#616).
@MainActor
@Test(.noVisibleWindows) func privacySaysAllThatTheAppOpens() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let text = try String(contentsOf: root.appending(path: "PRIVACY.md"), encoding: .utf8)
    let start = try #require(text.range(of: "It opens something outside only when you click, and only this:"))
    let end = try #require(text.range(of: "### Bug reports", range: start.upperBound..<text.endIndex))
    let privacy = text[start.upperBound..<end.lowerBound]

    /// Each call in the sources, and the words in PRIVACY.md for it.
    let known: [(call: String, words: [String])] = [
        ("Activation.swift: NSWorkspace open(settingsURL)", ["Accessibility pane of System Settings"]),
        // The welcome, and the permission alert.
        ("AppSystem.swift: AccessibilityPermission.openSettings()", [FirstRun.openAccessibilityTitle, PagesPermission.continueTitle]),
        ("AppSystem.swift: AccessibilityPermission.request()", ["the question of macOS"]),
        ("Activation.swift: NSWorkspace openApplication", ["a second copy of the app"]),
        ("Guide.swift: NSWorkspace open(url)", ["A link in the Help window"]),
        ("Support.swift: NSWorkspace open(url)", ["In a build without the guide, also Help itself"]),
        ("Support.swift: environment.open(SupportLinks.helpURL)", ["In a build without the guide, also Help itself"]),
        ("PrivacyConsent.swift: NSWorkspace open($0)", ["telemetry notice"]),
        ("PrivacyConsent.swift: NSWorkspace open($0)", ["Privacy dialog"]),
        ("PrivacyConsent.swift: openURL(PrivacyLinks.whatIsSent)", [ConsentWindow(appName: "").whatLink.title]),
        ("PrivacyConsent.swift: openURL(PrivacyLinks.privacy)", [ConsentWindow(appName: "").privacyLink.title]),
        ("PrivacyConsent.swift: openURL(PrivacyLinks.privacy)", ["\"Privacy policy\" in the Privacy dialog"]),
        // The app itself, without a window: it only reads the clipboard.
        ("ClipboardFetch.swift: Process()", []),
        // `request()`: the question of macOS for the permission. The other one only looks.
        ("Activation.swift: AXIsProcessTrustedWithOptions", []),
        ("Activation.swift: AXIsProcessTrustedWithOptions", []),
    ]
    // All ways of macOS to open an address, a file or a program. `[^)]*`: up to the end of a short argument.
    let ways = #"NSWorkspace\.shared\.(open|openApplication|launch\w*|activateFileViewerSelecting|selectFile|recycle)\(|(environment|env)\.open\("#
        + #"|\bopenURL\(|AccessibilityPermission\.(openSettings|request)\(|openSystemSettings\w*\(|\bProcess\(|posix_spawn|\bsystem\(|NSAppleScript|NSUserAppleScriptTask|LSOpen\w+|\bpopen\(|NSSharingService|AXIsProcessTrustedWithOptions\("#
    var found: [String] = []
    let files = try #require(FileManager.default.enumerator(at: root.appending(path: "Sources"), includingPropertiesForKeys: nil))
    for case let file as URL in files where file.pathExtension == "swift" {
        for line in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n") {
            let code = line.components(separatedBy: " //").first ?? ""
            guard !code.trimmingCharacters(in: .whitespaces).hasPrefix("//"),
                  let call = code.range(of: "(\(ways))", options: .regularExpression) else { continue }
            let rest = code[call.lowerBound...]
            // The argument, when it is short; a call on more lines ends with its parenthesis.
            let argument = rest.range(of: #"^[^(]*\((settingsURL|url|\$0|[A-Za-z]+\.[A-Za-z]+)?\)"#, options: .regularExpression)
            // `NSWorkspace open`: another test looks for the call itself in the tests.
            let name = (argument.map { String(rest[$0]) } ?? String(code[call].dropLast())).replacing("NSWorkspace.shared.", with: "NSWorkspace ")
            found.append("\(file.lastPathComponent): \(name)")
        }
    }
    #expect(found.sorted() == known.map(\.call).sorted(), "a new one: say it in PRIVACY.md, then add it here")
    for (call, words) in known { for w in words { #expect(privacy.contains(w), "PRIVACY.md has no \"\(w)\" for \(call)") } }
}
