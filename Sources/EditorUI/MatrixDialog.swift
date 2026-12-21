import AppKit
import MathCore

/// What the Matrix dialog sets: the size, the column alignment and the row alignment.
public struct MatrixSpec: Equatable, Sendable {
    public var rows: Int
    public var columns: Int
    public var columnAlignment: HAlignment
    public var rowAlignment: RowAlignment

    public init(rows: Int, columns: Int, columnAlignment: HAlignment = Template.defaultColumnAlignment,
                rowAlignment: RowAlignment = .baseline) {
        self.rows = rows
        self.columns = columns
        self.columnAlignment = columnAlignment
        self.rowAlignment = rowAlignment
    }
}

/// The Matrix dialog (Control+M, N; Change Matrix…): rows, columns, the column alignment
/// Left / Center / Right / At = / At . and the row alignment Top / Baseline / Bottom
/// (docs/reference/mathtype6-mac-ui.md section 6, #164). Not in it yet: equal widths and
/// heights, partition lines.
@MainActor
public final class MatrixDialog {
    /// Largest rows or columns the dialog accepts.
    nonisolated public static let maximum = 32
    /// The column alignment choices, in popup order.
    public static let alignments: [(HAlignment, String)] = [
        (.left, "Left"), (.center, "Center"), (.right, "Right"), (.equals, "At ="), (.decimal, "At ."),
    ]
    /// The row alignment choices, in popup order.
    public static let rowAlignments: [(RowAlignment, String)] = [(.top, "Top"), (.baseline, "Baseline"), (.bottom, "Bottom")]

    public let alert: NSAlert
    public let rowsField: NSTextField
    public let columnsField: NSTextField
    public let alignmentPopup: NSPopUpButton
    public let rowAlignmentPopup: NSPopUpButton

    public init(_ spec: MatrixSpec) {
        alert = NSAlert()
        alert.messageText = "Matrix"
        alert.informativeText = "Rows and columns (1–\(Self.maximum))."
        alert.icon = StatusIcon.appIcon(pointSize: 64)
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        rowsField = NSTextField(string: "\(spec.rows)")
        columnsField = NSTextField(string: "\(spec.columns)")
        alignmentPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        alignmentPopup.addItems(withTitles: Self.alignments.map(\.1))
        alignmentPopup.selectItem(at: Self.alignments.firstIndex { $0.0 == spec.columnAlignment } ?? 1)
        alignmentPopup.setAccessibilityIdentifier("matrix.columnAlignment")
        rowAlignmentPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        rowAlignmentPopup.addItems(withTitles: Self.rowAlignments.map(\.1))
        rowAlignmentPopup.selectItem(at: Self.rowAlignments.firstIndex { $0.0 == spec.rowAlignment } ?? 1)
        rowAlignmentPopup.setAccessibilityIdentifier("matrix.rowAlignment")
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Rows:"), rowsField],
            [NSTextField(labelWithString: "Columns:"), columnsField],
            [NSTextField(labelWithString: "Column alignment:"), alignmentPopup],
            [NSTextField(labelWithString: "Row alignment:"), rowAlignmentPopup],
        ])
        grid.frame = NSRect(x: 0, y: 0, width: 240, height: 116)
        // Rows and Columns: the same width, at the same left edge (#167).
        for field in [rowsField, columnsField] { field.widthAnchor.constraint(equalToConstant: 60).isActive = true }
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.rowAlignment = .firstBaseline
        alert.accessoryView = grid
        alert.window.initialFirstResponder = rowsField
    }

    /// The values in the dialog, or nil if rows or columns is not a number in 1...maximum.
    public var spec: MatrixSpec? {
        guard let size = Self.parse(rows: rowsField.stringValue, columns: columnsField.stringValue) else { return nil }
        let i = alignmentPopup.indexOfSelectedItem
        let a = Self.alignments.indices.contains(i) ? Self.alignments[i].0 : Template.defaultColumnAlignment
        let r = rowAlignmentPopup.indexOfSelectedItem
        let row = Self.rowAlignments.indices.contains(r) ? Self.rowAlignments[r].0 : .baseline
        return MatrixSpec(rows: size.rows, columns: size.columns, columnAlignment: a, rowAlignment: row)
    }

    /// Shows the dialog modally. Returns nil on Cancel or a bad value.
    public static func run(_ spec: MatrixSpec) -> MatrixSpec? {
        let d = MatrixDialog(spec)
        guard Presentation.presenter.runModal(d.alert) == .alertFirstButtonReturn else { return nil }
        return d.spec
    }

    /// The variable-size row / column dialog: one field, the number of elements.
    /// Returns nil on Cancel or a bad value.
    public static func runVector(row: Bool, length: Int) -> Int? {
        let alert = NSAlert()
        alert.messageText = row ? "Variable-size row" : "Variable-size column"
        alert.informativeText = (row ? "Columns" : "Rows") + " (1–\(maximum))."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: "\(length)")
        field.frame = NSRect(x: 0, y: 0, width: 60, height: 22)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard Presentation.presenter.runModal(alert) == .alertFirstButtonReturn else { return nil }
        return parse(length: field.stringValue)
    }

    /// The length from the field, or nil if it is not a number in 1...maximum.
    nonisolated public static func parse(length: String) -> Int? {
        guard let n = Int(length.trimmingCharacters(in: .whitespaces)), (1...maximum).contains(n) else { return nil }
        return n
    }

    /// The size from the two fields, or nil if either is not a number in 1...maximum.
    nonisolated public static func parse(rows: String, columns: String) -> (rows: Int, columns: Int)? {
        guard let r = Int(rows.trimmingCharacters(in: .whitespaces)),
              let c = Int(columns.trimmingCharacters(in: .whitespaces)),
              (1...maximum).contains(r), (1...maximum).contains(c) else { return nil }
        return (r, c)
    }
}
