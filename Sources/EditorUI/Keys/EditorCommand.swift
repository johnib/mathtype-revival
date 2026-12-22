// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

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

    /// Any template (the M4 palette items and shortcuts without a named case).
    case template(TemplateKind)
    /// A mark on the character left of the insertion point (Embellishments palette).
    case embellish(Embellishment)
    case removeEmbellishments

    // Matrices
    case matrix(rows: Int, columns: Int)
    /// Control+M, N opens the matrix dialog.
    case matrixDialog
    /// Matrices palette, variable-size row / column: asks for the length of a 1 x n row
    /// (true) or n x 1 column (false) matrix.
    case vectorDialog(row: Bool)
    /// Format > Matrix: add or delete a row or column of the matrix around the insertion point.
    case matrixEdit(MatrixEdit)
    /// Format > Matrix > Change Matrix… (Control+M, C): the dialog for the current matrix.
    case changeMatrix

    /// Format > Align Left / Center / Right: pile lines or the matrix column.
    case align(HAlignment)
    /// Format > Align At Top / Center / Bottom: the pile or matrix around the insertion point (#164).
    case verticalAlign(VAlignment)
    /// Cmd+Shift+A: the next Fence Alignment of the fence around the insertion point (K7, #219).
    case rotateFenceAlignment

    // Styles and one-character Greek
    case style(StyleName)
    case greekCharacter(Character)
    /// One symbol with the style its palette item has (Cmd+K, Cmd+Shift+K, Cmd+D shortcuts).
    case symbol(Unicode.Scalar, style: Style?)
    /// One character in a one-shot style (Cmd+B Vector-Matrix, Cmd+U User 1, Cmd+Option+U User 2).
    case styledCharacter(Character, Style)

    // Sizes
    case smaller
    case larger

    // Navigation and spacing
    case nextSlot
    case previousSlot
    /// Navigation in K7 (#500): Cmd+Shift+S or a double-click, and Cmd+Shift+Left / Right.
    case selectSlot
    case skipLeft
    case skipRight
    case nudge(NudgeDirection)
    case thinSpace
    case thickSpace
    /// Zero space (Shift+Space), 1-point space (Control+Option+Space), em space (Cmd+K, 4).
    case zeroSpace
    case onePointSpace
    case emSpace

    // Toolbar (#354)
    /// Cmd+F5..F9: the keyboard goes to a toolbar part (M5 p.35, TB7).
    case focusToolbar(ToolbarPart)
    /// Cmd+F10, then 1..9: tab n (0-based here) comes to the front.
    case bringTabToFront(Int)

    public enum StyleName: String, CaseIterable, Sendable {
        case math, text, function, variable, greek, vectorMatrix, user1, user2
    }

    public enum NudgeDirection: String, CaseIterable, Sendable {
        case left, right, up, down
    }
}
