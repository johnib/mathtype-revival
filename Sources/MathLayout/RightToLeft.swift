// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import CoreText
import Foundation
import MathCore

/// Right-to-left text in a slot (#512). The items of a slot go from left to right, each character on its
/// own. Hebrew and Arabic text cannot: its letters go from right to left, and Arabic letters join. So a
/// stretch of such text is one CoreText line, which has the Unicode bidirectional rules and the joined
/// shapes. The rest of the slot does not change, and the equation stays left to right, as in MathType.
///
/// Where a line starts and ends:
/// - Text (the Text, Function and User styles, also with their own font, size or color) goes on through
///   spaces, punctuation, digits and Latin words. A template, a MathType space or a character in a math
///   style ends it.
/// - In the other styles only the letters and their vowel points are in the line: a digit, an operator or
///   a Latin letter there is math.
/// - The first letter gives the direction of the text. Hebrew text with a Latin word in it is one line.
///   In Latin text, each Hebrew part is a line and the Latin part keeps its layout.
/// - What joins the text to the equation is not in the line: spaces at the ends, punctuation before the
///   first letter, and a comma, a colon or an operator after the last one. They go from left to right.
public enum RightToLeft {
    /// A letter or a sign of a script that goes from right to left.
    public static func has(_ s: Unicode.Scalar) -> Bool { direction(s) == .rightToLeft }

    /// The ends of `slot`, and the gaps between right-to-left letters and other items, with the spaces and signs
    /// there. At these the next character can go in at another place than `SlotFrame.caretX`. (Inside a Latin word
    /// of Hebrew text too, but there a click means that word.)
    public static func edges(in slot: Slot) -> Set<Int> {
        let n = slot.items.count
        /// For each gap: is the last letter, digit or template before it a right-to-left letter? nil: none is there.
        func sides(_ items: [Item]) -> [Bool?] {
            items.reduce(into: [nil]) { out, item in
                let d = item.char.map { direction($0.scalar) }
                out.append(d == .neutral || d == .mark ? out.last! : d == .rightToLeft)
            }
        }
        let left = sides(slot.items), right = sides(slot.items.reversed())
        return Set((0...n).filter { left[$0] != right[n - $0] }).union([0, n])
    }

    enum Direction { case rightToLeft, leftToRight, number, mark, neutral }

