// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore

/// What the Matrix dialog sets: the size, the column and row alignment, equal column widths
/// and row heights, and the partition lines.
public struct MatrixSpec: Equatable, Sendable {
    public var rows: Int
    public var columns: Int
    /// Nil: the columns (rows) do not have the same alignment, and each keeps its own (#506).
    public var columnAlignment: HAlignment?
    public var rowAlignment: RowAlignment?
    public var equalColumnWidths: Bool
    public var equalRowHeights: Bool
    /// `columnLines[i]`: the line between columns i and i+1; `rowLines[i]` between rows i and i+1.
    public var columnLines: [MatrixLine]
    public var rowLines: [MatrixLine]

    public init(rows: Int, columns: Int, columnAlignment: HAlignment? = Template.defaultColumnAlignment,
                rowAlignment: RowAlignment? = .baseline, equalColumnWidths: Bool = false,
                equalRowHeights: Bool = false, columnLines: [MatrixLine] = [], rowLines: [MatrixLine] = []) {
        self.rows = rows
        self.columns = columns
        self.columnAlignment = columnAlignment
        self.rowAlignment = rowAlignment
        self.equalColumnWidths = equalColumnWidths
        self.equalRowHeights = equalRowHeights
        self.columnLines = columnLines
        self.rowLines = rowLines
    }

    /// The values of a matrix (Change Matrix…).
    public init(_ t: Template) {
        var rows = 1, columns = 1
        if case .matrix(let r, let c) = t.kind { (rows, columns) = (r, c) }
        let columnAlignments = Set((0..<columns).map(t.alignment(column:))), rowAlignments = Set((0..<rows).map(t.rowAlignment))
        self.init(rows: rows, columns: columns, columnAlignment: columnAlignments.count == 1 ? columnAlignments.first : nil,
                  rowAlignment: rowAlignments.count == 1 ? rowAlignments.first : nil,
                  equalColumnWidths: t.equalColumnWidths, equalRowHeights: t.equalRowHeights,
                  columnLines: Template.normalized(t.columnLines, count: columns - 1),
                  rowLines: Template.normalized(t.rowLines, count: rows - 1))
    }
}

/// The Matrix dialog (Control+M, N; Change Matrix…): rows, columns, the column alignment
/// Left / Center / Right / At = / At ., the row alignment Top / Baseline / Bottom, Equal
/// column widths, Equal row heights, and a preview grid where a click between two cells cycles
/// the partition line there solid -> dashed -> dotted -> none, with "Clear all lines"
/// (docs/reference/mathtype6-mac-ui.md section 6, #164). Lines are only between cells
/// (best guess, not verified on 6.7h).
@MainActor
public final class MatrixDialog {
    /// Largest rows or columns the dialog accepts.
    nonisolated public static let maximum = 32
    /// The column alignment choices, in popup order.
    public static let alignments: [(HAlignment, String)] = [
        (.left, "Left"), (.center, "Center"), (.right, "Right"), (.equals, "At ="), (.decimal, "At ."),
    ]
    /// After the choices, only when Change Matrix opens on such a matrix: each column (row) keeps its alignment (#506).
    public static let mixedTitle = "Mixed"
    /// The row alignment choices, in popup order.
    public static let rowAlignments: [(RowAlignment, String)] = [(.top, "Top"), (.baseline, "Baseline"), (.bottom, "Bottom")]

    public let alert: NSAlert
    public let rowsField: NSTextField
    public let columnsField: NSTextField
    public let alignmentPopup: NSPopUpButton
    public let rowAlignmentPopup: NSPopUpButton
    public let equalColumnsCheckbox: NSButton
    public let equalRowsCheckbox: NSButton
    public let linesPreview: MatrixLinesView
    public let clearLinesButton: NSButton
    private var observers: [NSObjectProtocol] = []
    private var check: AlertCheck!

