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
        /// Data of an equation that this version cannot read.
        case unreadable
    }

    /// One of our equations (a PDF with its payload, the original PDF that Pages puts under its
    /// own types for a copied picture (#70), or the payload as text), else plain text.
    /// This reads the content: never for a menu (`canPaste`).
    var pasted: Pasted? {
        if let data = pasteboard.data(forType: .pdf), let c = PDFReader.read(data) { return .equation(c.equation) }
        if let found = PagesSelection.equationPDF(on: pasteboard) { return .equation(found.contents.equation) }
        let pdfs = PagesSelection.candidateTypes(pasteboard.types ?? []) + [.pdf]
        if pdfs.contains(where: { pasteboard.data(forType: $0).map(PDFReader.hasUnreadablePayload) == true }) { return .unreadable }
        guard let s = pasteboard.string(forType: .string), !s.isEmpty else { return nil }
        if let eq = Payload.decode(s) { return .equation(eq) }
        // A translation copied with "Include equation data" (Cut and Copy Preferences, #222).
        if let eq = Payload.decode(embeddedIn: s) { return .equation(eq) }
        return Payload.isPayload(s) ? .unreadable : .text(s.withComposedAccents)
    }

    /// The clipboard has a type that `pasted` reads. Only the names of the types: a read of the content can
    /// wait for another device, and a menu that opens must not wait (#495). The content can still be
    /// nothing for the editor, such as a PDF of another program: then Paste beeps.
    var canPaste: Bool {
        let types = pasteboard.types ?? []
        return types.contains(.pdf) || types.contains(.string) || !PagesSelection.candidateTypes(types).isEmpty
    }

    /// The characters of pasted text, in the Math style. Spaces and control characters are
    /// dropped, like typing them. A mark that follows its letter, as in x̄, is a mark on it (#585).
    static func items(forText text: String) -> [Item] {
        Slot(text: text).withMarksOnLetters().items.filter {
            $0.char.map { !$0.scalar.properties.isWhitespace && $0.scalar.properties.generalCategory != .control } ?? true
        }
    }

    /// Why there is no paste, in the status bar.
    enum PasteNote: Equatable {
        case waits, notHere, changed // a paste from another device
        case unreadable
        /// Over a limit of an equation (`EquationCodec.Limits`, #510).
        case tooLarge
        /// The paste is in, without this color (#540).
        case unknownColor(String)

        var text: String {
            switch self {
            case .waits: "Paste waits for the copy from your other device…"
            case .notHere: "Not pasted: the copy is not on this Mac yet. Paste again in a moment. (\(DiagCode.clipboardNotHere.reference))"
            case .changed: "Not pasted: something changed in the wait. Paste again."
            case .unknownColor(let name): "Pasted without the color \(name): it is not known."
            case .tooLarge:
                "Not pasted: an equation takes \(EquationCodec.Limits.maxDepth) templates inside each other and \(EquationCodec.Limits.maxItems) characters."
            case .unreadable: "Not pasted: the equation is from a newer version of the app, or its data is damaged."
            }
        }
    }

    /// Puts the selection on the pasteboard as an equation and removes it.
    @objc public func cut(_ sender: Any?) {
        endOpenShortcut()
        var s = state
        // An open TeX entry replaces the selection, so there is nothing to cut before it is in.
        guard texEntry == nil, let selected = s.selectedEquation, s.cutSelection() != nil else { AlertSound.play(); return }
        let cutEquation = withDefinitions(selected)
        guard let pdf = try? PDFWriter.make(cutEquation, layout: layoutEngine) else {
            AlertSound.play()
            return
        }
        onCopy?(pdf, cutEquation)
        state = s
    }

    /// Inserts the pasteboard's equation or text at the insertion point, in place of the selection.
    @objc public func paste(_ sender: Any?) {
        endOpenShortcut()
        guard canPaste else { AlertSound.play(); return }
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
        AlertSound.play()
    }

    private func insertPasted() {
        let pasted = pasted
        if let tex = texEntry {
            // Into the TeX, as typed; an equation goes in after the TeX (#499).
            if case .text(let t)? = pasted {
                texEntry = TeXReader.joined(tex, t)
                return
            }
            guard completeTeXEntry() else { return }
        }
        let items: [Item]?
        var isNewText = false, note: PasteNote?
        switch pasted {
        case .equation(let eq)?:
            // Nothing here yet: the same equation as the copied one, with its look (#515).
            if state.equation.root.items.isEmpty, !eq.root.items.isEmpty { return replace(with: eq) }
            items = eq.root.items
        case .text(let t)?:
            isNewText = true
            // Pasted TeX, when TeX entry is on (#249).
            let isTeX = workspacePreferences.allowTeXEntry && TeXReader.looksLikeTeX(t)
            items = isTeX ? TeXReader.items(t).map { Slot(items: $0).withMarksOnLetters().items } : Self.items(forText: t)
            if isTeX, case .unknownColor(let c)? = TeXReader.problem(in: t) { note = .unknownColor(c) }
        case .unreadable?: return refusePaste(.unreadable)
        case nil: items = []
        }
        // Nil: TeX that is too deep.
        if let items, items.isEmpty { return AlertSound.play() }
        guard let items, insert(items: items, inTypingColor: isNewText) else { return refusePaste(.tooLarge) }
        pasteNote = note
    }

    /// The whole equation becomes `equation`, as one undo step; its styles, sizes and spacing go to the settings.
    private func replace(with equation: Equation) {
        var s = state
        guard s.replace(with: equation, look: look()) else { AlertSound.play(); return }
        onPasted?(equation)
        state = s
    }

    @objc public override func selectAll(_ sender: Any?) {
        guard completeTeXEntry() else { return }
        var s = state
        guard s.selectAll() else { AlertSound.play(); return }
        state = s
    }

    /// Nil for items other than Cut, Paste and Select All.
    func validateEditMenu(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(cut(_:)): state.selection != nil && texEntry == nil
        case #selector(paste(_:)): canPaste
        case #selector(selectAll(_:)): hasContent
        default: nil
        }
    }
}