    /// The Unicode bidirectional class of `s`, as far as `lines` needs it to find the ends. CoreText
    /// has the full rules for what is inside.
    static func direction(_ s: Unicode.Scalar) -> Direction {
        if s.value < 0x590 && s.isASCII || s.value < 0x300 {
            if (0x30...0x39).contains(s.value) { return .number }
            return s.properties.isAlphabetic ? .leftToRight : .neutral
        }
        switch s.value {
        case 0x200F, 0x061C: return .rightToLeft // the marks RLM and ALM
        case 0x200E: return .leftToRight
        case 0x0606...0x060A, 0x060C, 0x060E, 0x060F, 0x066A, 0x06DE, 0x06E9, 0xFD3E, 0xFD3F: return .neutral
        default: break
        }
        switch s.properties.generalCategory {
        case .nonspacingMark, .enclosingMark, .format: return .mark
        case .decimalNumber: return .number
        default: break
        }
        switch s.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFE, 0x10800...0x10FFF, 0x1E800...0x1EFFF: return .rightToLeft
        default: return s.properties.isAlphabetic ? .leftToRight : .neutral
        }
    }

    /// The items of `slot` that are lines of right-to-left text, in order. One letter alone is not a
    /// line: it has the same place without one.
    static func lines(in slot: Slot, _ resolved: [ResolvedChar]) -> [Range<Int>] {
        let items = slot.items
        let directions = items.map { $0.char.map { direction($0.scalar) } }
        guard directions.contains(.rightToLeft) else { return [] }
        let scalars = items.map { $0.char?.scalar }
        var out: [Range<Int>] = []
        var i = 0
        while i < items.count {
            guard let ch = items[i].char, !MathSpace.isSpace(ch.scalar) else { i += 1; continue }
            var end = i + 1
            if isText(ch) {
                while end < items.count, let c = items[end].char, isText(c), !MathSpace.isSpace(c.scalar) { end += 1 }
                out += textLines(i..<end, scalars, directions, resolved)
            } else if directions[i] == .rightToLeft {
                while end < items.count, let c = items[end].char, !isText(c),
                      directions[end] == .rightToLeft || directions[end] == .mark && !MathSpace.isSpace(c.scalar) { end += 1 }
                out.append(i..<end)
            }
            i = end
        }
        return out.filter { $0.count > 1 }
    }

    private static func isText(_ c: Char) -> Bool {
        switch c.style {
        case .text, .function, .user1, .user2: true
        default: false
        }
    }

    /// The lines in the text `text`.
    private static func textLines(_ text: Range<Int>, _ s: [Unicode.Scalar?], _ d: [Direction?],
                                  _ resolved: [ResolvedChar]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var from = text.lowerBound
        while let first = text[from...].first(where: { d[$0] == .rightToLeft }) {
            let before = from..<first
            let inLatin = before.contains { d[$0] == .leftToRight }
            var start = first
            var end = inLatin ? text[first...].first { d[$0] == .leftToRight } ?? text.upperBound : text.upperBound
            // Before the first letter: a number, and a bracket or a quote with its partner in the text.
            if !inLatin { start = before.first { d[$0] == .number || opens($0, s, d, before: end) } ?? first }
            while end > first + 1, let c = s[end - 1], d[end - 1] != .rightToLeft, d[end - 1] != .number, d[end - 1] != .mark {
                let k = resolved[end - 1].mathClass
                let paired = opener[c].map { o in (start..<end - 1).contains { s[$0] == o } }
                if paired == true { break }
                if !inLatin, paired == nil, !c.properties.isWhitespace, k != .relation, k != .binary, k != .punctuation,
                   c != ":" { break }
                if inLatin, isNumberSign(c), d[end - 2] == .number { break }
                end -= 1
            }
            out.append(start..<end)
            from = end
            if !inLatin { break }
        }
        return out
    }

    private static let opener: [Unicode.Scalar: Unicode.Scalar] = [")": "(", "]": "[", "}": "{", "\u{27E9}": "\u{27E8}",
                                                                   "\u{201D}": "\u{201C}", "\u{2019}": "\u{2018}", "\u{BB}": "\u{AB}"]

    /// True for a bracket with its partner before `end`, and for a quote or a bar with the same one after a word there.
    private static func opens(_ i: Int, _ s: [Unicode.Scalar?], _ d: [Direction?], before end: Int) -> Bool {
        guard let c = s[i] else { return false }
        if c == "\"" || c == "'" || c == "|" {
            return (i + 1..<end).contains { s[$0] == c && ($0 + 1 == end || d[$0 + 1] == .neutral) }
        }
        return (i + 1..<end).contains { s[$0].map { opener[$0] == c } ?? false }
    }

    /// A sign that belongs to the number before it (Unicode class ET).
    private static func isNumberSign(_ c: Unicode.Scalar) -> Bool {
        c == "%" || c == "\u{2030}" || c == "\u{B0}" || c == "\u{2032}" || c == "\u{2033}"
            || c.properties.generalCategory == .currencySymbol
    }
}

/// One laid-out line of right-to-left text, x = 0 at its left end.
struct TextLine {
    /// The letters and their marks.
    var piece = Piece()
    /// From x to x of each item: next to each other, and with no width for a vowel point.
    var spans: [ClosedRange<Double>] = []
    /// The insertion point of each gap 0 ... items.count.
    var caretX: [Double] = []
    /// The ink of the letters at the ends, for scripts that touch them.
    var leftInk = CGRect.null
    var rightInk = CGRect.null
}

extension SlotFrame {
    /// The gaps between which a drag from the gap `start` to the gap `end`, both places on the screen, selects.
    /// The insertion point at the right of a line of right-to-left text is the one after the text, for what
    /// comes next in the equation. But a drag from there into the text starts before its first letter; in the
    /// same way, the left end of the text is after its last letter. `startIsSelected`: `start` is the start of
    /// a selection and not a place on the screen, so it stays.
    public func dragEnds(from start: Int, to end: Int, startIsSelected: Bool = false) -> (Int, Int) {
        guard start != end || startIsSelected,
              let line = lines.keys.first(where: { ($0.lowerBound...$0.upperBound).contains(start) && ($0.lowerBound...$0.upperBound).contains(end) })
        else { return (start, end) }
        func inText(_ gap: Int) -> Int {
            gap == line.lowerBound ? line.upperBound : gap == line.upperBound ? line.lowerBound : gap
        }
        return (startIsSelected ? start : inText(start), inText(end))
    }
}

