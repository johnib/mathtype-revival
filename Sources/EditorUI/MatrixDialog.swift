import AppKit

/// The matrix size dialog (Control+M, N; Change Matrix…): rows and columns.
/// A simple form of the MathType Matrix dialog (docs/reference/mathtype6-mac-ui.md
/// section 6); alignments and partition lines are not in it yet.
@MainActor
public enum MatrixDialog {
    /// Largest rows or columns the dialog accepts.
    nonisolated public static let maximum = 32

    /// Shows the dialog modally. Returns nil on Cancel.
    public static func run(rows: Int, columns: Int) -> (rows: Int, columns: Int)? {
        let alert = NSAlert()
        alert.messageText = "Matrix"
        alert.informativeText = "Rows and columns (1–\(maximum))."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let rowsField = NSTextField(string: "\(rows)")
        let columnsField = NSTextField(string: "\(columns)")
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Rows:"), rowsField],
            [NSTextField(labelWithString: "Columns:"), columnsField],
        ])
        grid.frame = NSRect(x: 0, y: 0, width: 180, height: 56)
        rowsField.widthAnchor.constraint(equalToConstant: 60).isActive = true
        alert.accessoryView = grid
        alert.window.initialFirstResponder = rowsField
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return parse(rows: rowsField.stringValue, columns: columnsField.stringValue)
    }

    /// The size from the two fields, or nil if either is not a number in 1...maximum.
    nonisolated public static func parse(rows: String, columns: String) -> (rows: Int, columns: Int)? {
        guard let r = Int(rows.trimmingCharacters(in: .whitespaces)),
              let c = Int(columns.trimmingCharacters(in: .whitespaces)),
              (1...maximum).contains(r), (1...maximum).contains(c) else { return nil }
        return (r, c)
    }
}
