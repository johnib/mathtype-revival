// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Testing
@testable import EditorUI

/// The Privacy windows' tests (#316). Offscreen (#86).
@Suite(.noVisibleWindows) struct PrivacyConsentTests {}

@MainActor
private final class FakeBackend: PrivacyBackend {
    var consentGiven = false
    var hardOffText: String?
    var answers: [Bool] = []
    var resets = 0
    var sent: [Data] = []
    var queued: [Data] = []
    func setConsent(_ allowed: Bool) async { answers.append(allowed); consentGiven = allowed }
    func resetInstallID() async { resets += 1 }
    func dataSent() async -> (sent: [Data], queued: [Data]) { (sent, queued) }
}

/// Every control has a name VoiceOver reads.
@MainActor
private func named(_ views: [NSView]) -> Bool {
    views.allSatisfy { ($0.accessibilityLabel() ?? "").isEmpty == false }
}

extension PrivacyConsentTests {

/// Keep On and Turn Off: same size, same style, and neither is the default (Return does
/// nothing). The text says that telemetry is on. Closing the window keeps it on.
@MainActor
@Test func theNoticeHasTwoEqualButtonsAndClosingKeepsItOn() {
    let w = ConsentWindow(appName: "MathType Revival")
    #expect(w.shareButton.frame.size == w.declineButton.frame.size)
    #expect(w.shareButton.bezelStyle == w.declineButton.bezelStyle)
    #expect(w.shareButton.keyEquivalent != "\r" && w.declineButton.keyEquivalent != "\r")
    #expect(ConsentWindow.heading.hasSuffix("are on") && w.declineButton.title == "Turn Off")
    #expect(named([w.shareButton, w.declineButton, w.whatLink, w.privacyLink]))
    var answers: [Bool] = []
    w.onAnswer = { answers.append($0) }
    w.show()
    w.window.close() // no button: stays on, once
    w.decline(nil)
    #expect(answers == [true])
}

@MainActor
@Test func keepOnAndTurnOffAnswerOnce() {
    for (press, expected) in [(true, true), (false, false)] {
        let w = ConsentWindow(appName: "MathType Revival")
        var answers: [Bool] = []
        w.onAnswer = { answers.append($0) }
        w.show()
        if press { w.share(nil) } else { w.decline(nil) }
        w.decline(nil)
        #expect(answers == [expected])
    }
}

/// The links open the privacy policy and the list of what is sent.
@MainActor
@Test func theLinksOpenThePolicyAndTheList() {
    let w = ConsentWindow(appName: "MathType Revival")
    var opened: [URL] = []
    w.openURL = { opened.append($0) }
    w.whatLink.performClick(nil)
    w.privacyLink.performClick(nil)
    #expect(opened == [PrivacyLinks.whatIsSent, PrivacyLinks.privacy])
    w.window.close()
}

/// The Privacy dialog: the toggle shows and changes the answer; a hard off greys it and
/// says why.
@MainActor
@Test func thePrivacyDialogShowsTheAnswerAndAHardOff() async {
    let backend = FakeBackend()
    let d = PrivacyDialog(backend: backend)
    #expect(named([d.toggle, d.resetButton, d.showDataButton, d.privacyLink]))
    #expect(d.toggle.state == .off && d.toggle.isEnabled && d.reasonLabel.isHidden)
    d.toggle.state = .on
    d.toggleChanged(nil)
    while backend.answers.isEmpty { await Task.yield() }
    #expect(backend.answers == [true])
    d.resetPressed(nil)
    while backend.resets == 0 { await Task.yield() }
    backend.hardOffText = "Turned off by your administrator (MTRTelemetryDisabled)"
    d.refresh()
    #expect(!d.toggle.isEnabled && d.toggle.state == .off)
    #expect(!d.reasonLabel.isHidden && d.reasonLabel.stringValue.hasPrefix("Turned off by your administrator"))
    #expect(d.reasonLabel.accessibilityLabel() == d.reasonLabel.stringValue)
}

/// Show Data Sent shows each request body byte for byte, then what waits; Copy copies it.
@MainActor
@Test func showDataSentShowsTheBodiesAsSent() async throws {
    let backend = FakeBackend()
    backend.sent = [Data(#"{"resourceLogs":[{"x":"é"}]}"#.utf8), Data(#"{"resourceSpans":[]}"#.utf8)]
    backend.queued = [Data(#"{"resourceLogs":[]}"#.utf8)]
    let d = PrivacyDialog(backend: backend)
    d.showDataPressed(nil)
    while d.viewer == nil { await Task.yield() }
    let v = try #require(d.viewer)
    for body in backend.sent + backend.queued { #expect(v.text.contains(String(decoding: body, as: UTF8.self))) }
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    v.pasteboard = pb
    v.copyPressed(nil)
    #expect(pb.string(forType: .string) == v.text)
    #expect(named([v.textView, v.copyButton]))
    #expect(DataSentViewer.text(sent: [], queued: []) == "Nothing has been sent.\n\nNothing waits to be sent.")
}

/// #420: the viewer shows each body pretty-printed (indented, keys sorted) to read; Copy still
/// gives the bodies byte for byte. A body that is not JSON is shown as it is.
@MainActor
@Test func theViewerIsReadableAndCopyKeepsTheExactBytes() {
    let body = #"{"resourceLogs":[{"scopeLogs":[],"resource":{"attributes":[]}}]}"#
    let v = DataSentViewer(sent: [Data(body.utf8), Data("not json".utf8)], queued: [])
    #expect(v.textView.string.contains("""
    {
      "resourceLogs" : [
    """), "indented")
    #expect(v.textView.string.contains("not json"))
    #expect(!v.textView.string.contains(body), "the one-line form is not what the user reads")
    let pb = NSPasteboard(name: NSPasteboard.Name("mtr-test-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    v.pasteboard = pb
    v.copyPressed(nil)
    #expect(pb.string(forType: .string)?.contains(body) == true, "Copy gives the exact bytes")
}

/// None of the Privacy windows hides when the app is not active: the screen check found the
/// Data Sent viewer hidden while another app was in front (an NSPanel hides by default).
@MainActor
@Test func thePrivacyWindowsStayWhenTheAppIsNotActive() {
    let consent = ConsentWindow(appName: "MathType Revival")
    let dialog = PrivacyDialog(backend: FakeBackend())
    let viewer = DataSentViewer(sent: [], queued: [])
    #expect(!consent.window.hidesOnDeactivate)
    #expect(!dialog.window.hidesOnDeactivate)
    #expect(!viewer.window.hidesOnDeactivate)
}

/// The notice waits for a calm moment.
@MainActor
@Test func theNoticeWaitsForACalmMoment() {
    func calm(ask: Bool = true, ax: Bool = true, editor: Bool = false, commit: Bool = false, modal: Bool = false,
              shown: Bool = false) -> Bool {
        ConsentPrompt.isCalm(shouldNotify: ask, accessibilityGranted: ax, editorOpen: editor, commitRunning: commit,
                             modalOpen: modal, alreadyShown: shown)
    }
    #expect(calm())
    #expect(!calm(ask: false), "answered, or a hard off")
    #expect(!calm(ax: false), "before the Accessibility step")
    #expect(!calm(editor: true), "while an equation is open")
    #expect(!calm(commit: true), "while an equation goes into Pages")
    #expect(!calm(modal: true), "over another alert")
    #expect(!calm(shown: true), "once")
}

/// Preferences has Privacy….
@MainActor
@Test func thePreferencesMenuHasPrivacy() throws {
    let prefs = try #require(MainMenu.make().item(withTitle: "Preferences")?.submenu)
    let item = try #require(prefs.item(withTitle: PrivacyLinks.privacyTitle))
    #expect(item.action == #selector(PrivacyMenuTarget.showPrivacySettings(_:)))
}
}
