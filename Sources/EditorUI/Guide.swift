// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import WebKit

// Help shows the user guide that ships inside the app (#379): docs/user-guide.md, copied into
// Resources by scripts/bundle.sh, turned into HTML here and shown in a window. It works
// offline; the online page is only a link at the top.

/// The small part of Markdown the user guide uses: headings, paragraphs, lists, tables, code
/// blocks, code spans, bold and links. Everything else is text, escaped.
public enum GuideMarkdown {
    /// Resources/user-guide.md of the app bundle at `bundleURL`.
    public static func bundled(in bundleURL: URL = Bundle.main.bundleURL) -> String? {
        let url = bundleURL.appending(path: "Contents/Resources/user-guide.md")
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// A whole page: no scripts and nothing loaded from anywhere.
    public static func page(_ markdown: String, onlineURL: URL) -> String {
        """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>\(escape(AppInfo.name)) Help</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 13px -apple-system, sans-serif; line-height: 1.5; max-width: 760px; margin: 16px auto; padding: 0 20px; }
        h1 { font-size: 22px; } h2 { font-size: 17px; margin-top: 28px; } h3 { font-size: 14px; }
        code { font: 12px ui-monospace, Menlo, monospace; background: rgba(127,127,127,.15); padding: 1px 4px; border-radius: 3px; }
        pre { background: rgba(127,127,127,.12); padding: 8px 10px; border-radius: 5px; overflow-x: auto; }
        pre code { background: none; padding: 0; }
        table { border-collapse: collapse; margin: 8px 0; }
        th, td { border: 1px solid rgba(127,127,127,.35); padding: 4px 8px; text-align: left; vertical-align: top; }
        .online { font-size: 12px; float: right; }
        </style></head><body>
        <p class="online"><a href="\(escape(onlineURL.absoluteString))">This guide online</a></p>
        \(body(markdown))
        </body></html>
        """
    }

    /// The HTML of the blocks.
    public static func body(_ markdown: String) -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var out: [String] = []
        var paragraph: [String] = []
        var list: (ordered: Bool, items: [String])?
        var i = 0

        func flushParagraph() {
            if !paragraph.isEmpty { out.append("<p>\(inline(paragraph.joined(separator: " ")))</p>") }
            paragraph = []
        }
        func flushList() {
            guard let l = list else { return }
            let tag = l.ordered ? "ol" : "ul"
            out.append("<\(tag)>" + l.items.map { "<li>\(inline($0))</li>" }.joined() + "</\(tag)>")
            list = nil
        }
        func flush() { flushParagraph(); flushList() }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flush()
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[i])
                    i += 1
                }
                out.append("<pre><code>\(escape(code.joined(separator: "\n")))</code></pre>")
                i += 1
                continue
            }
            if trimmed.isEmpty { flush(); i += 1; continue }
            if let h = heading(trimmed) {
                flush()
                out.append("<h\(h.level) id=\"\(slug(h.text))\">\(inline(h.text))</h\(h.level)>")
                i += 1
                continue
            }
            if trimmed.hasPrefix("|"), i + 1 < lines.count, isDivider(lines[i + 1]) {
                flush()
                var html = "<table><thead><tr>" + cells(trimmed).map { "<th>\(inline($0))</th>" }.joined()
                    + "</tr></thead><tbody>"
                i += 2
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    html += "<tr>" + cells(lines[i]).map { "<td>\(inline($0))</td>" }.joined() + "</tr>"
                    i += 1
                }
                out.append(html + "</tbody></table>")
                continue
            }
            if let item = listItem(trimmed) {
                flushParagraph()
                if let l = list, l.ordered != item.ordered { flushList() }
                if list == nil { list = (item.ordered, []) }
                list?.items.append(item.text)
                i += 1
                continue
            }
            // An indented line under a list item continues it.
            if list != nil, line.hasPrefix("  ") {
                list!.items[list!.items.count - 1] += " " + trimmed
                i += 1
                continue
            }
            flushList()
            paragraph.append(trimmed)
            i += 1
        }
        flush()
        return out.joined(separator: "\n")
    }

    static func heading(_ s: String) -> (level: Int, text: String)? {
        let hashes = s.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), s.dropFirst(hashes).first == " " else { return nil }
        return (hashes, s.dropFirst(hashes + 1).trimmingCharacters(in: .whitespaces))
    }

    static func listItem(_ s: String) -> (ordered: Bool, text: String)? {
        if s.hasPrefix("- ") || s.hasPrefix("* ") { return (false, String(s.dropFirst(2))) }
        let digits = s.prefix { $0.isNumber }
        if !digits.isEmpty, s.dropFirst(digits.count).hasPrefix(". ") {
            return (true, String(s.dropFirst(digits.count + 2)))
        }
        return nil
    }

    static func isDivider(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("|") && t.contains("-") && t.allSatisfy { "|-: ".contains($0) }
    }

    /// The cells of a table row; `\|` is a pipe inside a cell.
    static func cells(_ row: String) -> [String] {
        var t = row.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        var cells: [String] = []
        var current = ""
        var inCode = false
        var previous: Character = " "
        for c in t {
            if c == "`" { inCode.toggle() }
            if c == "|", !inCode, previous != "\\" { cells.append(current); current = ""; previous = c; continue }
            if c == "|", previous == "\\" { current.removeLast() }
            current.append(c)
            previous = c
        }
        cells.append(current)
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// GitHub's heading anchors: lower case, letters, digits, spaces and hyphens; spaces become hyphens.
    static func slug(_ s: String) -> String {
        let plain = s.replacingOccurrences(of: "`", with: "").lowercased()
        let kept = plain.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "-" || $0 == "_"
        }
        return String(String.UnicodeScalarView(kept)).replacingOccurrences(of: " ", with: "-")
    }

    /// Code spans first (kept as they are), then bold and links in the rest.
    static func inline(_ s: String) -> String {
        var out = ""
        let parts = s.components(separatedBy: "`")
        for (n, part) in parts.enumerated() {
            if n % 2 == 1, n < parts.count - 1 {
                out += "<code>\(escape(part))</code>"
            } else {
                out += (n % 2 == 1 ? "`" : "") + spans(escape(part))
            }
        }
        return out
    }

    private static func spans(_ s: String) -> String {
        var t = s.replacing(/\*\*(.+?)\*\*/) { "<strong>\($0.1)</strong>" }
        t = t.replacing(/\[([^\]]+)\]\(([^)\s]+)\)/) { m in
            let href = String(m.2)
            // Only web links and anchors; other targets stay text.
            guard href.hasPrefix("https://") || href.hasPrefix("http://") || href.hasPrefix("#") else {
                return String(m.1)
            }
            return "<a href=\"\(href)\">\(m.1)</a>"
        }
        return t
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// The Help window: the guide's HTML in a web view that loads nothing else. Web links open in
/// the browser; links inside the page scroll it.
@MainActor
final class GuideWindowController: NSWindowController, WKNavigationDelegate, NSWindowDelegate {
    static var shared: GuideWindowController?

