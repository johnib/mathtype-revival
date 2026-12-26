// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import EditorUI
import MathCore

/// Puts an equation into the document as a native equation (the Pages fallback).
@MainActor
public protocol NativeEquationInserter: AnyObject {
    func insertNative(_ equation: Equation) async throws
}

extension PagesHost: NativeEquationInserter {
    public func insertNative(_ equation: Equation) async throws {
        var dialog = PagesEquationDialog()
        dialog.pasteboard = pasteboard // the one `insertNativeEquation` borrows
        try await insertNativeEquation(equation, dialog: dialog)
    }
}

/// File > Insert as Pages Equation (LaTeX), for one editor.
@MainActor
public enum NativeInsertFlow {
    /// Hides the editor (Pages needs the focus) and inserts. The equation stays in the
    /// editor until the insert is confirmed (#64): then the editor is cleared and closed, so
    /// the close commits no picture. If the insert fails, the editor comes back with the
    /// equation and the error is thrown.
    public static func run(_ editor: EditorWindowController, inserter: NativeEquationInserter) async throws {
        guard editor.equationView.completeTeXEntry() else { return } // the status bar says why (#499)
        let equation = editor.equationView.state.equation
        guard !equation.root.items.isEmpty else { AlertSound.play(); return }
        editor.hideForNativeInsert()
        do {
            // As a running commit: a Cmd+E now waits, its Cmd+C would go into Pages'
            // equation dialog (#243).
            try await editor.runAsCommit { try await inserter.insertNative(equation) }
        } catch {
            editor.showWindow(nil)
            throw error
        }
        editor.equationView.load(.init())
        editor.closeWithoutCommit()
    }
}
