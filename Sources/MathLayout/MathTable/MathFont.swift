// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreGraphics
import CoreText
import Foundation

/// STIX Two Math at one point size, with its OpenType MATH table.
/// The font is loaded from the macOS system path; nothing is bundled.
public final class MathFont: @unchecked Sendable {
    // @unchecked: all stored state is immutable; CTFont is thread-safe.

    public static let systemFontPath = "/System/Library/Fonts/Supplemental/STIXTwoMath.otf"

    public let size: Double
    public let ctFont: CTFont
    public let table: MathTable
    public let unitsPerEm: Int
    /// MathConstants in points for this size.
    public let constants: MathConstants

    /// Points per design unit.
    public var scale: Double { size / Double(unitsPerEm) }

    public convenience init(size: Double) throws {
        guard let url = Self.fontURL() else { throw MathTableError.fontNotFound(path: Self.systemFontPath) }
        try self.init(url: url, size: size)
    }

    // MARK: Finding the font (#294)

    /// Where to get STIX Two Math when it is missing.
    public static let downloadURL = "https://github.com/stipub/stixfonts"

    /// The places to look: the macOS copy, then a copy the user installed (found by its name).
    static var candidates: [URL] {
        var out = [URL(fileURLWithPath: systemFontPath)]
        if let url = installedCopy(), !out.contains(url) { out.append(url) }
        return out
    }

