// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import PagesBridge

/// Pages' copy as the real Pages writes it (seen on screen, #486): it clears the pasteboard, and some
/// ms later it writes its types, under the same change count. The app can look at any moment of it.
///
/// Each step comes after the app has looked at the types `looks` times, so the app sees each state in
/// each test, whatever the time is. The rest comes before the next key, or after a moment. What another
/// program or the app writes in between ends it: Pages does not own the pasteboard any more.
class SteppedPasteboard: NSPasteboard {
    /// 0: all at once.
    @TaskLocal static var looks = 2

    private final class Copy {
        let count: Int
        var steps: [() -> Void]
        var looksLeft: Int
        let looks: Int
        var isWriting = false
        init(count: Int, steps: [() -> Void], looks: Int) {
            self.count = count
            self.steps = steps
            self.looks = looks
            looksLeft = looks
        }
    }

    private nonisolated(unsafe) static var key = 0
    // No stored property: the class is set on an object that is there already.
    private var copy: Copy? {
        get { objc_getAssociatedObject(self, &Self.key) as? Copy }
        set { objc_setAssociatedObject(self, &Self.key, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }

    /// Pages clears `pb` now; `steps` write the types.
    @MainActor
    static func copy(to pb: NSPasteboard, _ steps: [() -> Void]) {
        if !(pb is SteppedPasteboard) { object_setClass(pb, SteppedPasteboard.self) }
        guard let pb = pb as? SteppedPasteboard else { return }
        pb.copy = nil
        pb.clearContents()
        let copy = Copy(count: pb.changeCount, steps: steps, looks: looks)
        pb.copy = copy
        if looks == 0 { return finish(pb) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(10))
            if pb.copy === copy { finish(pb) }
        }
    }

    @MainActor
    static func finish(_ pb: NSPasteboard) {
        guard let pb = pb as? SteppedPasteboard else { return }
        while pb.copy != nil { pb.nextStep() }
    }

    private func nextStep() {
        guard let copy, !copy.isWriting else { return }
        guard changeCount == copy.count, !copy.steps.isEmpty else { self.copy = nil; return }
        copy.isWriting = true
        copy.steps.removeFirst()()
        copy.isWriting = false
        copy.looksLeft = copy.looks
        if copy.steps.isEmpty { self.copy = nil }
    }

    func storedTypes() -> [NSPasteboard.PasteboardType]? { super.types }

    override var types: [NSPasteboard.PasteboardType]? {
        let types = storedTypes()
        if let copy, !copy.isWriting {
            copy.looksLeft -= 1
            if copy.looksLeft <= 0 { nextStep() }
        }
        return types
    }
}
