// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Foundation
import Diagnostics

// Help, Report a Bug and Copy Diagnostics (#282, #328, #371). Copy Diagnostics puts text on
// the clipboard after the user sees it. Report a Bug sends a report only when the user presses
// Send in its form (BugReport.swift). Both only run when the user chooses them.

/// The project's links.
public enum SupportLinks {
    public static let repository = "https://github.com/johnib/mathtype-revival"
    public static let helpURL = URL(string: repository + "/blob/main/docs/user-guide.md")!
}

/// Takes the user's home folder, user name, host name, keys and secret headers out of text.
public struct Redactor: Sendable {
    let home: String
    let user: String
    let host: String

    public init(home: String = NSHomeDirectory(), user: String = NSUserName(),
                host: String = ProcessInfo.processInfo.hostName) {
        self.home = home
        self.user = user
        self.host = host
    }

    /// Key-like tokens and secret headers.
    static let patterns: [NSRegularExpression] = [
        #"(?i)\b(authorization|x-honeycomb-team|x-api-key|api[-_]?key|token|password|secret)\s*[:=]\s*\S+(\s+\S+)?"#,
        #"\bsk-[A-Za-z0-9_-]{8,}"#,
        #"\bgh[pousr]_[A-Za-z0-9]{16,}"#,
        // Long key-like runs; a UUID (the session and install IDs, #328) is not a key.
        #"\b(?![0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\b)[A-Za-z0-9+/_-]{32,}={0,2}"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    public func redact(_ text: String) -> String {
        var s = text
        if !home.isEmpty { s = s.replacingOccurrences(of: home, with: "~") }
        if !host.isEmpty { s = Self.replace(host, in: s, with: "<host>") }
        let shortHost = host.split(separator: ".").first.map(String.init) ?? ""
        if shortHost.count > 2 { s = Self.replace(shortHost, in: s, with: "<host>") }
        if user.count > 1 { s = Self.replace(user, in: s, with: "<user>") }
        for p in Self.patterns {
            s = p.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "<redacted>")
        }
        return s
    }

    /// Replaces a name. A short one ("tim", "mac") is a part of other words too ("time", "macOS"), so only
    /// the whole word is replaced (#509).
    private static func replace(_ name: String, in text: String, with mark: String) -> String {
        guard name.count < 5 else { return text.replacingOccurrences(of: name, with: mark) }
        let word = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: name) + "(?![\\p{L}\\p{N}])"
        return text.replacingOccurrences(of: word, with: mark, options: .regularExpression)
    }
}

/// The text Copy Diagnostics makes: versions, states and the last log lines. It reads none of
/// the user's equations, documents, clipboard or settings values.
public enum DiagnosticsReport {
    public struct Inputs: Sendable {
        public var appVersion, build, commit, bundleID, signature, buildKind: String
        /// The version as the user sees it (#481), when it says more than `appVersion`.
        public var versionText: String?
        public var macOS, arch: String
        public var pagesVersion: String?
        public var pagesLanguage: String?
        public var pagesRunning: Bool
        public var accessibility: Bool
        public var hotKey: String
        public var lastErrorReference: String?
        public var fastInsert: Bool
        /// The state of the key hold's event tap (#328).
        public var eventTap: String = "not used yet"
        /// "on", or "off (<reasons>)" (#314); never the ingest key.
        public var telemetry: String = "off"
        /// This run's random ID, and the install's if there is one (#314).
        public var sessionID: String?
        public var installID: String?
        /// One line per kept MetricKit report, newest first (#323). Read where the text is
        /// built, off the main thread.
        public var crashReports: @Sendable () -> [String] = { [] }

        public init(appVersion: String, build: String, commit: String, bundleID: String, signature: String,
                    buildKind: String, macOS: String, arch: String, pagesVersion: String?, pagesLanguage: String?,
                    pagesRunning: Bool, accessibility: Bool, hotKey: String, lastErrorReference: String?,
                    fastInsert: Bool) {
            self.appVersion = appVersion; self.build = build; self.commit = commit; self.bundleID = bundleID
            self.signature = signature; self.buildKind = buildKind; self.macOS = macOS; self.arch = arch
            self.pagesVersion = pagesVersion; self.pagesLanguage = pagesLanguage; self.pagesRunning = pagesRunning
            self.accessibility = accessibility; self.hotKey = hotKey; self.lastErrorReference = lastErrorReference
            self.fastInsert = fastInsert
        }
    }