    public init(_ spec: MatrixSpec) {
        alert = AppAlert.editorDialog()
        alert.messageText = "Matrix"
        alert.informativeText = "Rows and columns (1–\(Self.maximum))."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        rowsField = NSTextField(string: "\(spec.rows)")
        columnsField = NSTextField(string: "\(spec.columns)")
        alignmentPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        alignmentPopup.addItems(withTitles: Self.alignments.map(\.1))
        Self.select(Self.alignments.firstIndex { $0.0 == spec.columnAlignment }, in: alignmentPopup)
        alignmentPopup.setAccessibilityIdentifier("matrix.columnAlignment")
        rowAlignmentPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        rowAlignmentPopup.addItems(withTitles: Self.rowAlignments.map(\.1))
        Self.select(Self.rowAlignments.firstIndex { $0.0 == spec.rowAlignment }, in: rowAlignmentPopup)
        rowAlignmentPopup.setAccessibilityIdentifier("matrix.rowAlignment")
        equalColumnsCheckbox = NSButton(checkboxWithTitle: "Equal column widths", target: nil, action: nil)
        equalColumnsCheckbox.state = spec.equalColumnWidths ? .on : .off
        equalRowsCheckbox = NSButton(checkboxWithTitle: "Equal row heights", target: nil, action: nil)
        equalRowsCheckbox.state = spec.equalRowHeights ? .on : .off
        linesPreview = MatrixLinesView(rows: spec.rows, columns: spec.columns,
                                       columnLines: spec.columnLines, rowLines: spec.rowLines)
        linesPreview.setAccessibilityIdentifier("matrix.lines")
        linesPreview.widthAnchor.constraint(equalToConstant: 120).isActive = true
        linesPreview.heightAnchor.constraint(equalToConstant: 80).isActive = true
        clearLinesButton = NSButton(title: "Clear all lines", target: linesPreview,
                                    action: #selector(MatrixLinesView.clearAllLines(_:)))
        let rows: [(String?, NSView)] = [
            ("Rows:", rowsField), ("Columns:", columnsField), ("Column alignment:", alignmentPopup), (nil, equalColumnsCheckbox),
            ("Row alignment:", rowAlignmentPopup), (nil, equalRowsCheckbox), ("Partition lines:", linesPreview), (nil, clearLinesButton),
        ]
        let grid = NSGridView(views: rows.map { title, view in
            guard let title else { return [NSGridCell.emptyContentView, view] }
            view.setAccessibilityName(title)
            return [NSTextField(labelWithString: title), view]
        })
        grid.frame = NSRect(x: 0, y: 0, width: 260, height: 280)
        // Rows and Columns: the same width, at the same left edge (#167).
        for field in [rowsField, columnsField] { field.widthAnchor.constraint(equalToConstant: 60).isActive = true }
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.rowAlignment = .firstBaseline
        // As wide as its widest row needs: a fixed 260 cut "Equal column widths" off (#252).
        let fit = grid.fittingSize
        grid.frame.size = NSSize(width: max(260, ceil(fit.width)), height: max(280, ceil(fit.height)))
        alert.accessoryView = grid
        alert.window.initialFirstResponder = rowsField
        // The preview follows the Rows and Columns fields.
        for field in [rowsField, columnsField] {
            observers.append(NotificationCenter.default.addObserver(
                forName: NSControl.textDidChangeNotification, object: field, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.sizeChanged() }
                })
        }
        check = AlertCheck(alert) { [weak self] in
            guard let self else { return nil }
            return Self.rule("Rows").problem(rowsField) ?? Self.rule("Columns").problem(columnsField)
        }
    }

    /// Nil: mixed.
    private static func select(_ index: Int?, in popup: NSPopUpButton) {
        if index == nil { popup.addItem(withTitle: mixedTitle) }
        popup.selectItem(at: index ?? popup.numberOfItems - 1)
    }

