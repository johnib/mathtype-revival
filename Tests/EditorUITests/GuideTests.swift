// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Testing
@testable import EditorUI

// #379: Help shows the user guide that ships inside the app, offline. GitHub only as a link.

private let online = URL(string: "https://example.com/guide")!

@Test(.noVisibleWindows) func headingsGetAnchorsLikeGitHub() {
    let html = GuideMarkdown.body("# MathType Revival user guide\n\n## Cut, Paste and Select All\n### Copy as LaTeX or MathML")
    #expect(html.contains(#"<h1 id="mathtype-revival-user-guide">MathType Revival user guide</h1>"#))
    #expect(html.contains(#"<h2 id="cut-paste-and-select-all">Cut, Paste and Select All</h2>"#))
    #expect(html.contains(#"<h3 id="copy-as-latex-or-mathml">"#))
}

@Test(.noVisibleWindows) func tablesListsAndParagraphs() {
    let md = """
    Intro line one
    and line two.

    | Keys | What it does |
    |---|---|
    | Cmd+E (in Pages) | Open the editor |
    | Cmd+W | Close |

    1. Unzip it.
    2. Open it. The app
       lives in the menu bar.

    - a
    - b
    """
    let html = GuideMarkdown.body(md)
    #expect(html.contains("<p>Intro line one and line two.</p>"))
    #expect(html.contains("<table><thead><tr><th>Keys</th><th>What it does</th></tr></thead><tbody>"))
    #expect(html.contains("<tr><td>Cmd+E (in Pages)</td><td>Open the editor</td></tr>"))
    #expect(html.contains("<ol><li>Unzip it.</li><li>Open it. The app lives in the menu bar.</li></ol>"))
    #expect(html.contains("<ul><li>a</li><li>b</li></ul>"))
}

@Test(.noVisibleWindows) func inlineCodeBoldLinksAndEscaping() {
    let html = GuideMarkdown.body(#"Run `<mtable columnalign="left">` and `\begin{array}`, **bold**, [docs](https://x.example/a) and <script>x</script> & more."#)
    #expect(html.contains("<code>&lt;mtable columnalign=&quot;left&quot;&gt;</code>"))
    #expect(html.contains(#"<code>\begin{array}</code>"#))
    #expect(html.contains("<strong>bold</strong>"))
    #expect(html.contains(#"<a href="https://x.example/a">docs</a>"#))
    #expect(html.contains("&lt;script&gt;x&lt;/script&gt; &amp; more."))
    #expect(!html.contains("<script>"))
    // Inside code nothing is bold or a link.
    #expect(GuideMarkdown.body("`**a** [b](c)`").contains("<code>**a** [b](c)</code>"))
}

@Test(.noVisibleWindows) func codeBlocksStayAsTheyAre() {
    let html = GuideMarkdown.body("```sh\nlog stream --predicate 'a < b'\n**x**\n```")
    #expect(html.contains("<pre><code>log stream --predicate 'a &lt; b'\n**x**</code></pre>"))
}

@Test(.noVisibleWindows) func thePageLinksToTheOnlineGuideAndLoadsNothing() {
    let page = GuideMarkdown.page("# Guide", onlineURL: online)
    #expect(page.contains(#"<a href="https://example.com/guide">This guide online</a>"#))
    #expect(page.hasPrefix("<!DOCTYPE html>"))
    // Nothing from the network: no scripts, no remote styles or images.
    for bad in ["<script", "<link", "<img", "src="] { #expect(!page.contains(bad), "\(bad)") }
}

/// The shipped guide renders: every heading has an anchor, every table row has cells.
@Test(.noVisibleWindows) func theRealGuideRenders() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "docs/user-guide.md")
    let md = try String(contentsOf: url, encoding: .utf8)
    let html = GuideMarkdown.body(md)
    let headings = md.split(separator: "\n").filter { $0.hasPrefix("## ") }.count
    #expect(html.components(separatedBy: "<h2 id=").count - 1 == headings)
    #expect(!html.contains("|---"))
    #expect(html.contains("<table>"))
}

final class GuideEnv: SupportEnvironment {
    var opened: [URL] = []
    var guides: [String] = []
    func open(_ url: URL) { opened.append(url) }
    func copy(_ text: String) {}
    func preview(_ text: String) -> String? { nil }
    func showGuide(html: String) { guides.append(html) }
    func reportForm(_ start: ReportForm, problem: String?) -> ReportForm? { nil }
    func tell(_ message: String) {}
}

@MainActor
@Test(.noVisibleWindows) func helpShowsTheBundledGuideAndFallsBackToTheWebOnlyWithoutIt() {
    let env = GuideEnv()
    let support = SupportActions(environment: env, version: "Version 0.1.0", inputs: { DiagnosticsReportTestInputs.make() })
    support.guideMarkdown = { "# Bundled guide" }
    support.openHelp(nil)
    #expect(env.opened.isEmpty, "no web page")
    #expect(env.guides.count == 1 && env.guides[0].contains("Bundled guide"))
    support.guideMarkdown = { nil }
    support.openHelp(nil)
    #expect(env.opened == [SupportLinks.helpURL])
}

@Test(.noVisibleWindows) func theGuideIsReadFromTheAppsResources() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "mtr-guide-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let resources = dir.appending(path: "Contents/Resources")
    try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
    try "# Shipped".write(to: resources.appending(path: "user-guide.md"), atomically: true, encoding: .utf8)
    #expect(GuideMarkdown.bundled(in: dir) == "# Shipped")
    #expect(GuideMarkdown.bundled(in: FileManager.default.temporaryDirectory.appending(path: "none")) == nil)
}

enum DiagnosticsReportTestInputs {
    static func make() -> DiagnosticsReport.Inputs {
        DiagnosticsReport.Inputs(
            appVersion: "0.1.0", build: "1", commit: "c", bundleID: "b", signature: "s", buildKind: "debug",
            macOS: "27.3.0", arch: "arm64", pagesVersion: nil, pagesLanguage: nil, pagesRunning: false,
            accessibility: false, hotKey: "?", lastErrorReference: nil, fastInsert: false)
    }
}
