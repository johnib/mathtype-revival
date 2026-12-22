// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

/// The status bar text: Style and Size at the insertion point, and the zoom.
public enum StatusText {
    /// Style of the character left of the insertion point ("Math" at the start of a
    /// slot), or the style the Style menu set for the next characters. With a selection, those
    /// of its first character (#428), also inside a template (#596, #597). Size: the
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
        // With a selection, its first character stands where the one left of the insertion point does.
        let selected = state.selectedCharacters
        let left = selected == nil ? SlotCharacter(slot: state.currentSlot, index: state.cursor.index - 1) : selected?.first
        let override = selected == nil ? state.typingOverride : nil
        // Left of a template, at the start of a slot, or no character in the selection: the Math style.
        let style = override?.style.displayName ?? left?.styleName ?? Style.mathDisplayName
        let slotSize = left?.slot.size ?? state.currentSlot.size
        let a = override ?? TypingAttributes(size: left?.char.sizeChoice, sizeSteps: left?.char.sizeSteps ?? 0)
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

    /// The Color area's swatch; the window draws it in the color.
    public static let swatch = "■"

    /// Points with at most one decimal, in the user's number format (#297): 12, 6.96 -> 7, 10.5
    /// (10,5 in German).
    static func format(_ points: Double, locale: Locale = .current) -> String {
        let r = (points * 10).rounded() / 10
        return r.formatted(.number.locale(locale).precision(.fractionLength(0...1)).grouping(.never))
    }
}