    /// How many log lines go in.
    public static let logLineLimit = 400

    public static func make(_ i: Inputs, logLines: [String], history: DiagnosticsHistory = DiagnosticsHistory(flows: [], errors: []),
                            redactor: Redactor = Redactor()) -> String {
        var out = ["## \(AppInfo.name) diagnostics", ""]
        out += [
            "- App: \(i.versionText ?? i.appVersion), build \(i.build), commit \(i.commit), \(i.buildKind)",
            "- Bundle ID: \(i.bundleID), signature: \(i.signature)",
            "- macOS: \(i.macOS) (\(i.arch))",
            "- Pages: " + (i.pagesVersion.map { "\($0), language \(i.pagesLanguage ?? "?"), \(i.pagesRunning ? "running" : "not running")" } ?? "not installed"),
            "- Accessibility: \(i.accessibility ? "allowed" : "not allowed")",
            "- Cmd+E: \(i.hotKey)",
            "- Last error: \(i.lastErrorReference ?? "none")",
            "- Fast insert: \(i.fastInsert ? "on" : "off")",
            "- Key hold (event tap): \(i.eventTap)",
            "- Telemetry: \(i.telemetry)",
            "- Session ID: \(i.sessionID ?? "none")",
            "- Install ID: \(i.installID ?? "none")",
            "",
        ]
        let crashes = i.crashReports()
        out += [
            "### Crash and hang reports from macOS (\(crashes.count))",
            "```",
        ]
        // "None" is not a proof that there was no crash: MetricKit gives a report later, or never (#509).
        out += crashes.isEmpty ? [
            "none: macOS (MetricKit) gave the app no report. After a crash it comes at the next launch or later.",
            "macOS keeps its own crash reports in ~/Library/Logs/DiagnosticReports.",
        ] : crashes
        out += [
            "```",
            "",
            "### Last \(history.flows.count) flows",
            "```",
        ]
        out += history.flows.isEmpty ? ["none recorded"] : history.flows
        out += [
            "```",
            "",
            "### Last \(history.errors.count) errors",
            "```",
        ]
        out += history.errors.isEmpty ? ["none recorded"] : history.errors
        out += [
            "```",
            "",
            "### Last \(min(logLines.count, logLineLimit)) log lines",
            "```",
        ]
        out += logLines.suffix(logLineLimit)
        out.append("```")
        return redactor.redact(out.joined(separator: "\n"))
    }

    /// This process's last log lines (`Diag.recent`), oldest first.
    public static func recentLogLines(limit: Int = logLineLimit) -> [String] {
        Array(Diag.recent.all.suffix(limit))
    }

    /// The whole text, built off the main thread. `defaults` gives only the fast insert flag.
    public static func collect(defaults: UserDefaults, extra: Inputs) async -> String {
        var i = extra
        i.fastInsert = i.fastInsert || defaults.bool(forKey: "MTRFastInsert")
        let inputs = i
        return await Task.detached(priority: .userInitiated) { make(inputs, logLines: recentLogLines(), history: DiagnosticsHistory.read(Diag.file)) }.value
    }
}

/// What the support items need from the system (tests replace it).
@MainActor
public protocol SupportEnvironment: AnyObject {
    func open(_ url: URL)
    func copy(_ text: String)
    /// Shows the text in an editable sheet; nil: cancelled.
    func preview(_ text: String) -> String?
    /// The Report a Bug form with `start` in it, and why it is back when it is (#549); nil: cancelled.
    func reportForm(_ start: ReportForm, problem: String?) -> ReportForm?
    /// A short message to the user.
    func tell(_ message: String)
    /// Shows the user guide's page in the Help window (#379).
    func showGuide(html: String)
    /// Brings the app to the front, at the menu click (#397).
    func bringToFront()
    /// The About panel with this version text (#481).
    func showAbout(version: String)
}