extension SlotFrame {
    /// Where in this slot a character goes that is typed at the gap `gap`, as x (absolute). `typed` is the slot
    /// with that character in it. In right-to-left text it is not always `caretX`: after the last Hebrew letter
    /// the next one goes in at the left end of the word, and the next math at the right end (#523).
    ///
    /// It is after all that is at the left of the character. The old places count: the character itself can
    /// move what is around it (a space at the end of the text becomes a part of it).
    public func x(ofACharacterTypedAt gap: Int, in typed: SlotFrame) -> Double {
        guard !(lines.isEmpty && typed.lines.isEmpty), caretX.indices.contains(gap), typed.caretX.count == caretX.count + 1
        else { return caretX[gap] }
        let old = itemSpans, new = typed.itemSpans, place = new[gap].lowerBound
        return old.indices.reduce(caretX[0]) { x, i in
            let now = new[i < gap ? i : i + 1]
            let isAtTheLeft = now.lowerBound < now.upperBound && now.upperBound <= place + 1e-6
            return isAtTheLeft ? max(x, old[i].upperBound) : x
        }
    }

    /// From x to x of each item.
    private var itemSpans: [ClosedRange<Double>] {
        var out = caretX.indices.dropLast().map { min(caretX[$0], caretX[$0 + 1])...max(caretX[$0], caretX[$0 + 1]) }
        for (line, spans) in lines { out.replaceSubrange(line, with: spans) }
        return out
    }
}

extension LinearLayout {
    /// How a letter is drawn apart from its shape: Format > Color, and where a nudge moves it.
    private struct Look: Hashable { var color: EquationColor?, dx = 0.0, dy = 0.0 }

    /// A letter with its vowel points, or letters that share one shape (lam and alef).
    private struct Cluster {
        var items: [Int]
        var left = Double.infinity, right = 0.0
        var rightToLeft = true
        var ink = CGRect.null
    }

