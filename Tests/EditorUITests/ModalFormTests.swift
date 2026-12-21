import AppKit
import Foundation
import Testing
@testable import EditorUI

// #415: Report a Bug and Copy Diagnostics run their forms with `runModal`. Run from inside the
// task's main-queue job, the modal loop could not drain the main queue: no other main-actor job
// and no main-queue block ran until the form closed (commits, Cmd+E, the relay retry).

/// A form that runs a real modal-panel run loop pass, as `NSAlert.runModal` does, and records
/// whether main-actor work queued just before it ran meanwhile.
@MainActor
private final class ModalEnv: SupportEnvironment {
    var mainActorJobRan = false
    var mainQueueBlockRan = false
    var formShown = false

    private func modalPass() {
        _ = NSApplication.shared // the modal mode is one of the common modes
        mainActorJobRan = false
        mainQueueBlockRan = false
        Task { @MainActor in self.mainActorJobRan = true }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.mainQueueBlockRan = true } }
        let end = Date().addingTimeInterval(0.5)
        while Date() < end, !(mainActorJobRan && mainQueueBlockRan) {
            RunLoop.main.run(mode: .modalPanel, before: end)
        }
    }

    func open(_ url: URL) {}
    func copy(_ text: String) {}
    func preview(_ text: String) -> String? { modalPass(); return nil }
    func reportForm(diagnostics: String) -> ReportForm? { formShown = true; modalPass(); return nil }
    func tell(_ message: String) { modalPass() }
}

/// Facts for the diagnostics text (any values).
private func someInputs() -> DiagnosticsReport.Inputs {
    DiagnosticsReport.Inputs(
        appVersion: "0.2.0", build: "1", commit: "abc1234", bundleID: "dev.barazany.mathtyperevival",
        signature: "adhoc", buildKind: "debug", macOS: "27.3.0", arch: "arm64",
        pagesVersion: nil, pagesLanguage: nil, pagesRunning: false, accessibility: true,
        hotKey: "registered", lastErrorReference: nil, fastInsert: false)
}

@MainActor
private func support(_ env: ModalEnv) -> SupportActions {
    SupportActions(environment: env, inputs: { someInputs() }, logLines: { [] },
                   outbox: ReportOutbox(directory: FileManager.default.temporaryDirectory
                       .appending(path: "mtr-415-\(UUID().uuidString)"), transport: FakeRelay()),
                   installID: { "test" })
}

@MainActor
@Test(.noVisibleWindows, .timeLimit(.minutes(1)))
func mainActorWorkRunsWhileTheReportFormIsOpen() async {
    let env = ModalEnv()
    await support(env).reportBug()
    #expect(env.formShown)
    #expect(env.mainActorJobRan, "a main-actor job waited for the form")
    #expect(env.mainQueueBlockRan, "a main-queue block waited for the form")
}

@MainActor
@Test(.noVisibleWindows, .timeLimit(.minutes(1)))
func mainActorWorkRunsWhileTheDiagnosticsPreviewIsOpen() async {
    let env = ModalEnv()
    await support(env).copyDiagnostics()
    #expect(env.mainActorJobRan, "a main-actor job waited for the preview")
    #expect(env.mainQueueBlockRan, "a main-queue block waited for the preview")
}

// #417: alerts that AppDelegate.present shows go through ModalQueue too.

/// A modal pass that records whether a main-actor job and a main-queue block ran during it.
@MainActor
private func modalPassRecording() -> (job: Bool, block: Bool) {
    _ = NSApplication.shared
    var job = false, block = false
    Task { @MainActor in job = true }
    DispatchQueue.main.async { block = true }
    let end = Date().addingTimeInterval(0.5)
    while Date() < end, !(job && block) { RunLoop.main.run(mode: .modalPanel, before: end) }
    return (job, block)
}

/// Started from a main-queue block (as the first-run alerts are): other main-actor work runs.
@MainActor
@Test(.noVisibleWindows, .timeLimit(.minutes(1)))
func anAlertStartedFromAMainQueueBlockDoesNotHoldUpMainActorWork() async {
    let result: (job: Bool, block: Bool) = await withCheckedContinuation { done in
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                ModalQueue.run { done.resume(returning: modalPassRecording()) }
            }
        }
    }
    #expect(result.job, "a main-actor job waited for the alert")
    #expect(result.block, "a main-queue block waited for the alert")
}

/// A second alert asked for while the first is open (a commit fails while the welcome is up)
/// opens after the first closed, never inside it.
@MainActor
@Test(.noVisibleWindows, .timeLimit(.minutes(1)))
func aSecondAlertWaitsForTheFirstToClose() async {
    var log: [String] = []
    var depth = 0
    let secondDone: Void = await withCheckedContinuation { finished in
        ModalQueue.run {
            depth += 1
            log.append("open first at depth \(depth)")
            // While the first is open, something asks for another alert.
            ModalQueue.run {
                depth += 1
                log.append("open second at depth \(depth)")
                depth -= 1
                log.append("close second")
                finished.resume()
            }
            _ = modalPassRecording() // the first alert's modal loop
            log.append("close first")
            depth -= 1
        }
    }
    _ = secondDone
    #expect(log == ["open first at depth 1", "close first", "open second at depth 1", "close second"])
}