public extension SupportEnvironment {
    func bringToFront() {}
    func showGuide(html: String) {}
    func showAbout(version: String) {}
}

/// What the standard About panel shows.
@MainActor
enum AboutPanel {
    static func options(version: String) -> [NSApplication.AboutPanelOptionKey: Any] {
        // The panel writes "Version " itself, and the build number after it, in parentheses. With no
        // build number it writes no parentheses.
        let number = version.hasPrefix("Version ") ? String(version.dropFirst(8)) : version
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let notice = NSAttributedString(string: AppInfo.trademarkNotice, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: centered,
        ])
        return [.applicationVersion: number, .version: "", .credits: notice]
    }
}

/// The real one: the browser, the general pasteboard and an alert with an editable text view.
@MainActor
public final class SystemSupportEnvironment: SupportEnvironment {
    /// Brings the app to the front before each alert: the items open from the menu-bar icon
    /// while Pages is in front, and the user must be able to type at once.
    let activate: @MainActor () -> Void

    public init(activate: @escaping @MainActor () -> Void = { NSApp.activate() }) {
        self.activate = activate
    }
    public func open(_ url: URL) { NSWorkspace.shared.open(url) }
    public func bringToFront() { activate() }
    public func showGuide(html: String) {
        let controller = GuideWindowController.shared ?? GuideWindowController()
        GuideWindowController.shared = controller
        controller.show(html: html)
    }
    public func showAbout(version: String) {
        NSApp.orderFrontStandardAboutPanel(options: AboutPanel.options(version: version))
    }
    public func copy(_ text: String) {
        let pb = UserClipboard.pasteboard
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
    public func preview(_ text: String) -> String? {
        activate()
        let alert = AppAlert.make()
        alert.messageText = "Copy Diagnostics"
        alert.informativeText = "This text goes on the clipboard. It has the versions, states and the app's "
            + "last log lines, and no equation, document or clipboard content. You can change it first."
        alert.addButton(withTitle: "Copy")
        alert.addButton(withTitle: "Cancel")
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 280))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let view = NSTextView(frame: scroll.bounds)
        view.isEditable = true
        view.isRichText = false
        view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        view.string = text
        view.autoresizingMask = [.width]
        view.setAccessibilityLabel("Diagnostics text")
        scroll.documentView = view
        alert.accessoryView = scroll
        guard Presentation.presenter.runModal(alert) == .alertFirstButtonReturn else { return nil }
        return view.string
    }

    public func reportForm(_ start: ReportForm, problem: String?) -> ReportForm? {
        activate()
        let alert = AppAlert.make()
        alert.messageText = ReportMessages.formTitle
        alert.informativeText = (problem.map { $0 + "\n\n" } ?? "") + ReportMessages.formText
        alert.addButton(withTitle: ReportMessages.send)
        alert.addButton(withTitle: "Cancel")
        func label(_ s: String) -> NSTextField {
            let l = NSTextField(wrappingLabelWithString: s)
            l.preferredMaxLayoutWidth = 520
            return l
        }
        func textArea(_ s: String, height: CGFloat, name: String, mono: Bool) -> (NSScrollView, NSTextView) {
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: height))
            scroll.hasVerticalScroller = true
            scroll.borderType = .bezelBorder
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
            scroll.widthAnchor.constraint(equalToConstant: 520).isActive = true
            let view = NSTextView(frame: scroll.bounds)
            view.isEditable = true
            view.isRichText = false
            view.font = mono ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 13)
            view.string = s
            view.autoresizingMask = [.width]
            view.setAccessibilityLabel(name)
            scroll.documentView = view
            return (scroll, view)
        }
        let (whatScroll, what) = textArea(start.whatHappened, height: 90, name: ReportMessages.whatLabel, mono: false)
        let email = NSTextField(string: start.email)
        email.placeholderString = "name@example.com"
        email.setAccessibilityName("Email")
        let (diagScroll, diag) = textArea(start.diagnostics, height: 200, name: "Diagnostics text", mono: true)
        let stack = NSStackView(views: [label(ReportMessages.whatLabel), whatScroll,
                                        label(ReportMessages.emailLabel), email,
                                        label(ReportMessages.diagnosticsLabel), diagScroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: 520, height: stack.fittingSize.height)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = what
        guard Presentation.presenter.runModal(alert) == .alertFirstButtonReturn else { return nil }
        return ReportForm(whatHappened: what.string, email: email.stringValue, diagnostics: diag.string)
    }

    public func tell(_ message: String) {
        activate()
        let alert = AppAlert.make()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        _ = Presentation.presenter.runModal(alert)
    }
}

