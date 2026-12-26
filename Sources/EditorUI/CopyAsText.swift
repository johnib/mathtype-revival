// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import Diagnostics
import AppKit
import MathExport

/// Edit > Copy as LaTeX and Copy as MathML: the selection, else the whole equation, as plain text on
/// the clipboard.
@MainActor
public enum CopyAsText {
    public static let latexTitle = "Copy as LaTeX"
    public static let mathMLTitle = "Copy as MathML"

    /// Adds the two items after Copy in the Edit menu.
    static func addItems(to edit: NSMenu) {
        let at = (edit.items.firstIndex { $0.action == #selector(NSText.copy(_:)) } ?? edit.items.count - 1) + 1
        edit.insertItem(withTitle: mathMLTitle, action: #selector(EditorWindowController.copyAsMathML(_:)),
                        keyEquivalent: "", at: at)
        edit.insertItem(withTitle: latexTitle, action: #selector(EditorWindowController.copyAsLaTeX(_:)),
                        keyEquivalent: "", at: at)
    }

    static let actions: Set<Selector> = [#selector(EditorWindowController.copyAsLaTeX(_:)),
                                         #selector(EditorWindowController.copyAsMathML(_:))]

    public static func write(_ text: String, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

extension EditorWindowController {
    @objc public func copyAsLaTeX(_ sender: Any?) {
        guard equationView.completeTeXEntry() else { return }
        let eq = equationView.state.selectedEquation ?? equationView.state.equation
        guard !eq.root.items.isEmpty else { AlertSound.play(); return }
        CopyAsText.write(LaTeXWriter.latex(eq, functions: settings.functionNames), to: host.copyPasteboard)
        FeatureUse.exportCopied(.latex)
    }

    @objc public func copyAsMathML(_ sender: Any?) {
        guard equationView.completeTeXEntry() else { return }
        let eq = equationView.state.selectedEquation ?? equationView.state.equation
        guard !eq.root.items.isEmpty else { AlertSound.play(); return }
        CopyAsText.write(MathMLWriter.mathML(eq, functions: settings.functionNames), to: host.copyPasteboard)
        FeatureUse.exportCopied(.mathml)
    }
}
