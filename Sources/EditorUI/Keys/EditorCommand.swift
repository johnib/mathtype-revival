/// A command that a keyboard shortcut produces in the equation editor.
/// The editor model (M1) maps each case to an edit. See docs/spec.md and
/// docs/reference/mathtype6-mac-ui.md section 5.
public enum EditorCommand: Hashable, Sendable {
    // Fractions and radicals
    case fraction
    case reducedFraction
    /// Full-size diagonal fraction (Cmd+/). docs/spec.md calls it "slash fraction".
    case diagonalFraction
    /// Slash fraction (Cmd+T, Control+/), the MathType 7 "Slash fraction" template.
    case slashFraction
    case squareRoot
    case nthRoot

    // Scripts
    case superscript
    case `subscript`
    case subSuperscript

    // Fences
    case parentheses
    case brackets
    case braces
    case absoluteValue

    // Big operators
    case sumWithLimits
    case integralWithLimits

    // Matrices
    case matrix(rows: Int, columns: Int)
    /// Control+M, N opens the matrix dialog.
    case matrixDialog

    // Styles and one-character Greek
    case style(StyleName)
    case greekCharacter(Character)

    // Sizes
    case smaller
    case larger

    // Navigation and spacing
    case nextSlot
    case previousSlot
    case nudge(NudgeDirection)
    case thinSpace
    case thickSpace

    public enum StyleName: String, CaseIterable, Sendable {
        case math, text, function, variable, greek, vectorMatrix, user1, user2
    }

    public enum NudgeDirection: String, CaseIterable, Sendable {
        case left, right, up, down
    }
}