/// Help, Report a Bug and Copy Diagnostics, for the Help menu and the status item menu (they
/// work with the editor closed).
@MainActor
public final class SupportActions: NSObject {
    let environment: SupportEnvironment
    /// "Version 0.2.1", and the commit for a build that is not a release (#481).
    let version: String
    let inputs: @MainActor () -> DiagnosticsReport.Inputs
    let logLines: @Sendable () -> [String]
    /// Sends reports and keeps the ones that wait (#371).
    public let outbox: ReportOutbox
    let installID: @MainActor () -> String

    public init(environment: SupportEnvironment = SystemSupportEnvironment(), version: String,
                inputs: @escaping @MainActor () -> DiagnosticsReport.Inputs,
                logLines: @escaping @Sendable () -> [String] = { DiagnosticsReport.recentLogLines() },
                outbox: ReportOutbox = ReportOutbox(transport: RelayTransport(endpoint: RelayTransport.endpoint())),
                installID: @escaping @MainActor () -> String = { ReportIdentity.installID() }) {
        self.environment = environment
        self.version = version
        self.inputs = inputs
        self.logLines = logLines
        self.outbox = outbox
        self.installID = installID
    }

    /// `forReport`: a report ends in the public bug list, so it leaves out the telemetry
    /// install ID, which joins all runs of this copy of the app.
    func text(forReport: Bool = false) async -> String {
        var i = inputs()
        i.versionText = version
        if forReport { i.installID = "left out of reports" }
        let filled = i, lines = logLines
        return await Task.detached(priority: .userInitiated) {
            DiagnosticsReport.make(filled, logLines: lines(), history: DiagnosticsHistory.read(Diag.file))
        }.value
    }

    // MARK: The version (#481)

    /// The version line for the menu of the menu bar icon. A click copies it.
    public func versionItem() -> NSMenuItem {
        let item = NSMenuItem(title: version, action: #selector(copyVersion(_:)), keyEquivalent: "")
        item.target = self
        item.toolTip = "Click to copy"
        return item
    }

    @objc func copyVersion(_ sender: Any?) { environment.copy(version) }

    /// Points About in the app menu of `menu` at `showAbout`.
    public func showAboutFrom(_ menu: NSMenu) {
        let items = menu.items.first?.submenu?.items ?? []
        for item in items where item.action == #selector(NSApplication.orderFrontStandardAboutPanel(_:)) {
            item.target = self
            item.action = #selector(showAbout(_:))
        }
    }

    @objc func showAbout(_ sender: Any?) { environment.showAbout(version: version) }

    /// The guide inside the app (#379); nil in a build without it (`swift run`).
    public var guideMarkdown: @MainActor () -> String? = { GuideMarkdown.bundled() }

    /// The guide that ships in the app, offline; the web page only when the app has none.
    @objc public func openHelp(_ sender: Any?) {
        if let md = guideMarkdown() {
            environment.showGuide(html: GuideMarkdown.page(md, onlineURL: SupportLinks.helpURL))
        } else {
            environment.open(SupportLinks.helpURL)
        }
    }

