// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

/// The status bar text: Style and Size at the insertion point, and the zoom.
public enum StatusText {
    /// Style of the character left of the insertion point ("Math" at the start of a
    /// slot), or the style the Style menu set for the next characters. With a selection, those
    /// of its first item (#428); the size is that of the first character in it, also inside a template (#596). Size: the
    /// size name and its points, as MathType shows it ("Size: Full = 12", #43).
    public static func make(state: EditorState, zoom: CGFloat, sizes: SizeTable = SizeTable(),
                            pendingPrefix: String? = nil, functions: [String] = AutoStyle.functionNames,
                            colorNames: [MenuColor]? = nil) -> String {
        AutoStyle.$recognized.withValue(functions) {
            text(state: state, zoom: zoom, sizes: sizes, pendingPrefix: pendingPrefix, colorNames: colorNames)
        }
    }

    static func text(state: EditorState, zoom: CGFloat, sizes: SizeTable, pendingPrefix: String?,
                     colorNames: [MenuColor]?) -> String {
        let slot = state.currentSlot
        // With a selection, its first item stands where the item left of the insertion point does.
        let selection = state.selection
        let i = selection.map { $0.lowerBound + 1 } ?? state.cursor.index
        let left = i == 0 ? nil : slot.items[i - 1].char
        let override = selection == nil ? state.typingOverride : nil
        let style: String
        if let o = override {
            style = o.style.displayName
        } else if let left, left.font != nil {
            style = left.styleChoice.displayName
        } else {
            // Left of a template, or at the start of a slot: the Math style.
            style = left == nil ? Style.mathDisplayName : slot.resolved()[i - 1].style.displayName
        }
        let inside = selection.flatMap { firstCharacter(in: slot.items[$0], of: slot.size) }
        let sized = selection == nil ? left : inside?.char, slotSize = inside?.slotSize ?? slot.size
        let a = override ?? TypingAttributes(size: sized?.sizeChoice, sizeSteps: sized?.sizeSteps ?? 0)
        var probe = Char("x", sizeSteps: a.sizeSteps)
        let name: String
        switch a.size ?? .role(slotSize) {
        case .role(let r): probe.size = r; name = r.displayName
        case .other(let p): probe.pointSize = p; name = "Other"
        }
        let size = "\(name) = \(format(sizes.points(for: probe, in: slotSize)))"
        // Color: the swatch, then the name (Mixed for a selection of more than one color) (#164).
        let colors = state.currentColors
        let color = colors.count == 1 ? ColorMenu.name(colors.first!, in: colorNames) : "Mixed"
        let text = "Style: \(style)    Size: \(size)    Zoom: \(Int((zoom * 100).rounded()))%    Color: \(swatch) \(color)"
        return pendingPrefix.map { text + "    \($0)" } ?? text
    }

    /// The first character of `items`, also inside a template, and the size of the slot that it is in.
    private static func firstCharacter(in items: ArraySlice<Item>, of size: SizeRole) -> (char: Char, slotSize: SizeRole)? {
        for item in items {
            switch item {
            case .char(let c): return (c, size)
            case .template(let t):
                for s in t.slots { if let found = firstCharacter(in: s.items[...], of: s.size) { return found } }
            }
        }
        return nil
    }

    /// The Color area's swatch; the window draws it in the color.
    public static let swatch = "■"

    /// Points with at most one decimal, in the user's number format (#297): 12, 6.96 -> 7, 10.5
    /// (10,5 in German).
    static func format(_ points: Double, locale: Locale = .current) -> String {
        let r = (points * 10).rounded() / 10
        return r.formatted(.number.locale(locale).precision(.fractionLength(0...1)).grouping(.never))
    }
}
