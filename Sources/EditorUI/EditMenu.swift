// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import Diagnostics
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
    /// This reads the content: never for a menu (`canPaste`).
    var pasted: Pasted? {
        if let data = pasteboard.data(forType: .pdf), let c = PDFReader.read(data) { return .equation(c.equation) }
        if let found = PagesSelection.equationPDF(on: pasteboard) { return .equation(found.contents.equation) }
        guard let s = pasteboard.string(forType: .string), !s.isEmpty else { return nil }
        if let eq = Payload.decode(s) { return .equation(eq) }
        // A translation copied with "Include equation data" (Cut and Copy Preferences, #222).
        if let eq = Payload.decode(embeddedIn: s) { return .equation(eq) }
        return .text(s)
    }

    /// The clipboard has a type that `pasted` reads. Only the names of the types: a read of the content can
    /// wait for another device, and a menu that opens must not wait (#495). The content can still be
    /// nothing for the editor, such as a PDF of another program: then Paste beeps.
    var canPaste: Bool {
        let types = pasteboard.types ?? []
        return types.contains(.pdf) || types.contains(.string) || !PagesSelection.candidateTypes(types).isEmpty
    }

    /// The characters of pasted text, in the Math style. Spaces and control characters are
    /// dropped, like typing them.
    static func items(forText text: String) -> [Item] {
        text.unicodeScalars
            .filter { !$0.properties.isWhitespace && $0.properties.generalCategory != .control }
            .map { .char(Char($0)) }
    }

    /// About a paste that waits or did nothing, in the status bar.
    enum PasteNote: Equatable {
        case waits, notHere, changed
        /// Over a limit of an equation (`EquationCodec.Limits`), also for a TeX entry (#510).
        case tooLarge

        var text: String {
            switch self {
            case .waits: "Paste waits for the copy from your other device…"
            case .notHere: "Not pasted: the copy is not on this Mac yet. Paste again in a moment. (\(DiagCode.clipboardNotHere.reference))"
            case .changed: "Not pasted: something changed in the wait. Paste again."
            case .tooLarge:
                "Too large: an equation takes \(EquationCodec.Limits.maxDepth) templates inside each other and \(EquationCodec.Limits.maxItems) characters."
            }
        }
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
        guard canPaste else { NSSound.beep(); return }
        pasteWait?.cancel()
        pasteWait = nil
        if let otherDevice, otherDevice.isElsewhere(pasteboard) { return pasteWhenItIsHere(otherDevice) }
        pasteNote = nil
        insertPasted()
    }

    /// The content is on another device: the editor goes on, and the paste comes when the content is here.
    /// But only when all is as it was at the Cmd+V: else it could replace a new selection, or come after
    /// what the user typed in the meantime.
    private func pasteWhenItIsHere(_ otherDevice: OtherDevice) {
        let pasteboard = pasteboard, count = pasteboard.changeCount
        let state = state, texEntry = texEntry
        pasteNote = .waits
        pasteWait = Task { [weak self] in
            var isHere = true
            do { try await otherDevice.bring(pasteboard) } catch { isHere = false }
            guard let self, !Task.isCancelled else { return }
            pasteWait = nil
            guard isHere else { return refusePaste(.notHere) }
            guard self.state == state, self.texEntry == texEntry, pasteboard.changeCount == count,
                  NSApp?.modalWindow == nil else { return refusePaste(.changed) }
            pasteNote = nil
            insertPasted()
        }
    }

    /// The equation goes to the document now, without the paste that still waits.
    func stopPasteWait() {
        guard let wait = pasteWait else { return }
        wait.cancel()
        pasteWait = nil
        refusePaste(.changed)
    }

    private func refusePaste(_ note: PasteNote) {
        pasteNote = note
        NSSound.beep()
    }

    private func insertPasted() {
        let items: [Item]?
        switch pasted {
        case .equation(let eq)?: items = eq.root.items
        case .text(let t)?:
            // Pasted TeX, when TeX entry is on (#249).
            items = workspacePreferences.allowTeXEntry && TeXReader.looksLikeTeX(t) ? TeXReader.items(t) : Self.items(forText: t)
        case nil: items = []
        }
        insertOrSayWhyNot(items)
    }

    /// Nil: TeX that is too deep. False: not inserted, and the status bar says why.
    @discardableResult
    func insertOrSayWhyNot(_ items: [Item]?) -> Bool {
        if let items, insert(items: items) { return true }
        if items?.isEmpty == true { NSSound.beep() } else { refusePaste(.tooLarge) }
        return false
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
        case #selector(paste(_:)): canPaste
        case #selector(selectAll(_:)): !state.equation.root.items.isEmpty
        default: nil
        }
    }
}