    /// A copy of STIX Two Math found by its name. The lookup is a synchronous call to the font
    /// server (fontd). Tests replace it.
    static var installedCopy: @Sendable () -> URL? {
        get { lookupLock.withLock { installedCopyLookup } }
        set { lookupLock.withLock { installedCopyLookup = newValue } }
    }
    private static let lookupLock = NSLock()
    nonisolated(unsafe) private static var installedCopyLookup: @Sendable () -> URL? = {
        let font = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, 12, nil)
        guard CTFontCopyPostScriptName(font) as String == "STIXTwoMath-Regular" else { return nil }
        return CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL
    }

    /// The first candidate that loads with its MATH table, or nil.
    static func firstLoadable(_ urls: [URL]) -> URL? {
        urls.first { (try? MathFont(url: $0, size: 12)) != nil }
    }

    private static let urlLock = NSLock()
    nonisolated(unsafe) private static var cachedURL: URL??

    /// Forgets the found file, so the next `fontURL()` looks again (tests).
    static func forgetFontURL() { urlLock.lock(); cachedURL = nil; urlLock.unlock() }

    /// The STIX Two Math file the layout uses, or nil when there is none.
    public static func fontURL() -> URL? {
        if let c = urlLock.withLock({ cachedURL }) { return c }
        // Looked for outside the lock (#381), so a font server call that does not come back holds
        // up only this thread. The system file first: when it loads, no lookup by name (a
        // synchronous call to fontd) is needed.
        let system = URL(fileURLWithPath: systemFontPath)
        let url = firstLoadable([system]) ?? firstLoadable(candidates)
        return urlLock.withLock {
            if let first = cachedURL { return first }
            cachedURL = .some(url)
            return url
        }
    }

    /// The launch font check's result (#389).
    public enum LaunchCheck: Equatable, Sendable {
        case ok
        /// STIX Two Math cannot be loaded: what to tell the user.
        case problem(String)
        /// No answer within the time limit (the font server did not answer, #381).
        case timedOut
    }

    /// The launch font check (#389), off the main thread: loading the font file can ask the font
    /// server (fontd) over a synchronous call, and one that does not come back (#381) froze the
    /// launch. `done` runs on the main thread, once: with the check's result, or `.timedOut`
    /// after `timeLimit` seconds (a late result is then dropped).
    @MainActor public static func checkAtLaunch(timeLimit: Double = 3,
                                     check: @escaping @Sendable () -> String? = { problem() },
                                     done: @escaping @MainActor (LaunchCheck) -> Void) {
        let once = LaunchCheckOnce(done)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = check().map(LaunchCheck.problem) ?? .ok
            DispatchQueue.main.async { MainActor.assumeIsolated { once.finish(result) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeLimit) {
            MainActor.assumeIsolated { once.finish(.timedOut) }
        }
    }

    /// What to tell the user when STIX Two Math cannot be loaded from any of `urls`; nil when
    /// it can. The layout needs it for every template, so the app stops with this message.
    public static func problem(at urls: [URL]? = nil) -> String? {
        let found = urls.map(firstLoadable) ?? fontURL()
        guard found == nil else { return nil }
        return "The STIX Two Math font is missing. It comes with macOS (\(systemFontPath)); "
            + "if it was removed, install it again from \(downloadURL) and open the app again."
    }

    public init(url: URL, size: Double) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw MathTableError.fontNotFound(path: url.path)
        }
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let descriptor = descriptors.first
        else { throw MathTableError.fontNotFound(path: url.path) }
        let font = CTFontCreateWithFontDescriptor(descriptor, CGFloat(size), nil)
        self.ctFont = font
        self.size = size
        self.unitsPerEm = Int(CTFontGetUnitsPerEm(font))
        self.table = try TableCache.shared.table(for: url.path, font: font)
        self.constants = MathConstants(raw: table.rawConstants, scale: size / Double(unitsPerEm))
    }

    // MARK: Glyphs

    /// The nominal glyph for a character (one UTF-16 unit or a surrogate pair).
    public func glyph(for character: Character) -> CGGlyph? {
        let units = Array(String(character).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        guard CTFontGetGlyphsForCharacters(ctFont, units, &glyphs, units.count), glyphs[0] != 0 else { return nil }
        return glyphs[0]
    }

    public func italicsCorrection(for glyph: CGGlyph) -> Double {
        Double(table.italicsCorrection[glyph] ?? 0) * scale
    }

    /// Top accent attachment x, or nil (then use the advance-width center).
    public func topAccentAttachment(for glyph: CGGlyph) -> Double? {
        table.topAccentAttachment[glyph].map { Double($0) * scale }
    }

    public enum Corner: Sendable { case topRight, topLeft, bottomRight, bottomLeft }

    /// Math kern at a corner and height (points above the baseline).
    public func kern(for glyph: CGGlyph, corner: Corner, height: Double) -> Double {
        guard let info = table.kernInfo[glyph] else { return 0 }
        let k: MathKern? = switch corner {
        case .topRight: info.topRight
        case .topLeft: info.topLeft
        case .bottomRight: info.bottomRight
        case .bottomLeft: info.bottomLeft
        }
        guard let k else { return 0 }
        return Double(k.kern(atHeight: Int((height / scale).rounded(.down)))) * scale
    }

    // MARK: Constructions

    /// The smallest vertical variant at least `minHeight` points tall, else an
    /// assembly of parts, else the largest variant.
    public func verticalVariant(for glyph: CGGlyph, minHeight: Double) -> GlyphConstruction {
        construction(table.verticalConstructions[glyph], glyph: glyph, min: minHeight, orientation: .vertical)
    }

    /// The smallest horizontal variant at least `minWidth` points wide, else an
    /// assembly of parts, else the largest variant.
    public func horizontalVariant(for glyph: CGGlyph, minWidth: Double) -> GlyphConstruction {
        construction(table.horizontalConstructions[glyph], glyph: glyph, min: minWidth, orientation: .horizontal)
    }

    /// An accent over a base `baseWidth` wide (#422). A fixed-size accent (hat, tilde, arc) is the
    /// size variant whose width is closest to the base's (a tie goes to the smaller one), so a
    /// template accent looks as wide as its slot, not the next size, about twice as wide (and
    /// the largest variant over a base wider than all of them). An accent with an assembly (the
    /// arrows, braces, brackets) is stretched to the base's width, as TeX's `\overrightarrow` and
    /// MathType's arrow templates are, when the base is wider than its smallest variant and the
    /// assembly can be that short; otherwise it is the variant closest to the base's width too.
    public func horizontalAccentVariant(for glyph: CGGlyph, baseWidth: Double) -> GlyphConstruction {
        guard let c = table.horizontalConstructions[glyph], let smallest = c.variants.first else {
            return horizontalVariant(for: glyph, minWidth: baseWidth)
        }
        let targetUnits = baseWidth / scale
        if let a = c.assembly, targetUnits > Double(smallest.advance),
           let r = AssemblyLayout.layout(a, minConnectorOverlap: table.minConnectorOverlap, target: targetUnits),
           r.size <= targetUnits + 0.5 {
            return GlyphConstruction(
                orientation: .horizontal,
                glyphs: zip(r.parts, r.offsets).map { .init(glyph: $0.glyph, offset: $1 * scale) },
                size: r.size * scale, isAssembly: true, italicsCorrection: Double(a.italicsCorrection) * scale,
                overlaps: r.overlaps.map { $0 * scale }, extenderRepeats: r.repeats)
        }
        // The variant closest to the base's width; a tie goes to the smaller one.
        let v = c.variants.min { abs(Double($0.advance) - targetUnits) < abs(Double($1.advance) - targetUnits) } ?? smallest
        return GlyphConstruction(orientation: .horizontal, glyphs: [.init(glyph: v.glyph, offset: 0)],
                                 size: Double(v.advance) * scale, isAssembly: false, italicsCorrection: 0,
                                 overlaps: [], extenderRepeats: 0)
    }

    private func construction(_ c: MathGlyphConstruction?, glyph: CGGlyph, min target: Double,
                              orientation: GlyphOrientation) -> GlyphConstruction {
        func single(_ g: CGGlyph, _ advance: Double) -> GlyphConstruction {
            GlyphConstruction(orientation: orientation, glyphs: [.init(glyph: g, offset: 0)], size: advance,
                              isAssembly: false, italicsCorrection: 0, overlaps: [], extenderRepeats: 0)
        }
        guard let c else { return single(glyph, nominalSize(of: glyph, orientation)) }
        let targetUnits = target / scale
        if let v = c.variants.first(where: { Double($0.advance) >= targetUnits }) {
            return single(v.glyph, Double(v.advance) * scale)
        }
        if let a = c.assembly,
           let r = AssemblyLayout.layout(a, minConnectorOverlap: table.minConnectorOverlap, target: targetUnits) {
            return GlyphConstruction(
                orientation: orientation,
                glyphs: zip(r.parts, r.offsets).map { .init(glyph: $0.glyph, offset: $1 * scale) },
                size: r.size * scale, isAssembly: true,
                italicsCorrection: Double(a.italicsCorrection) * scale,
                overlaps: r.overlaps.map { $0 * scale }, extenderRepeats: r.repeats)
        }
        if let v = c.variants.last { return single(v.glyph, Double(v.advance) * scale) }
        return single(glyph, nominalSize(of: glyph, orientation))
    }

    private func nominalSize(of glyph: CGGlyph, _ orientation: GlyphOrientation) -> Double {
        var g = glyph
        switch orientation {
        case .vertical:
            return Double(CTFontGetBoundingRectsForGlyphs(ctFont, .horizontal, &g, nil, 1).height)
        case .horizontal:
            return CTFontGetAdvancesForGlyphs(ctFont, .horizontal, &g, nil, 1)
        }
    }

    // MARK: Drawing

    private func positions(_ c: GlyphConstruction, at p: CGPoint) -> [CGPoint] {
        c.glyphs.map {
            c.orientation == .vertical
                ? CGPoint(x: p.x, y: p.y + $0.offset)
                : CGPoint(x: p.x + $0.offset, y: p.y)
        }
    }

    /// Ink bounds of the construction drawn at `p` (y up).
    public func bounds(of c: GlyphConstruction, at p: CGPoint = .zero) -> CGRect {
        var result = CGRect.null
        for (placed, pos) in zip(c.glyphs, positions(c, at: p)) {
            var g = placed.glyph
            let r = CTFontGetBoundingRectsForGlyphs(ctFont, .horizontal, &g, nil, 1)
            result = result.union(r.offsetBy(dx: pos.x, dy: pos.y))
        }
        return result
    }

    /// Draws the construction with the context's current fill color. `p` is in
    /// the context's coordinates, y up.
    public func draw(_ c: GlyphConstruction, at p: CGPoint, in context: CGContext) {
        let glyphs = c.glyphs.map(\.glyph)
        let pos = positions(c, at: p)
        // CTFontDrawGlyphs applies the text matrix to the positions; a text
        // position left by CTLineDraw would move the glyphs (issue #33).
        let saved = context.textMatrix
        context.textMatrix = .identity
        CTFontDrawGlyphs(ctFont, glyphs, pos, glyphs.count, context)
        context.textMatrix = saved
    }
}

/// Parsed MATH tables by font path, so many sizes share one parse.
private final class TableCache: @unchecked Sendable {
    static let shared = TableCache()
    private let lock = NSLock()
    private var tables: [String: MathTable] = [:]

    func table(for path: String, font: CTFont) throws -> MathTable {
        if let t = lock.withLock({ tables[path] }) { return t }
        // Read and parsed outside the lock (#381): CoreText may ask the font server.
        let tag = CTFontTableTag(0x4D41_5448) // 'MATH'
        guard let data = CTFontCopyTable(font, tag, []) as Data? else { throw MathTableError.noMathTable }
        let t = try MathTable(data: [UInt8](data))
        return lock.withLock {
            if let first = tables[path] { return first }
            tables[path] = t
            return t
        }
    }
}

/// Calls the launch check's `done` the first time only (#389). Used on the main thread.
@MainActor
private final class LaunchCheckOnce: Sendable {
    private var done: ((MathFont.LaunchCheck) -> Void)?
    init(_ done: @escaping @MainActor (MathFont.LaunchCheck) -> Void) { self.done = done }
    func finish(_ result: MathFont.LaunchCheck) {
        guard let done else { return }
        self.done = nil
        done(result)
    }
}
