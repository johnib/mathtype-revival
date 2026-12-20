import AppKit
import MathCore

/// The status bar text: Style and Size at the insertion point, and the zoom.
public enum StatusText {
    /// Style of the character left of the insertion point ("Math" at the start of a slot).
    public static func make(state: EditorState, zoom: CGFloat, pendingPrefix: String? = nil) -> String {
        let slot = state.currentSlot
        let i = state.cursor.index
        // Left of a template, or at the start of a slot: the Math style.
        let style = i == 0 || slot.items[i - 1].template != nil
            ? Style.mathDisplayName : slot.resolved()[i - 1].style.displayName
        let size = (i == 0 ? nil : slot.items[i - 1].char?.size) ?? slot.size
        let text = "Style: \(style)    Size: \(size.displayName)    Zoom: \(Int((zoom * 100).rounded()))%"
        return pendingPrefix.map { text + "    \($0)" } ?? text
    }
}