    isolated deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
    }

    /// Resizes the preview to the Rows and Columns fields (when they hold a valid size).
    public func sizeChanged() {
        guard let size = Self.parse(rows: rowsField.stringValue, columns: columnsField.stringValue) else { return }
        linesPreview.resize(rows: size.rows, columns: size.columns)
    }

    /// The values in the dialog, or nil if rows or columns is not a number in 1...maximum.
    public var spec: MatrixSpec? {
        guard let size = Self.parse(rows: rowsField.stringValue, columns: columnsField.stringValue) else { return nil }
        let i = alignmentPopup.indexOfSelectedItem
        let a = Self.alignments.indices.contains(i) ? Self.alignments[i].0 : nil
        let r = rowAlignmentPopup.indexOfSelectedItem
        let row = Self.rowAlignments.indices.contains(r) ? Self.rowAlignments[r].0 : nil
        return MatrixSpec(rows: size.rows, columns: size.columns, columnAlignment: a, rowAlignment: row,
                          equalColumnWidths: equalColumnsCheckbox.state == .on,
                          equalRowHeights: equalRowsCheckbox.state == .on,
                          columnLines: Template.normalized(linesPreview.columnLines, count: size.columns - 1),
                          rowLines: Template.normalized(linesPreview.rowLines, count: size.rows - 1))
    }

    /// Shows the dialog modally. Returns nil on Cancel. With a bad value the dialog stays open (#505).
    public static func run(_ spec: MatrixSpec) -> MatrixSpec? {
        let d = MatrixDialog(spec)
        guard Presentation.presenter.runModal(d.alert) == .alertFirstButtonReturn else { return nil }
        return d.spec
    }

    /// The variable-size row / column dialog: one field, the number of elements.
    /// Returns nil on Cancel. With a bad value the dialog stays open (#505).
    public static func runVector(row: Bool, length: Int) -> Int? {
        let alert = AppAlert.editorDialog()
        alert.messageText = row ? "Variable-size row" : "Variable-size column"
        alert.informativeText = (row ? "Columns" : "Rows") + " (1–\(maximum))."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: "\(length)")
        field.frame = NSRect(x: 0, y: 0, width: 60, height: 22)
        field.setAccessibilityName(row ? "Columns" : "Rows")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        let check = AlertCheck(alert) { rule(row ? "Columns" : "Rows").problem(field) }
        return withExtendedLifetime(check) {
            guard Presentation.presenter.runModal(alert) == .alertFirstButtonReturn else { return nil }
            return parse(length: field.stringValue)
        }
    }

    nonisolated private static func rule(_ name: String) -> NumberRule {
        NumberRule(name: name, range: 1...Double(maximum), whole: true)
    }

    /// The length from the field, or nil if it is not a number in 1...maximum.
    nonisolated public static func parse(length: String) -> Int? {
        rule("").value(length).map { Int($0) }
    }

    /// The size from the two fields, or nil if either is not a number in 1...maximum.
    nonisolated public static func parse(rows: String, columns: String) -> (rows: Int, columns: Int)? {
        guard let r = parse(length: rows), let c = parse(length: columns) else { return nil }
        return (r, c)
    }
}

/// The Matrix dialog's preview: a grid of cells; a click near a boundary between two columns
/// or two rows cycles its partition line (solid -> dashed -> dotted -> none).
@MainActor
public final class MatrixLinesView: NSView {
    public private(set) var rows: Int
    public private(set) var columns: Int
    /// Also the lines past the size now: a user who types 12 in Rows goes through 1 (#564).
    private var keptColumnLines: [MatrixLine]
    private var keptRowLines: [MatrixLine]
    /// The line of each boundary that the preview shows.
    public var columnLines: [MatrixLine] { Self.shown(keptColumnLines, columns - 1) }
    public var rowLines: [MatrixLine] { Self.shown(keptRowLines, rows - 1) }

    private static func shown(_ kept: [MatrixLine], _ count: Int) -> [MatrixLine] {
        (0..<count).map { $0 < kept.count ? kept[$0] : .none }
    }

    public init(rows: Int, columns: Int, columnLines: [MatrixLine] = [], rowLines: [MatrixLine] = []) {
        self.rows = max(rows, 1)
        self.columns = max(columns, 1)
        keptColumnLines = columnLines
        keptRowLines = rowLines
        super.init(frame: NSRect(x: 0, y: 0, width: 120, height: 80))
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Partition lines")
    }

