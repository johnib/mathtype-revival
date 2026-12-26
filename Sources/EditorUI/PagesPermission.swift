// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics

/// What the app says when macOS does not let it work with Pages (#665). For people who never open
/// System Settings: what to click, in the order of the screen, and no name of a macOS permission.
public enum PagesPermission {
    public static let continueTitle = "Continue"
    public static let laterTitle = "Not Now"
    /// macOS 27.3 and later: chosen apps, each with its own setting.
    public static var perApp: Bool { if #available(macOS 27.3, *) { true } else { false } }

    public static func title(appName: String) -> String { "Allow \(appName) to work with Pages" }

    /// `equationWaits`: a close did not put it in, and it is still in the editor.
    public static func body(appName: String, access: PagesAccess, equationWaits: Bool = false) -> String {
        let why = access == .notForPages
            ? "macOS lets \(appName) work with other apps, but not with Pages yet."
            : "macOS asks you to allow this one time. Then \(appName) can put your equations into Pages."
        return why + (equationWaits ? " Your equation is safe in the editor." : "") + "\n\nClick \(continueTitle). System Settings opens, and a small window shows you what to click."
    }

    /// Seen on macOS 27.3. The list in the new window starts empty, and "Done" with no app in it takes the
    /// permission away again.
    /// `appName`: as System Settings shows it (the name of the file). `pagesName`: "Pages" or "Pages Creator Studio".
    public static func steps(appName: String, pagesName: String, access: PagesAccess, perApp: Bool = perApp) -> [String] {
        guard perApp else { return ["Turn on the switch next to “\(appName)”."] }
        let always = "Next to “\(pagesName)”, change “Ask First” to “Always”."
        if access == .notForPages {
            return ["If macOS asks about “\(pagesName)” now, click “Allow Until Tomorrow”.",
                    "To allow it for good, click ⓘ next to “\(appName)”.",
                    "Add “\(pagesName)” if it is not in the list.",
                    always]
        }
        return ["Click + under the list, and choose “\(appName)”. Is it in the list already? Then click ⓘ next to it, and go to step 3.",
                "Click the blue button “Choose Apps”.",
                "Click + in the new window, choose “\(pagesName)”, and click “Open”.",
                "Use Touch ID or your password when macOS asks.",
                always + " Then click “Done”."]
    }
}

/// The steps, beside System Settings and over it. It looks at the permission itself, and says when all is done.
@MainActor
public final class PagesPermissionPanel {
    public let panel: NSPanel
    private let stack = NSStackView()
    private let access: () -> PagesAccess
    private let done: () -> Void
    private var timer: Timer?
    private let appName: String
    private let pagesName: String
    private var shown: PagesAccess?
    /// The window of System Settings, from the top left of the main screen; nil: not there yet.
    private let settingsWindow: () -> CGRect?
    private var isBeside = false
    public private(set) var texts: [String] = []

    public init(appName: String, pagesName: String, access: @escaping () -> PagesAccess,
                settingsWindow: @escaping () -> CGRect? = { nil }, done: @escaping () -> Void) {
        self.settingsWindow = settingsWindow
        (self.appName, self.pagesName, self.access, self.done) = (appName, pagesName, access, done)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 200),
                        styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow], backing: .buffered, defer: true)
        panel.title = PagesPermission.title(appName: appName)
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        panel.contentView = stack
        look()
    }

    /// Beside System Settings, once: the user can move both after that.
    func goBesideSettings() {
        guard !isBeside, let w = settingsWindow(), let main = NSScreen.screens.first?.frame else { return }
        isBeside = true
        let top = NSPoint(x: w.maxX + 12, y: main.maxY - w.minY)
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: w.midX, y: main.maxY - w.midY)) } ?? NSScreen.main
        // No room at the right: it stays at the edge of the screen.
        guard let visible = screen?.visibleFrame, top.x + panel.frame.width <= visible.maxX else { return }
        panel.setFrameTopLeftPoint(top)
    }

    /// Shows it at the right edge of the screen until System Settings is there.
    public func show() {
        if let s = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: s.maxX - panel.frame.width - 24, y: s.maxY - 24))
        }
        panel.orderFrontRegardless()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.panel.isVisible {
                    self.goBesideSettings()
                    self.look()
                } else { self.timer?.invalidate() }
            }
        }
    }

    public func close() {
        timer?.invalidate()
        panel.close()
    }

    /// One look at the permission. The steps change with it: another app chosen by mistake is no dead end.
    public func look() {
        let now = access()
        guard now != shown else { return }
        shown = now
        if now == .granted {
            timer?.invalidate()
            fill(["✓ Ready. Go to Pages, click in the text, and press Cmd+E."])
            done()
        } else {
            let steps = PagesPermission.steps(appName: appName, pagesName: pagesName, access: now)
            fill(steps.enumerated().map { steps.count > 1 ? "\($0.offset + 1).  \($0.element)" : $0.element }
                + ["This window tells you when it is done."])
        }
    }

    private func fill(_ lines: [String]) {
        texts = lines
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (i, line) in lines.enumerated() {
            let label = NSTextField(wrappingLabelWithString: line)
            label.font = .systemFont(ofSize: 14)
            if lines.count > 1, i == lines.count - 1 { label.textColor = .secondaryLabelColor }
            label.preferredMaxLayoutWidth = 308
            stack.addArrangedSubview(label)
        }
        stack.layoutSubtreeIfNeeded()
        let top = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        panel.setContentSize(NSSize(width: 340, height: stack.fittingSize.height))
        panel.setFrameTopLeftPoint(top)
    }
}
