import AppKit
import Foundation
import Testing
@testable import EditorUI

// #382: in a dialog (an NSAlert run modally), one Cmd+Z undid every edit since the dialog
// opened. The window's undo manager closes its group at the end of each event only in its
// run loop modes, [.default] by default; a modal session runs in .modalPanel, so the group
// never closed and every edit went into it.

/// The undo target (the undo manager does not keep it), and what was undone.
@MainActor
final class UndoLog: NSObject {
    var undone: [String] = []

    /// Two edits, each followed by one pass of the run loop in the modal mode (one event each).
    func twoEditsInAModalSession(_ um: UndoManager) {
        for edit in ["type", "paste"] {
            um.registerUndo(withTarget: self) { $0.undone.append("undo \(edit)") }
            RunLoop.current.run(mode: .modalPanel, before: Date().addingTimeInterval(0.05))
        }
    }
}

@MainActor
@Test(.noVisibleWindows) func oneUndoInADialogUndoesOnlyTheLastEdit() throws {
    let alert = AppAlert.make()
    let um = try #require(alert.window.undoManager)
    #expect(um.runLoopModes.contains(.modalPanel))
    let log = UndoLog()
    log.twoEditsInAModalSession(um)
    um.undo()
    #expect(log.undone == ["undo paste"])
    um.undo()
    #expect(log.undone == ["undo paste", "undo type"])
    #expect(um.canUndo == false)
}