    /// "after column 1 solid, after row 2 dashed".
    public override func accessibilityValue() -> Any? {
        func text(_ lines: [MatrixLine], _ name: String) -> [String] {
            lines.enumerated().compactMap { $1 == .none ? nil : "after \(name) \($0 + 1) \($1.rawValue)" }
        }
        let all = text(columnLines, "column") + text(rowLines, "row")
        return all.isEmpty ? "none" : all.joined(separator: ", ")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    public override var isFlipped: Bool { true }

    /// A new size: a line of a boundary that is gone comes back with the boundary.
    public func resize(rows r: Int, columns c: Int) {
        rows = max(r, 1)
        columns = max(c, 1)
        needsDisplay = true
    }

    @objc public func clearAllLines(_ sender: Any?) {
        keptColumnLines = []
        keptRowLines = []
        needsDisplay = true
    }

    /// Which boundary a point (view coordinates, y down) is nearest to, if it is within a
    /// quarter cell of one: a column boundary (true) or a row boundary (false), and its index.
    public func boundary(at p: NSPoint) -> (column: Bool, index: Int)? {
        let cw = bounds.width / CGFloat(columns), rh = bounds.height / CGFloat(rows)
        var best: (column: Bool, index: Int, distance: CGFloat)?
        for i in 0..<(columns - 1) {
            let d = abs(p.x - cw * CGFloat(i + 1))
            if d <= cw / 4, d < (best?.distance ?? .infinity) { best = (true, i, d) }
        }
        for i in 0..<(rows - 1) {
            let d = abs(p.y - rh * CGFloat(i + 1))
            if d <= rh / 4, d < (best?.distance ?? .infinity) { best = (false, i, d) }
        }
        return best.map { ($0.column, $0.index) }
    }

    /// Cycles the line at the boundary nearest to `p`. False: not near a boundary.
    @discardableResult
    public func click(at p: NSPoint) -> Bool {
        guard let b = boundary(at: p) else { return false }
        func cycle(_ kept: inout [MatrixLine]) {
            while kept.count <= b.index { kept.append(.none) }
            kept[b.index] = kept[b.index].next
        }
        if b.column { cycle(&keptColumnLines) } else { cycle(&keptRowLines) }
        needsDisplay = true
        return true
    }

    public override func mouseDown(with event: NSEvent) {
        if !click(at: convert(event.locationInWindow, from: nil)) { AlertSound.play() }
    }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        let cw = bounds.width / CGFloat(columns), rh = bounds.height / CGFloat(rows)
        // Cells: small gray boxes.
        NSColor.tertiaryLabelColor.setStroke()
        for r in 0..<rows {
            for c in 0..<columns {
                let cell = NSRect(x: CGFloat(c) * cw, y: CGFloat(r) * rh, width: cw, height: rh).insetBy(dx: cw * 0.25, dy: rh * 0.25)
                NSBezierPath(rect: cell).stroke()
            }
        }
        NSColor.labelColor.setStroke()
        func stroke(_ line: MatrixLine, from a: NSPoint, to b: NSPoint) {
            guard line != .none else { return }
            let path = NSBezierPath()
            path.move(to: a)
            path.line(to: b)
            path.lineWidth = 1.5
            switch line {
            case .dashed: path.setLineDash([5, 3], count: 2, phase: 0)
            case .dotted: path.setLineDash([1.5, 2.5], count: 2, phase: 0)
            default: break
            }
            path.stroke()
        }
        for (i, l) in columnLines.enumerated() {
            let x = cw * CGFloat(i + 1)
            stroke(l, from: NSPoint(x: x, y: 0), to: NSPoint(x: x, y: bounds.height))
        }
        for (i, l) in rowLines.enumerated() {
            let y = rh * CGFloat(i + 1)
            stroke(l, from: NSPoint(x: 0, y: y), to: NSPoint(x: bounds.width, y: y))
        }
        NSColor.separatorColor.setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }
}
