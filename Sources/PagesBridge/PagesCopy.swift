// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
import EditorUI

/// Cmd+C in Pages, and what Pages wrote for it.
///
/// Another program can write to the pasteboard in the same moment (a clipboard manager that acts
/// on each copy, a copy that comes over from another device). What is there then says nothing of
/// the selection in Pages: it is not "our picture is not selected". So only a pasteboard with
/// Pages' own types on it is an answer, and only when it did not change while it was read.
/// Anything else is asked again, `attempts` times in all.
@MainActor
struct PagesCopy {
    enum Answer<Value> {
        /// What the caller read from Pages' copy.
        case read(Value)
        /// Pages wrote nothing.
        case none
        /// Other programs wrote each time: the selection is not known.
        case unclear

        /// The value; else throws what the user has to know. Nothing was changed in the document.
        func value() throws -> Value {
            switch self {
            case .read(let v): return v
            case .none: throw PagesBridgeError.noCopyAnswer
            case .unclear: throw PagesBridgeError.clipboardChanged
            }
        }
    }

    static let attempts = 3

    static let pauseForTheRest: @MainActor () async throws -> Void = { try await FreeTime.sleep(for: .milliseconds(50)) }

    let keys: any KeySending
    let pasteboard: NSPasteboard
    var timeout: TimeInterval
    /// Waits for a late answer since a change count, until Pages shows that it has handled the
    /// Cmd+C. A second Cmd+C before that could be answered when the pasteboard is already in use
    /// for the paste (#175).
    let settle: @MainActor (Int) async throws -> Bool
    /// Pages' copy is on the pasteboard.
    var answered: @MainActor () -> Void
    /// The value is read: Pages' copy is not needed any more.
    var isRead: @MainActor () -> Void = {}
    /// Pages may write the types in steps; give it a moment.
    var pauseForTheRest: @MainActor () async throws -> Void = Self.pauseForTheRest
    /// Asked while no answer is there, with the time of the wait. True: nothing is selected, so none will
    /// come (`settle` still looks for a late one).
    var nothingToCopy: @MainActor (ContinuousClock.Instant) throws -> Bool = { _ in false }

    /// `isWhole`: the value says all there is to know, so there is no wait for more.
    func ask<Value>(_ read: @MainActor (NSPasteboard) -> Value,
                    isWhole: @MainActor (Value) -> Bool = { _ in false }) async throws -> Answer<Value> {
        for _ in 1...Self.attempts {
            let start = pasteboard.changeCount
            try keys.send(.copy)
            var copied = try await waitForPages(since: start)
            if copied {
                if let value = readInOnePiece(read), isWhole(value) {
                    answered()
                    isRead()
                    return .read(value)
                }
                try await pauseForTheRest()
            } else {
                copied = try await settle(start)
            }
            if !copied, pasteboard.changeCount == start { return .none }
            if copied {
                answered()
                if let value = readInOnePiece(read) {
                    isRead()
                    return .read(value)
                }
            }
            Diag.log(.commit, .notice, "another program wrote to the clipboard during a Cmd+C in Pages")
        }
        return .unclear
    }

    /// True: Pages' copy came. False: no answer in time, or another program's data is there. An empty
    /// pasteboard is no answer yet: Pages clears it first and writes its types some ms later (#486).
    private func waitForPages(since start: Int) async throws -> Bool {
        var time = FreeTime()
        let end = time.now + .seconds(timeout)
        while pasteboard.changeCount == start || (pasteboard.types ?? []).isEmpty {
            guard try !nothingToCopy(time.now), time.now < end else { return false }
            try await time.pause(.milliseconds(5))
        }
        return PagesSelection.isFromPages(pasteboard)
    }

    private func readInOnePiece<Value>(_ read: @MainActor (NSPasteboard) -> Value) -> Value? {
        let count = pasteboard.changeCount
        guard PagesSelection.isFromPages(pasteboard) else { return nil }
        let value = read(pasteboard)
        return pasteboard.changeCount == count ? value : nil
    }

    /// `settle` for a Cmd+C with no answer yet. True when the late answer came. False when Pages
    /// will not answer: it answers AX again, so it has handled the keys before, and still no copy.
    /// Throws `noCopyAnswer` when Pages stays busy past `limit`.
    static func settle(on pasteboard: NSPasteboard, since start: Int, pid: pid_t, selection: any SelectionReading,
                       limit: TimeInterval) async throws -> Bool {
        var time = FreeTime()
        var end = time.now + .seconds(limit)
        var isCleared = false
        var quietSince: ContinuousClock.Instant?
        while true {
            if !isCleared, pasteboard.changeCount != start, (pasteboard.types ?? []).isEmpty {
                isCleared = true // Pages writes its types in a moment
                end = max(end, time.now + .milliseconds(100))
            }
            if pasteboard.changeCount != start, PagesSelection.isFromPages(pasteboard) {
                try await FreeTime.sleep(for: .milliseconds(50)) // Pages may write the types in steps
                return true
            }
            if selection.hasSelection(pid: pid) != nil || !selection.canRead {
                // Pages answers again: give a write in progress a moment, then it is none.
                if let q = quietSince, time.now - q > .milliseconds(200) { return false }
                quietSince = quietSince ?? time.now
            } else {
                quietSince = nil
            }
            guard time.now < end else { throw PagesBridgeError.noCopyAnswer }
            try await time.pause(.milliseconds(20))
        }
    }
}
