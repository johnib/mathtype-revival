import Foundation

/// What the alert for a failed commit says, and what it offers (the app shows it).
public struct CommitAlert: Equatable, Sendable {
    public var message: String
    public var info: String
    /// Buttons, the default first.
    public var buttons: [String]
    /// The first button brings Pages to the front: its dialog can be behind the editor (#190).
    public var firstButtonShowsPages: Bool

    public static let showPagesDialogTitle = "Show the Dialog in Pages"

    public static func make(for error: Error, editorOpen: Bool) -> CommitAlert {
        var a = CommitAlert(message: "The equation could not be put into the document.",
                            info: String(describing: error), buttons: ["OK"], firstButtonShowsPages: false)
        if case PagesBridgeError.insertedButNotFinished = error {
            a.message = "The equation is in the document, but not finished."
        }
        if case PagesBridgeError.pagesShowsDialog = error {
            // Pages' sheet sits on its document window, often right behind the editor.
            a.info += "\n\nThe dialog is on the Pages document window, maybe behind this editor. "
                + "\(showPagesDialogTitle) puts the editor aside, with the equation; press Cmd+E in Pages to come back to it."
            a.buttons = [showPagesDialogTitle, "OK"]
            a.firstButtonShowsPages = true
        }
        if editorOpen {
            if case PagesBridgeError.insertedButNotFinished = error {
                a.info += "\n\nThe equation is still in the editor. Close it again to replace it."
            } else {
                a.info += "\n\nThe equation is still in the editor. Close it again to put it in."
            }
        }
        return a
    }
}
