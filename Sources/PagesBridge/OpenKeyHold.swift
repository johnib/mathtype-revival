// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Foundation

/// The keyboard hold from Cmd+E to the editor window (#168): keys typed in that time are for
/// the editor. It ends when the editor window is key or the open fails (`end`), not on a fixed
/// timer: the edit-again read (up to 3.6 s) or a commit that Cmd+E waits for can take longer,
/// and keys released then went into Pages over the selected equation or between the commit's
/// keys (#204). `afterOpen` runs only once the open is done; `limit` covers a hang.
@MainActor
public final class OpenKeyHold {
    public let hold: any KeyboardHolding
    /// After the open is done (the editor shown): the longest wait for its window to be key.
    public var afterOpen: TimeInterval = 3
    /// The longest hold whatever happens to the open: past the longest open (a read of 3.6 s
    /// after a commit in a Pages stall, about 20 s).
    public var limit: TimeInterval = 30
    /// After a dead key: the longest wait for the next key.
    public var afterADeadKey: TimeInterval = 0.5
    /// Our app has the keyboard now, asked live (tests replace it).
    public var editorHasKeyboard: @MainActor () -> Bool = { KeyboardFocus.pid() == getpid() }
    public private(set) var isHolding = false
    private var generation = 0
    /// The wait for the key after a dead key.
    private(set) var waiting: Task<Void, Never>?

    public init(_ hold: any KeyboardHolding) { self.hold = hold }

    /// Cmd+E: hold the keys.
    public func begin() {
        if !isHolding { hold.hold() }
        isHolding = true
        waiting = nil
        generation += 1
        endLater(after: limit)
    }

    /// The edit-again read and any running commit are over and the editor is shown: its window
    /// should be key soon.
    public func opened() {
        guard isHolding else { return }
        endLater(after: afterOpen)
    }

    /// Cmd+E that opens nothing new (no Accessibility, or an editor already open): a hold its
    /// tap started at the Cmd+E press (#207) ends now, the keys go on as typed.
    public func cancel() {
        guard !isHolding else { return }
        hold.release()
    }

    /// The editor window is key, or the open failed: the held keys go to the front app. `typing` false: no
    /// editor and an alert; the keys were for the equation, so they go nowhere, with a beep.
    ///
    /// `waitsAfterADeadKey`: our app has just come to the front. A dead key (Option+E) typed again now, and
    /// the next key of the user a moment later, came out as "e" (#477). So the hold goes on until that
    /// key comes and makes the letter itself, for `afterADeadKey` at the longest.
    public func end(typing: Bool = true, waitsAfterADeadKey: Bool = false) {
        guard isHolding else { return }
        if typing, waitsAfterADeadKey, hold.waitsForTheNextKey {
            if waiting == nil { waitForTheNextKey() }
            return
        }
        release(typing: typing)
    }

    private func waitForTheNextKey() {
        hold.keepOnlyOurKeys() // the user can click in Pages and type there
        generation += 1
        let g = generation
        waiting = Task { @MainActor [weak self] in
            var time = FreeTime()
            let end = time.now + .seconds(self?.afterADeadKey ?? 0)
            while let self, self.generation == g, self.hold.waitsForTheNextKey, time.now < end {
                try? await time.pause(.milliseconds(10))
            }
            guard let self, self.generation == g else { return }
            self.release(typing: self.editorHasKeyboard())
        }
    }

    private func release(typing: Bool) {
        isHolding = false
        waiting = nil
        generation += 1
        if typing { hold.release() } else { hold.releaseWithoutTyping() }
    }

    private func endLater(after seconds: TimeInterval) {
        let g = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, self.generation == g else { return }
            self.end()
        }
    }
}
