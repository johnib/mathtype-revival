// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import EditorUI

/// Brings a copy from another device (Universal Clipboard) to this Mac, in a process of its own.
///
/// macOS transfers such a copy only when a program reads it, and the read waits for that: seconds, or more
/// than a minute when the other side does not answer. On the main thread the whole app stood still for that
/// time (#484). A thread of ours is no way out: `NSPasteboard` has one object for each pasteboard, and a
/// read on another thread crashed the main thread or blocked it for good (measured). So the app starts
/// itself a second time with `argument`. That process reads all of it and ends. After that the data is on
/// this Mac, and a read here takes no time.
public struct ClipboardFetch {
    public static let argument = "--fetch-clipboard"

    enum State { case running, done, failed }
    var state: @MainActor () -> State
    var stop: @MainActor () -> Void

    /// nil: the process did not start.
    @MainActor
    static func start(_ name: NSPasteboard.Name) -> ClipboardFetch? {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [argument, name.rawValue]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            Diag.log(.commit, .error, "the process for the clipboard did not start")
            return nil
        }
        return ClipboardFetch(state: {
            process.isRunning ? .running : process.terminationReason == .exit && process.terminationStatus == 0 ? .done : .failed
        }, stop: { process.terminate() })
    }

    /// The work of that process: reads each type of each item, and keeps nothing. False: a read in the app
    /// would still wait, or there is no content.
    @MainActor
    public static func readAll(_ name: String) -> Bool {
        var hasContent = false
        for item in NSPasteboard(name: .init(name)).pasteboardItems ?? [] {
            for type in item.types where !ClipboardMarks.isMark(type) {
                let isHere: Bool = autoreleasepool {
                    if item.data(forType: type) != nil { hasContent = true; return true }
                    // No data. Is that the answer, or does the next read wait again?
                    let start = ContinuousClock.now
                    _ = item.data(forType: type)
                    return ContinuousClock.now - start < .milliseconds(200)
                }
                guard isHere else { return false }
            }
        }
        return hasContent
    }
}