    /// Lays out the items `range` of `slot`, characters, as one line of right-to-left text.
    func textLine(_ slot: Slot, _ range: Range<Int>, _ resolved: [ResolvedChar]) -> TextLine {
        let chars = range.map { slot.items[$0].char! }
        let isMark = chars.enumerated().map { i, ch in
            i > 0 && (RightToLeft.direction(ch.scalar) == .mark || ch.scalar.properties.generalCategory == .format)
        }
        // A vowel point is a part of its letter: the font of the letter, and its place, color, nudge and marks.
        var letter = Array(chars.indices)
        var marks = chars.map(\.embellishments)
        for i in chars.indices where isMark[i] {
            letter[i] = letter[i - 1]
            marks[letter[i]] += marks[i]
            marks[i] = []
        }
        let points = chars.indices.map { sizes.points(for: chars[letter[$0]], in: slot.size) }
        let styles = chars.indices.map { resolved[range.lowerBound + letter[$0]].style }

        // Primes go in a room at the right of the letter, as on each letter of the equation.
        func primes(_ i: Int, _ placement: Embellishment.Placement) -> [(GlyphRun, CGRect)] {
            var x = 0.0
            return marks[i].filter { $0.placement == placement }.map { e in
                let dy = placement == .after ? spacing.primeRaise * points[i] / 100 : 0
                let run = Self.glyphRun(String(Character(e.scalar!)), MathFontCache.font(size: points[i]).ctFont, .extraMath,
                                        x: x, dy: dy, inkMetrics: true)
                x += run.0.advance
                return run
            }
        }
        let before = chars.indices.map { primes($0, .before) }, after = chars.indices.map { primes($0, .after) }
        func width(_ runs: [(GlyphRun, CGRect)]) -> Double { runs.reduce(0) { $0 + $1.0.advance } }

        let string = NSMutableAttributedString()
        var offsets: [Int] = []
        var itemAt: [Int: Int] = [:]
        var fontsOfItems: [CTFont] = []
        for (i, ch) in chars.enumerated() {
            let font = isMark[i] ? fontsOfItems[letter[i]] : fonts.font(for: ch, style: styles[i], points: points[i])
            fontsOfItems.append(font)
            offsets.append(string.length)
            itemAt[string.length] = i
            var attributes = Self.attributes(font)
            attributes[NSAttributedString.Key(kCTParagraphStyleAttributeName as String)] = Self.rightToLeftParagraph
            // Define Spacing, Character width (#157), and the room of the primes: CoreText puts it at the right.
            let room = isMark[i] ? 0 : spacing.characterWidth * sizes.points(slot.size) / 100 + width(before[i]) + width(after[i])
            if room != 0 { attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = room }
            string.append(NSAttributedString(string: String(Character(Self.drawnScalar(ch, in: font))), attributes: attributes))
        }
        let line = CTLineCreateWithAttributedString(string)
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        let total = Double(CTLineGetTypographicBounds(line, &a, &d, &l))

        var (clusters, clusterOf) = Self.clusters(line, itemAt: itemAt, letter: letter)
        for k in clusters.indices {
            clusters[k].left = k == 0 ? 0 : min(max(clusters[k].left, clusters[k - 1].left), total)
            if k > 0 { clusters[k - 1].right = clusters[k].left }
        }
        if !clusters.isEmpty { clusters[clusters.count - 1].right = total }

        var out = TextLine()
        out.piece.width = total
        // The letters of one shape share its width.
        for i in chars.indices {
            guard let k = clusterOf[letter[i]] else { out.spans.append(total...total); continue } // no glyph at the start
            let c = clusters[k]
            let step = (c.right - c.left) / Double(c.items.count)
            let n = Double(c.items.firstIndex(of: letter[i])!)
            let lo = c.rightToLeft ? c.right - (n + 1) * step : c.left + n * step
            let end = c.rightToLeft ? lo : lo + step
            out.spans.append(isMark[i] ? end...end : lo...max(lo, lo + step))
        }
        // The ends belong to the equation. Inside, the insertion point is after the letter before it, or, where
        // the direction changes, at the side of the right-to-left letter: each gap has its own place, and a
        // click finds it. The gap between a letter and its vowel point is where the one before the letter is.
        out.caretX = [0]
        for i in chars.indices.dropFirst() {
            if isMark[i] { out.caretX.append(out.caretX[letter[i]]); continue }
            guard clusterOf[letter[i - 1]] != nil else { out.caretX.append(0); continue }
            func isRTL(_ j: Int) -> Bool { clusterOf[letter[j]].map { clusters[$0].rightToLeft } ?? true }
            let x = isRTL(i - 1) ? out.spans[i - 1].lowerBound : isRTL(i) ? out.spans[i].upperBound : out.spans[i - 1].upperBound
            out.caretX.append(x)
        }
        out.caretX.append(total)

        // The letters: one run for all that look the same.
        var letters: [Look: Set<Int>] = [:]
        var order: [Look] = []
        var shapes: [Int: CGRect] = [:]
        for i in chars.indices {
            let l = letter[i], nudge = chars[l].nudge
            let look = Look(color: chars[l].color, dx: (nudge?.dx ?? 0) + width(before[l]), dy: nudge?.dy ?? 0)
            if letters[look] == nil { order.append(look) }
            letters[look, default: []].insert(offsets[i])
            guard l == i, let k = clusterOf[i] else { continue }
            var ink = clusters[k].ink
            if clusters[k].items.count > 1 {
                ink = ink.intersection(CGRect(x: out.spans[i].lowerBound, y: ink.minY, width: out.spans[i].upperBound - out.spans[i].lowerBound,
                                              height: ink.height))
            }
            if !ink.isNull { shapes[i] = ink.offsetBy(dx: look.dx, dy: look.dy) }
        }
        for look in order {
            out.piece.runs.append(GlyphRun(line: line, font: fontsOfItems[0], style: styles[0], x: look.dx, y: look.dy, advance: total,
                                           ascent: Double(a), descent: Double(d), color: look.color,
                                           letters: order.count > 1 ? letters[look] : nil))
            out.piece.ascent = max(out.piece.ascent, Double(a) + look.dy)
            out.piece.descent = max(out.piece.descent, Double(d) - look.dy)
        }
        for ink in shapes.values { out.piece.ink = out.piece.ink.union(ink) }

        // The marks, on the ink of their own letter.
        for i in chars.indices where !marks[i].isEmpty {
            var p = Piece()
            let nudge = chars[i].nudge ?? Nudge(dx: 0, dy: 0)
            let span = out.spans[i]
            let room = width(before[i]) + width(after[i])
            func place(_ runs: [(GlyphRun, CGRect)], at x: Double) {
                for (run, ink) in runs {
                    var run = run
                    run.x += x
                    p.runs.append(run)
                    p.ink = p.ink.union(ink.isNull ? ink : ink.offsetBy(dx: x, dy: 0))
                    p.ascent = max(p.ascent, run.ascent)
                    p.descent = max(p.descent, run.descent)
                }
            }
            place(before[i], at: span.lowerBound)
            place(after[i], at: span.upperBound - width(after[i]))
            let base = shapes[i].map { $0.offsetBy(dx: -nudge.dx, dy: -nudge.dy) }
                ?? CGRect(x: span.lowerBound, y: 0, width: max(0, span.upperBound - span.lowerBound - room), height: 0)
            addMarks(marks[i], to: &p, base: base, style: styles[i], points: points[i],
                     attach: topAccentAttachment(chars[i], style: styles[i], points: points[i]).map { $0 + span.lowerBound + width(before[i]) })
            p.translate(dx: nudge.dx, dy: nudge.dy)
            p.colorize(chars[i].color, runs: true)
            out.piece.merge(p)
        }
        out.piece.inkOnBaselineIfNone()
        out.leftInk = clusters.first.flatMap { $0.items.last }.flatMap { shapes[$0] } ?? out.piece.ink
        out.rightInk = clusters.last?.items.first.flatMap { shapes[$0] } ?? out.piece.ink
        return out
    }

