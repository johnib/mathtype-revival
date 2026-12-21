import CoreText
import Foundation
import Testing
import MathCore
@testable import MathLayout

// #108: font lookups go to the font server over synchronous XPC. Many threads making new
// CTFonts at once stalled there; fonts are now made once per process and warmed at launch.

@Test func styleFontsAreMadeOncePerSize() {
    let t = FontTable.standard
    let a = t.font(for: .variable, points: 12), b = t.font(for: .variable, points: 12)
    #expect(a === b)
    #expect(t.font(for: .variable, points: 13) !== a)
    let slanted = t.font(for: .lcGreek, points: 12)
    #expect(slanted === t.font(for: .lcGreek, points: 12))
}

@Test func otherFontsAreMadeOncePerChoiceAndSize() {
    let c = FontChoice(family: "Helvetica Neue", bold: true, italic: true)
    let a = FontTable.font(c, points: 12)
    #expect(a === FontTable.font(c, points: 12))
    #expect(a !== FontTable.font(FontChoice(family: "Helvetica Neue"), points: 12))
    #expect(CTFontGetSymbolicTraits(a).contains(.traitBold))
}

@Test func cacheStartsOverPastItsLimit() {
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
    let took = await clock.measure {
        await withTaskGroup(of: Void.self) { g in
            for _ in 0..<8 { g.addTask { for _ in 0..<3 { _ = LinearLayout().layout(slot) } } }
        }
    }
    #expect(took < .seconds(30))
}
