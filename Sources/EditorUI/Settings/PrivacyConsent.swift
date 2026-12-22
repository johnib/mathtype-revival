// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics

// The telemetry notice and Privacy settings (#316). Telemetry is on by default: the notice says so
// once, and Turn Off is one click, as large as the other button. The Privacy dialog changes the
// choice as easily. None of these windows is modal: they never hold up main-actor work
// (the commit, the Cmd+E open, #416).

/// What the Privacy windows need from the app (the Telemetry target, which EditorUI does not link).
@MainActor
public protocol PrivacyBackend: AnyObject {
    var consentGiven: Bool { get }
    /// Why telemetry cannot be turned on here ("Not in this build"), or nil.
    var hardOffText: String? { get }
    func setConsent(_ allowed: Bool) async
    func resetInstallID() async
    /// The last request bodies, byte for byte, and what waits to be sent.
    func dataSent() async -> (sent: [Data], queued: [Data])
}

/// The Preferences > Privacy… item's action, which the app delegate answers.
@MainActor
@objc public protocol PrivacyMenuTarget {
    func showPrivacySettings(_ sender: Any?)
}

public enum PrivacyLinks {
    public static let privacy = URL(string: SupportLinks.repository + "/blob/main/PRIVACY.md#telemetry")!
    public static let whatIsSent = URL(string: SupportLinks.repository + "/blob/main/docs/telemetry/semantic-layer.md")!
    public static let privacyTitle = "Privacy…"
}

/// A text button that opens a link (with the keyboard too: Tab, then Space).
@MainActor
private func linkButton(_ title: String, target: AnyObject, action: Selector) -> NSButton {
    let b = NSButton(title: title, target: target, action: action)
    b.isBordered = false
    b.attributedTitle = NSAttributedString(string: title, attributes: [
        .foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue,
        .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
    ])
    b.setAccessibilityRole(.link)
    b.setAccessibilityLabel(title)
    return b
}

@MainActor
private func wrappingLabel(_ text: String, frame: NSRect, bold: Bool = false) -> NSTextField {
    let l = NSTextField(wrappingLabelWithString: text)
    l.frame = frame
    if bold { l.font = .boldSystemFont(ofSize: NSFont.systemFontSize) }
    return l
}

/// The notice after the first run (#316): telemetry is on, and here is how to turn it off.
@MainActor
public final class ConsentWindow: NSObject, NSWindowDelegate {
    public static let heading = "Anonymous usage and error reports are on"
    public static let shareTitle = "Keep On"
    public static let declineTitle = "Turn Off"

    public let window: NSPanel
    public private(set) var shareButton: NSButton!
    public private(set) var declineButton: NSButton!
    public private(set) var whatLink: NSButton!
    public private(set) var privacyLink: NSButton!
    /// The answer: false for Turn Off. Called once.
    public var onAnswer: ((Bool) -> Void)?
    public var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    private var answered = false