    let webView: WKWebView
    /// The app that was in front before Help (the menu click activates us first, #397).
    var returnApp: NSRunningApplication?
    /// Gives the front back to `app` when Help closes (tests replace it).
    var giveFrontBack: @MainActor (NSRunningApplication) -> Void = { app in
        NSApp.yieldActivation(to: app)
        app.activate(from: .current)
    }
    /// Whether another window of ours stays (the editor): then the front stays ours.
    var otherWindowStays: @MainActor (NSWindow?) -> Bool = { help in
        NSApp.windows.contains { $0 !== help && $0.isVisible && $0.canBecomeMain }
    }

    init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 820, height: 640), configuration: config)
        let window = NSWindow(contentRect: webView.frame, styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "\(AppInfo.name) Help"
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("MTRGuideWindow")
        super.init(window: window)
        window.delegate = self
        webView.navigationDelegate = self
        webView.setAccessibilityLabel("\(AppInfo.name) Help")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(html: String, returnTo app: NSRunningApplication? = FrontAppTracker.shared.lastOther) {
        if window?.isVisible != true { returnApp = app }
        webView.loadHTMLString(html, baseURL: nil)
        if window?.isVisible != true { window?.center() }
        NSApp.activate()
        showWindow(nil)
    }

    /// Help closed and no window of ours is left: give the front back at once to the app that
    /// was there before. Left to macOS, the hand-over came late (and to another app, #410),
    /// and the first click on the menu-bar icon in that time did not open its menu.
    func windowWillClose(_ notification: Notification) {
        guard let app = returnApp, !app.isTerminated, app != .current, !otherWindowStays(window) else { return }
        returnApp = nil
        giveFrontBack(app)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated, let url = action.request.url,
           url.scheme == "https" || url.scheme == "http" {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        // The page itself (about:blank) and anchors inside it.
        decisionHandler(action.navigationType == .other || action.request.url?.fragment != nil ? .allow : .cancel)
    }
}

/// The last app other than ours that came to the front: where Help returns the front (#410).
/// The menu-bar click makes us active before Help opens, so the front app then is us.
@MainActor
public final class FrontAppTracker {
    static let shared = FrontAppTracker()
    /// Starts watching (the app calls it at launch, before any menu click).
    public static func start() { _ = shared }
    private(set) var lastOther: NSRunningApplication?
    private var observer: NSObjectProtocol?

    init(center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        let front = NSWorkspace.shared.frontmostApplication
        if front != .current { lastOther = front }
        observer = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                      queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.activated(app) }
        }
    }

    func activated(_ app: NSRunningApplication?) {
        if let app, app != .current { lastOther = app }
    }
}
