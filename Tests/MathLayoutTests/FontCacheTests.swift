import CoreText
import Foundation
import Testing
import MathCore
@testable import MathLayout

// #108: font lookups go to the font server over synchronous XPC. Many threads making new
// CTFonts at once stalled there; fonts are now made once per process and warmed at launch.

@Test(.timeLimit(.minutes(1))) func styleFontsAreMadeOncePerSize() {
    let t = FontTable.standard
    let a = t.font(for: .variable, points: 12), b = t.font(for: .variable, points: 12)
    #expect(a === b)
    #expect(t.font(for: .variable, points: 13) !== a)
    let slanted = t.font(for: .lcGreek, points: 12)
    #expect(slanted === t.font(for: .lcGreek, points: 12))
}

@Test(.timeLimit(.minutes(1))) func otherFontsAreMadeOncePerChoiceAndSize() {
    let c = FontChoice(family: "Helvetica Neue", bold: true, italic: true)
    let a = FontTable.font(c, points: 12)
    #expect(a === FontTable.font(c, points: 12))
    #expect(a !== FontTable.font(FontChoice(family: "Helvetica Neue"), points: 12))
    #expect(CTFontGetSymbolicTraits(a).contains(.traitBold))
}

@Test(.timeLimit(.minutes(1))) func cacheStartsOverPastItsLimit() {
    let cache = FontCache()
    let f = CTFontCreateWithName("Times-Roman" as CFString, 12, nil)
    for i in 0..<(FontCache.limit + 10) { _ = cache.font("k\(i)") { f } }
    #expect(cache.count <= FontCache.limit)
}

/// Warm-up, then 8 threads laying out every style, fallback scripts and templates: must not stall.
@Test(.timeLimit(.minutes(1)))
func parallelLayoutDoesNotStall() async {
    FontTable.warmUp()
    let text = "x\u{3B1}\u{2211}\u{4E2D}\u{1D538}\u{1F600}"
    var items: [Item] = Style.allCases.flatMap { st in text.unicodeScalars.map { Item.char(Char($0, style: st)) } }
    items += TemplateKind.allCases.map { .template(Template($0)) }
    let slot = Slot(items: items)
    let clock = ContinuousClock()
    // Eight threads of its own, not the test runner's cooperative threads (#381): a font server
    // call that blocks then holds up only this test, and the runner can still end it.
    let took = await clock.measure {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            Thread {
                DispatchQueue.concurrentPerform(iterations: 8) { _ in
                    for _ in 0..<3 { _ = LinearLayout().layout(slot) }
                }
                done.resume()
            }.start()
        }
    }
    #expect(took < .seconds(30))
}

// #381: a full `swift test` hung for 42 minutes. One thread was in a synchronous font server
// call (fontd) that never answered, inside `MathFont.fontURL()`'s lock, which it reached inside
// `MathFontCache`'s lock: every other layout thread waited for that lock, so the whole run
// stopped. A slow font for one size must not hold up the others, and finding the system
// STIX Two Math file must not ask the font server at all.

/// Waits for `semaphore` at most `seconds` (false: it timed out).
private func waits(_ semaphore: DispatchSemaphore, _ seconds: Double = 10) -> Bool {
    semaphore.wait(timeout: .now() + seconds) == .success
}

@Test(.timeLimit(.minutes(1)))
func aStuckMathFontDoesNotBlockOtherSizes() {
    let stuckSize = 381.25, other = 12.0
    _ = MathFontCache.font(size: other) // made and kept
    let inside = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
    let standard = MathFontCache.make
    MathFontCache.make = { size in
        if size == stuckSize { inside.signal(); _ = release.wait(timeout: .now() + 30) } // fontd not answering
        return try MathFont(size: size)
    }
    defer { MathFontCache.make = standard }
    Thread { _ = MathFontCache.font(size: stuckSize) }.start()
    #expect(waits(inside))
    let done = DispatchSemaphore(value: 0)
    Thread {
        _ = MathFontCache.font(size: other)
        _ = MathFontCache.font(size: 381.5) // a new size too
        done.signal()
    }.start()
    let otherSizesWereServed = waits(done, 5)
    release.signal()
    #expect(otherSizesWereServed, "another size waited for the stuck one")
}

@Test(.timeLimit(.minutes(1)))
func theSystemMathFontIsFoundWithoutAskingTheFontServer() {
    let lookups = Lookups()
    let standard = MathFont.installedCopy
    MathFont.installedCopy = { lookups.add(); return standard() }
    defer { MathFont.installedCopy = standard; MathFont.forgetFontURL() }
    MathFont.forgetFontURL()
    #expect(MathFont.fontURL()?.path == MathFont.systemFontPath)
    #expect(lookups.count == 0, "looked STIX Two Math up by name although the system file loads")
}

/// A thread-safe counter.
private final class Lookups: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func add() { lock.withLock { n += 1 } }
    var count: Int { lock.withLock { n } }
}

// #386: the launch warm-up asks the font server for every font. On the main thread, a fontd
// call that does not come back (#381) froze the whole app: menu bar icon, Cmd+E.

@MainActor
@Test(.timeLimit(.minutes(1)))
func aStuckLaunchWarmUpLeavesTheMainThreadFree() async {
    let release = DispatchSemaphore(value: 0)
    let finished = DispatchSemaphore(value: 0)
    let start = ContinuousClock.now
    FontTable.warmUpAtLaunch {
        _ = release.wait(timeout: .now() + 5) // fontd not answering (gives up after 5 s)
        finished.signal()
    }
    let returnedAfter = ContinuousClock.now - start
    // The main thread runs other work while the warm-up is stuck.
    let mainRan = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
        DispatchQueue.main.async { done.resume(returning: true) }
    }
    #expect(returnedAfter < .seconds(1), "the warm-up held the main thread for \(returnedAfter)")
    #expect(mainRan)
    release.signal()
    let ended = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
        DispatchQueue.global().async { done.resume(returning: finished.wait(timeout: .now() + 10) == .success) }
    }
    #expect(ended, "the warm-up still runs to its end")
}

/// A layout that starts while the warm-up is stuck making a font does not wait for it: the
/// font cache holds no lock while a font is made (#386, guard).
@MainActor
@Test(.timeLimit(.minutes(1)))
func aLayoutDuringAStuckFontMakeDoesNotWait() async {
    let inside = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
        _ = FontCache.shared.font("test|stuck|386") {
            inside.signal()
            _ = release.wait(timeout: .now() + 10) // fontd not answering
            return CTFontCreateWithName("Times-Roman" as CFString, 12, nil)
        }
    }
    let entered = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
        DispatchQueue.global().async { done.resume(returning: inside.wait(timeout: .now() + 10) == .success) }
    }
    #expect(entered)
    let start = ContinuousClock.now
    let box = LinearLayout().layout(Slot(items: [.template(Template(.fraction, [Slot(text: "x"), Slot(text: "2")]))]))
    let took = ContinuousClock.now - start
    release.signal()
    #expect(box.width > 0)
    #expect(took < .seconds(5), "the layout waited \(took) for the stuck font")
}