    public init(appName: String) {
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 214),
                         styleMask: [.titled, .closable], backing: .buffered, defer: true)
        super.init()
        window.title = appName
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.delegate = self
        let c = window.contentView!
        let title = wrappingLabel(Self.heading, frame: NSRect(x: 20, y: 172, width: 420, height: 22), bold: true)
        let body = wrappingLabel("""
            To improve \(appName), the app sends how its features are used, how long its steps take, \
            errors and crashes. Never your equations, documents, clipboard, keys or names. You can turn this off \
            here, or any time in Preferences > Privacy.
            """, frame: NSRect(x: 20, y: 92, width: 420, height: 74))
        whatLink = linkButton("Show what is sent", target: self, action: #selector(openWhatIsSent(_:)))
        whatLink.frame = NSRect(x: 16, y: 66, width: 130, height: 20)
        privacyLink = linkButton("Privacy policy", target: self, action: #selector(openPrivacy(_:)))
        privacyLink.frame = NSRect(x: 150, y: 66, width: 110, height: 20)
        // Two buttons of the same size and style; neither is the default (Return does nothing).
        declineButton = NSButton(title: Self.declineTitle, target: self, action: #selector(decline(_:)))
        shareButton = NSButton(title: Self.shareTitle, target: self, action: #selector(share(_:)))
        for (i, b) in [declineButton!, shareButton!].enumerated() {
            b.bezelStyle = .rounded
            b.frame = NSRect(x: 20 + CGFloat(i) * 214, y: 18, width: 206, height: 32)
            b.setAccessibilityLabel(b.title)
        }
        title.setAccessibilityLabel(Self.heading)
        [title, body, whatLink!, privacyLink!, declineButton!, shareButton!].forEach { c.addSubview($0) }
        window.initialFirstResponder = declineButton
    }

    public func show() {
        window.center()
        Presentation.presenter.show(window)
    }

    @objc public func share(_ sender: Any?) { answer(true) }
    @objc public func decline(_ sender: Any?) { answer(false) }
    @objc func openWhatIsSent(_ sender: Any?) { openURL(PrivacyLinks.whatIsSent) }
    @objc func openPrivacy(_ sender: Any?) { openURL(PrivacyLinks.privacy) }

    private func answer(_ allowed: Bool) {
        guard !answered else { return }
        answered = true
        onAnswer?(allowed)
        window.close()
    }

    /// Closing the window changes nothing: telemetry stays on.
    public func windowWillClose(_ notification: Notification) { answer(true) }
}

/// Preferences > Privacy… (and the status menu's).
@MainActor
public final class PrivacyDialog: NSObject {
    public static let toggleTitle = "Share anonymous usage and error reports"

    public let window: NSPanel
    public private(set) var toggle: NSButton!
    public private(set) var reasonLabel: NSTextField!
    public private(set) var resetButton: NSButton!
    public private(set) var showDataButton: NSButton!
    public private(set) var privacyLink: NSButton!
    public var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// The last Show Data Sent viewer (tests).
    public private(set) var viewer: DataSentViewer?
    let backend: PrivacyBackend

    public init(backend: PrivacyBackend) {
        self.backend = backend
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 176),
                         styleMask: [.titled, .closable], backing: .buffered, defer: true)
        super.init()
        window.title = "Privacy"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        let c = window.contentView!
        toggle = NSButton(checkboxWithTitle: Self.toggleTitle, target: self, action: #selector(toggleChanged(_:)))
        toggle.frame = NSRect(x: 20, y: 136, width: 400, height: 22)
        toggle.setAccessibilityLabel(Self.toggleTitle)
        reasonLabel = wrappingLabel("", frame: NSRect(x: 38, y: 100, width: 382, height: 34))
        reasonLabel.textColor = .secondaryLabelColor
        resetButton = NSButton(title: "Reset ID", target: self, action: #selector(resetPressed(_:)))
        resetButton.frame = NSRect(x: 16, y: 56, width: 120, height: 32)
        resetButton.setAccessibilityLabel("Reset the random install ID")
        showDataButton = NSButton(title: "Show Data Sent…", target: self, action: #selector(showDataPressed(_:)))
        showDataButton.frame = NSRect(x: 140, y: 56, width: 160, height: 32)
        showDataButton.setAccessibilityLabel("Show the data sent")
        privacyLink = linkButton("Privacy policy", target: self, action: #selector(openPrivacy(_:)))
        privacyLink.frame = NSRect(x: 16, y: 20, width: 110, height: 20)
        [toggle!, reasonLabel!, resetButton!, showDataButton!, privacyLink!].forEach { c.addSubview($0) }
        refresh()
    }

    public func show() {
        refresh()
        window.center()
        Presentation.presenter.show(window)
    }

    /// The toggle shows the answer; a hard off greys it and says why.
    public func refresh() {
        let reason = backend.hardOffText
        toggle.state = backend.consentGiven && reason == nil ? .on : .off
        toggle.isEnabled = reason == nil
        reasonLabel.stringValue = reason ?? ""
        reasonLabel.isHidden = reason == nil
        reasonLabel.setAccessibilityLabel(reason)
    }

    @objc public func toggleChanged(_ sender: Any?) {
        let on = toggle.state == .on
        Task { @MainActor in
            await backend.setConsent(on)
            refresh()
        }
    }

    @objc public func resetPressed(_ sender: Any?) {
        Task { @MainActor in await backend.resetInstallID() }
    }

    @objc public func showDataPressed(_ sender: Any?) {
        Task { @MainActor in
            let d = await backend.dataSent()
            let v = DataSentViewer(sent: d.sent, queued: d.queued)
            viewer = v
            v.show()
        }
    }

    @objc func openPrivacy(_ sender: Any?) { openURL(PrivacyLinks.privacy) }
}

/// Show Data Sent: the last request bodies, then what waits. Shown pretty-printed to read;
/// Copy gives them exactly as sent (#420).
@MainActor
public final class DataSentViewer: NSObject {
    public let window: NSPanel
    /// The bodies byte for byte: what Copy puts on the clipboard.
    public let text: String
    /// What the window shows: each JSON body indented, keys sorted.
    public let displayText: String
    public private(set) var textView: NSTextView!
    public private(set) var copyButton: NSButton!
    public var pasteboard: NSPasteboard = UserClipboard.pasteboard

    public init(sent: [Data], queued: [Data]) {
        text = Self.text(sent: sent, queued: queued)
        displayText = Self.text(sent: sent.map(Self.pretty), queued: queued.map(Self.pretty))
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
                         styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
        super.init()
        window.title = "Data Sent"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false // stays when another app comes in front
        let c = window.contentView!
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 20, y: 60, width: 600, height: 380)
        scroll.autoresizingMask = [.width, .height]
        textView = scroll.documentView as? NSTextView
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        textView.string = displayText
        textView.setAccessibilityLabel("The data sent")
        copyButton = NSButton(title: "Copy", target: self, action: #selector(copyPressed(_:)))
        copyButton.frame = NSRect(x: 520, y: 16, width: 100, height: 32)
        copyButton.autoresizingMask = [.minXMargin, .maxYMargin]
        copyButton.setAccessibilityLabel("Copy the data sent")
        [scroll, copyButton!].forEach { c.addSubview($0) }
    }

    public func show() {
        window.center()
        Presentation.presenter.show(window)
    }

    @objc public func copyPressed(_ sender: Any?) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// `body` indented with sorted keys, or as it is when it is not JSON.
    static func pretty(_ body: Data) -> Data {
        guard let object = try? JSONSerialization.jsonObject(with: body),
              let out = try? JSONSerialization.data(withJSONObject: object,
                                                     options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return body }
        return out
    }

    /// Each body as it went (the JSON the endpoint got), newest last.
    public static func text(sent: [Data], queued: [Data]) -> String {
        var parts: [String] = []
        parts.append(sent.isEmpty ? "Nothing has been sent." : "Sent (the last \(sent.count) requests):")
        parts += sent.map { String(decoding: $0, as: UTF8.self) }
        parts.append(queued.isEmpty ? "Nothing waits to be sent." : "Waiting to be sent:")
        parts += queued.map { String(decoding: $0, as: UTF8.self) }
        return parts.joined(separator: "\n\n")
    }
}

/// When the telemetry notice may come up (#316): only at a calm moment. Not before the
/// Accessibility step is done, not over another alert or dialog, not while an editor is open
/// or a commit runs, and only once.
public enum ConsentPrompt {
    public static func isCalm(shouldNotify: Bool, accessibilityGranted: Bool, editorOpen: Bool, commitRunning: Bool,
                              modalOpen: Bool, alreadyShown: Bool) -> Bool {
        shouldNotify && accessibilityGranted && !editorOpen && !commitRunning && !modalOpen && !alreadyShown
    }
}