    // macOS lets the app come to the front only while the click is fresh; the dialogs open
    // after the diagnostics are collected, too late, so the app comes to the front here (#397).
    @objc public func copyDiagnosticsFromMenu(_ sender: Any?) {
        environment.bringToFront()
        Task { await copyDiagnostics() }
    }
    @objc public func reportBugFromMenu(_ sender: Any?) {
        environment.bringToFront()
        Task { await reportBug() }
    }

    /// Runs a modal form through `ModalQueue` (#415): from a main run loop block this task
    /// awaits, not inside the task's own main-queue job, so other main-actor work keeps running.
    func modal<T>(_ body: @escaping @MainActor () -> T) async -> T { await ModalQueue.result(body) }

    /// The text in an editable preview, then on the clipboard.
    public func copyDiagnostics() async {
        let t = await text()
        let env = environment
        guard let edited = await modal({ env.preview(t) }) else { return }
        environment.copy(edited)
        Diag.log(.diagnostics, .notice, "diagnostics copied")
    }

    // MARK: A report that was refused later (#615)

    /// In the menu of the menu bar icon, only while there is such a report. It takes no front: the user can be in Pages.
    public private(set) lazy var refusedItem: NSMenuItem = {
        let item = NSMenuItem(title: ReportMessages.refusedTitle, action: #selector(reportBugFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.isHidden = true
        return item
    }()

    /// Sends the reports that wait: at launch, every 30 minutes, and after a report that went out.
    public func sendWaitingReports() async {
        await outbox.flush()
        await showRefusedItem()
    }

    private func showRefusedItem() async { refusedItem.isHidden = await outbox.nextRefused() == nil }

    /// The form with the diagnostics; on Send, the report goes to the relay, or waits in the
    /// queue when the relay cannot be reached. The user hears which. When neither works, or the relay refuses
    /// the report, the form is back with the text, until the user sends or cancels it (#549, #557). It starts
    /// with a report that was refused later, if there is one.
    public func reportBug() async {
        let refused = await outbox.nextRefused()
        await sendReport(refused?.report)
        if let refused { await outbox.forget(refused) }
        await showRefusedItem()
    }

    private func sendReport(_ refused: BugReport?) async {
        let i = inputs()
        var form = ReportForm(whatHappened: "", email: "", diagnostics: "")
        if let refused {
            form = ReportForm(whatHappened: refused.whatHappened, email: refused.email ?? "", diagnostics: refused.diagnostics)
        } else {
            form.diagnostics = await text(forReport: true)
        }
        var problem = refused == nil ? nil : ReportMessages.refusedLater
        let env = environment
        while let filled = await modal({ [form, problem] in env.reportForm(form, problem: problem) }) {
            let report = BugReport.make(whatHappened: filled.whatHappened, email: filled.email,
                                        diagnostics: filled.diagnostics, inputs: i, installID: installID())
            switch await outbox.submit(report) {
            case .sent(let n):
                await modal { env.tell(ReportMessages.sent(n)) }
                await outbox.flush()
                return
            case .queued: return await modal { env.tell(ReportMessages.queued) }
            case .refused: (form, problem) = (filled, ReportMessages.refused)
            case .notSaved: (form, problem) = (filled, ReportMessages.notSaved)
            }
        }
    }

    public static let reportBugTitle = "Report a Bug…"
    public static let copyDiagnosticsTitle = "Copy Diagnostics…"
}

/// The app's signature kind and the CPU, for Copy Diagnostics.
public enum SigningInfo {
    public static var arch: String {
        #if arch(arm64)
        "arm64"
        #else
        "x86_64"
        #endif
    }

    /// "developer-id (TEAMID)", "local identity", "ad-hoc" or "unsigned".
    public static func kind(url: URL = Bundle.main.bundleURL) -> String {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return "unsigned" }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return "unsigned" }
        if let team = dict[kSecCodeInfoTeamIdentifier as String] as? String { return "developer-id (\(team))" }
        let flags = (dict[kSecCodeInfoFlags as String] as? UInt32) ?? 0
        if flags & 0x2 != 0 { return "ad-hoc" } // kSecCodeSignatureAdhoc
        return dict[kSecCodeInfoIdentifier as String] == nil ? "unsigned" : "local identity"
    }
}