    /// The shapes of `line` from left to right, and which one each letter is in.
    private static func clusters(_ line: CTLine, itemAt: [Int: Int], letter: [Int]) -> ([Cluster], [Int: Int]) {
        var clusters: [Cluster] = []
        var clusterOf: [Int: Int] = [:]
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n), positions = [CGPoint](repeating: .zero, count: n)
            var indices = [CFIndex](repeating: 0, count: n), rects = [CGRect](repeating: .null, count: n)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            CTRunGetStringIndices(run, CFRange(), &indices)
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            CTFontGetBoundingRectsForGlyphs(font, .horizontal, glyphs, &rects, n)
            for g in 0..<n {
                guard let item = itemAt[indices[g]] else { continue }
                let l = letter[item]
                if clusterOf[l] == nil {
                    clusterOf[l] = clusters.count
                    clusters.append(Cluster(items: [l], rightToLeft: CTRunGetStatus(run).contains(.rightToLeft)))
                }
                let k = clusterOf[l]!
                // Where the letter is, and not its vowel points: they can stand out of it.
                if item == l { clusters[k].left = min(clusters[k].left, Double(positions[g].x)) }
                if !rects[g].isEmpty {
                    clusters[k].ink = clusters[k].ink.union(rects[g].offsetBy(dx: positions[g].x, dy: positions[g].y))
                }
            }
        }
        for k in clusters.indices where clusters[k].left == .infinity { clusters[k].left = k > 0 ? clusters[k - 1].left : 0 }
        // A letter with no glyph of its own is in the shape of the one before it.
        for i in letter.indices.dropFirst() where letter[i] == i && clusterOf[i] == nil {
            guard let k = clusterOf[letter[i - 1]] else { continue }
            clusterOf[i] = k
            clusters[k].items.append(i)
        }
        return (clusters, clusterOf)
    }

    /// Never changed after it is made.
    nonisolated(unsafe) private static let rightToLeftParagraph: CTParagraphStyle = {
        var direction = CTWritingDirection.rightToLeft
        return withUnsafePointer(to: &direction) { p in
            var setting = CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: p)
            return CTParagraphStyleCreate(&setting, 1)
        }
    }()
}
