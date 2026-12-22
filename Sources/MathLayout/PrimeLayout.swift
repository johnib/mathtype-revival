// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

// The insertion points of primes that are characters of their own and are drawn as a mark on their letter (#602).

extension Piece {
    /// From x to x of the primes of `ch`, which this piece draws: its marks, or the character itself. Nil: it has none.
    func primes(of ch: Char) -> ClosedRange<Double>? {
        let marks = ch.embellishments.filter { $0.placement == .after }.count
        guard marks > 0 || ch.primeCount > 0 else { return nil }
        // The letter and its marks at the left come first, then these.
        let from = ch.embellishments.filter { $0.placement == .before }.count + (marks > 0 ? 1 : 0)
        guard runs.indices.contains(from) else { return nil }
        return runs[from].x...max(runs[from].x, width)
    }
}

extension Slot {
    /// The insertion points of this slot, from those of the slot with the primes on their letters, where item `k` begins
    /// with item `first[k]` of this one. `primesAt`: where the primes of its items are. Each prime has the same part of it.
    func gaps(first: [Int], caretX: [Double], primesAt: [Int: ClosedRange<Double>]) -> [Double] {
        let items = withCurlyPrimes().items
        var out: [Double] = []
        for k in first.indices.dropLast() {
            out.append(caretX[k])
            let group = first[k]..<first[k + 1]
            guard group.count > 1 else { continue }
            func primes(_ i: Int) -> Int { items[i].char?.allPrimes ?? 0 }
            let before = primes(group.lowerBound)
            let all = Double(before + group.dropFirst().reduce(0) { $0 + primes($1) })
            let ends = primesAt[k] ?? caretX[k + 1]...caretX[k + 1]
            var n = before
            for i in group.dropFirst() {
                out.append(ends.lowerBound + (ends.upperBound - ends.lowerBound) * Double(n) / all)
                n += primes(i)
            }
        }
        return out + [caretX[caretX.count - 1]]
    }
}
