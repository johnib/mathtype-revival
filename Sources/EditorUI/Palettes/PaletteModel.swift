// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import MathCore

/// How sure we are of a fact, as in docs/reference/mathtype6-mac-ui.md.
public enum Confidence: String, Sendable, Hashable {
    /// Seen in a Mac 6.x picture or document.
    case verified
    /// Seen in Mac 5.x, or in 7.x / Windows docs.
    case inferred
    /// No 6.x, 5.x or 7.x source for the contents: our documented best guess,
    /// not verified on 6.7h (docs/reference/mathtype6-mac-ui.md, "Best-guess values").
    case bestGuess
    /// No source found; the contents are our placeholder.
    case unknown
}

/// What a palette pick does.
public enum PaletteAction: Hashable, Sendable {
    /// Insert one character. `style` is the style MathType gives it (nil = Math, the automatic style).
    case insert(Unicode.Scalar, style: Style?)
    /// Send an editor command (the same command a shortcut sends).
    case command(EditorCommand)
    /// A template or embellishment with no `EditorCommand` yet (M2/M4 add them).
    /// The id names it; picking it does nothing.
    case pending(String)
    /// Insert a whole expression (a tabbed-bar cell); the id is a `BarExpressions` key.
    case expression(String)

    public var command: EditorCommand? {
        if case .command(let c) = self { return c }
        return nil
    }
}

/// One cell of a palette or bar.
public struct PaletteItem: Hashable, Sendable {
    /// The name the tooltip and the status bar show.
    public let name: String
    public let icon: PaletteIcon
    public let action: PaletteAction

    public init(_ name: String, _ icon: PaletteIcon, _ action: PaletteAction) {
        self.name = name
        self.icon = icon
        self.action = action
    }
}

/// A popup palette: the toolbar button face and the grid it opens.
public struct Palette: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case symbol, template }

    public let id: String
    public let name: String
    public let kind: Kind
    /// The button face in the toolbar (the representative symbols, e.g. "≤≠≈").
    public let face: PaletteIcon
    /// Columns of the popup grid (items fill left to right, then down).
    public let columns: Int
    /// Whether the grid shape is known from a picture.
    public let gridConfidence: Confidence
    public let itemsConfidence: Confidence
    public let items: [PaletteItem]
}

/// One tab of the tabbed bar: a large bar (big cells) and a small bar.
public struct BarTab: Hashable, Sendable {
    public let name: String
    public let confidence: Confidence
    public let large: [PaletteItem]
    public let small: [PaletteItem]
}
