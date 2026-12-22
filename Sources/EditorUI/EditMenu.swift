// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathExport

/// Edit > Cut, Paste and Select All in the equation view (#66).
extension EquationView {
    /// What Edit > Paste would insert.
    enum Pasted: Equatable {
        case equation(Equation)
        case text(String)
    }

    /// One of our equations (a PDF with its payload, the original PDF that Pages puts under its
    /// own types for a copied picture (#70), or the payload as text), else plain text.
    /// Read once per pasteboard change: menu validation asks each time the Edit menu opens (#73).
    var pasted: Pasted? {
        let name = pasteboard.name, count = pasteboard.changeCount
        if let c = pasteCache, c.name == name, c.changeCount == count { return c.value }
        let value = readPasteboard()
        pasteCache = PasteCache(name: name, changeCount: count, value: value)
        return value
    }

    struct PasteCache {
        var name: NSPasteboard.Name
        var changeCount: Int
        var value: Pasted?
    }

    private func readPasteboard() -> Pasted? {
        if let data = pasteboard.data(forType: .pdf), let c = PDFReader.read(data) { return .equation(c.equation) }
        if let found = PagesSelection.equationPDF(on: pasteboard) { return .equation(found.contents.equation) }
        guard let s = pasteboard.string(forType: .string), !s.isEmpty else { return nil }
        if let eq = Payload.decode(s) { return .equation(eq) }
        // A translation copied with "Include equation data" (Cut and Copy Preferences, #222).
        if let eq = Payload.decode(embeddedIn: s) { return .equation(eq) }
        return .text(s)
    }

    /// The characters of pasted text, in the Math style. Spaces and control characters are
    /// dropped, like typing them.
    static func items(forText text: String) -> [Item] {
        text.unicodeScalars
            .filter { !$0.properties.isWhitespace && $0.properties.generalCategory != .control }
            .map { .char(Char($0)) }
    }

    /// Puts the selection on the pasteboard as an equation and removes it.
    @objc public func cut(_ sender: Any?) {
        var s = state
        guard let items = s.cutSelection() else { NSSound.beep(); return }
        let cutEquation = withDefinitions(Equation(root: Slot(items: items)))
        guard let pdf = try? PDFWriter.make(cutEquation, layout: layoutEngine) else {
            NSSound.beep()
            return
        }
        onCopy?(pdf, cutEquation)
        state = s
    }

    /// Inserts the pasteboard's equation or text at the insertion point, in place of the selection.
    @objc public func paste(_ sender: Any?) {
        let items: [Item]
        switch pasted {
        case .equation(let eq)?: items = eq.root.items
        case .text(let t)?:
            // Pasted TeX, when TeX entry is on (#249).
            items = workspacePreferences.allowTeXEntry && TeXReader.looksLikeTeX(t) ? TeXReader.items(t) : Self.items(forText: t)
        case nil: items = []
        }
        guard insert(items: items) else { NSSound.beep(); return }
    }

    @objc public override func selectAll(_ sender: Any?) {
        var s = state
        guard s.selectAll() else { NSSound.beep(); return }
        state = s
    }

    /// Nil for items other than Cut, Paste and Select All.
    func validateEditMenu(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(cut(_:)): state.selection != nil
        case #selector(paste(_:)): pasted != nil
        case #selector(selectAll(_:)): !state.equation.root.items.isEmpty
        default: nil
        }
    }
}
