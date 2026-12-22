// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit

/// Builds the main menu that shows while the editor window is open.
@MainActor
public enum MainMenu {
    /// Top-level titles after the app menu, in order.
    /// Preferences sits between Size and Window, as in 6.x (reference section 4, #159).
    public static let titles = ["File", "Edit", "View", "Format", "Style", "Size", "Preferences", "Window", "Help"]

    public static let closeAndReturnTitle = "Close and Return"
    public static let updateTitle = "Update"

    public static func make(appName: String = AppInfo.name) -> NSMenu {
        let main = NSMenu(title: "Main")
        main.addItem(submenuItem(appMenu(appName: appName), title: appName))
        for title in titles {
            let menu: NSMenu
            switch title {
            case "File": menu = fileMenu()
            case "Edit": menu = editMenu()
            case "View": menu = viewMenu()
            case "Format": menu = formatMenu()
            case "Style": menu = StyleSizeMenus.styleMenu()
            case "Size": menu = StyleSizeMenus.sizeMenu()
            case "Preferences": menu = preferencesMenu()
            case "Window": menu = windowMenu()
            case "Help": menu = helpMenu(appName: appName)
            default: menu = NSMenu(title: title)
            }
            main.addItem(submenuItem(menu, title: title))
        }
        return main
    }

    private static func submenuItem(_ menu: NSMenu, title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menu.title = title
        item.submenu = menu
        return item
    }

    private static func appMenu(appName: String) -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: "About \(appName)",
                  action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = m.addItem(withTitle: "Hide Others",
                               action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        m.addItem(.separator())
        m.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return m
    }

    private static func fileMenu() -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: closeAndReturnTitle, action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        m.addItem(withTitle: updateTitle, action: #selector(EditorWindowController.updateHost(_:)), keyEquivalent: "s")
        return m
    }

    /// View > Zoom: the zoom levels with Cmd+1/2/4/8, and Other… (25%-800%)
    /// (docs/reference/mathtype6-mac-ui.md sections 1 and 4, #84). The item tag is the percent.
    public static let zoomTitle = "Zoom"
    public static let zoomLevels: [(percent: Int, key: String)] = [(100, "1"), (200, "2"), (400, "4"), (800, "8")]
    public static let otherZoomTitle = "Other…"

    private static func viewMenu() -> NSMenu {
        let m = NSMenu()
        let zoom = NSMenu()
        for (percent, key) in zoomLevels {
            zoom.addItem(withTitle: "\(percent)%", action: #selector(EditorWindowController.setZoomFromMenu(_:)),
                         keyEquivalent: key).tag = percent
        }
        zoom.addItem(withTitle: otherZoomTitle, action: #selector(EditorWindowController.otherZoom(_:)), keyEquivalent: "")
        m.addItem(submenuItem(zoom, title: zoomTitle))
        // Show All (Shift+Cmd+Y) and Show Nesting (Shift+Cmd+N), after Zoom (MN7, #220).
        let all = m.addItem(withTitle: showAllTitle, action: #selector(EditorWindowController.toggleShowAll(_:)),
                            keyEquivalent: "y")
        all.keyEquivalentModifierMask = [.command, .shift]
        let nesting = m.addItem(withTitle: showNestingTitle, action: #selector(EditorWindowController.toggleShowNesting(_:)),
                                keyEquivalent: "n")
        nesting.keyEquivalentModifierMask = [.command, .shift]
        // The toolbar parts, the whole toolbar and the ruler, with Cmd+Option keys (#159).
        m.addItem(.separator())
        for (i, part) in ToolbarPart.allCases.enumerated() {
            let item = m.addItem(withTitle: part.title, action: #selector(EditorWindowController.toggleToolbarPart(_:)),
                                 keyEquivalent: part.key)
            item.keyEquivalentModifierMask = [.command, .option]
            item.tag = i
        }
        let toolbar = m.addItem(withTitle: toolbarTitle, action: #selector(EditorWindowController.toggleToolbar(_:)),
                                keyEquivalent: "b")
        toolbar.keyEquivalentModifierMask = [.command, .option]
        let ruler = m.addItem(withTitle: rulerTitle, action: #selector(EditorWindowController.toggleRuler(_:)),
                              keyEquivalent: "r")
        ruler.keyEquivalentModifierMask = [.command, .option]
        return m
    }

    public static let showAllTitle = "Show All"
    public static let showNestingTitle = "Show Nesting"
    public static let toolbarTitle = "Toolbar"
    public static let rulerTitle = "Ruler"

    /// Preferences > Equation Preferences, in the 6.x / 7.x order (MN7).
    public static let equationPreferencesTitle = "Equation Preferences"
    public static let equationPreferencesItems: [(String, Selector)] = [
        ("Load from Default Settings…", #selector(EditorWindowController.loadFactoryPreferences(_:))),
        ("Load from Preferences for New Equations", #selector(EditorWindowController.loadPreferencesForNewEquations(_:))),
        ("Load from File…", #selector(EditorWindowController.loadPreferencesFromFile(_:))),
        ("Save to Preferences for New Equations", #selector(EditorWindowController.savePreferencesForNewEquations(_:))),
        ("Save to File…", #selector(EditorWindowController.savePreferencesToFile(_:))),
    ]

    /// The Preferences dialogs this app has (#222), in the 6.x menu order. Web and GIF, Customize
    /// Keyboard and Object Editing are not here (see #222).
    public static let preferencesItems: [(String, Selector)] = [
        ("Cut and Copy Preferences…", #selector(EditorWindowController.cutCopyPreferences(_:))),
        ("Functions Recognized…", #selector(EditorWindowController.functionsRecognized(_:))),
        ("Workspace Preferences…", #selector(EditorWindowController.workspacePreferences(_:))),
        ("Customize Keyboard…", #selector(EditorWindowController.customizeKeyboard(_:))),
    ]

    /// The Preferences menu's delegate (a menu does not keep its delegate).
    static let recentPreferences = RecentPreferencesMenu(settings: .shared)

    private static func preferencesMenu() -> NSMenu {
        let m = NSMenu()
        for (title, action) in preferencesItems { m.addItem(withTitle: title, action: action, keyEquivalent: "") }
        let prefs = NSMenu()
        for (title, action) in equationPreferencesItems { prefs.addItem(withTitle: title, action: action, keyEquivalent: "") }
        m.addItem(submenuItem(prefs, title: equationPreferencesTitle))
        // Telemetry consent (#316): answered by the app delegate.
        m.addItem(.separator())
        m.addItem(withTitle: PrivacyLinks.privacyTitle, action: #selector(PrivacyMenuTarget.showPrivacySettings(_:)), keyEquivalent: "")
        // Up to 4 recent preference files, filled when the menu opens (#234).
        m.delegate = recentPreferences
        return m
    }

    static let undoTitle = "Undo"
    static let redoTitle = "Redo"

    private static func editMenu() -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: undoTitle, action: Selector(("undo:")), keyEquivalent: "z")
        // Redo is Cmd+Y, as in MathType 6 (docs/reference/mathtype6-mac-ui.md, Edit menu, #423);
        // Shift+Cmd+Z, the Mac's usual Redo key, stays as a hidden second item.
        m.addItem(withTitle: redoTitle, action: Selector(("redo:")), keyEquivalent: "y")
        let redoMac = m.addItem(withTitle: redoTitle, action: Selector(("redo:")), keyEquivalent: "z")
        redoMac.keyEquivalentModifierMask = [.command, .shift]
        redoMac.isHidden = true
        redoMac.allowsKeyEquivalentWhenHidden = true
        m.addItem(.separator())
        m.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        m.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        m.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        m.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        CopyAsText.addItems(to: m)
        return m
    }

    /// Format: the alignment items and the Matrix submenu (docs/reference/mathtype6-mac-ui.md
    /// section 4). Two-key shortcuts (^M,A…) are in the key table; the menu names them in the title.
    private static func formatMenu() -> NSMenu {
        let m = NSMenu()
        let left = m.addItem(withTitle: "Align Left", action: #selector(EquationView.alignLeft(_:)), keyEquivalent: "l")
        left.keyEquivalentModifierMask = [.command, .shift]
        let center = m.addItem(withTitle: "Align Center", action: #selector(EquationView.alignCenter(_:)), keyEquivalent: "j")
        center.keyEquivalentModifierMask = [.command, .shift]
        let right = m.addItem(withTitle: "Align Right", action: #selector(EquationView.alignRight(_:)), keyEquivalent: "r")
        right.keyEquivalentModifierMask = [.command, .shift]
        // Align At = / . and Top / Center / Bottom (#164); no default keys in the 6.x picture.
        m.addItem(withTitle: "Align At =", action: #selector(EquationView.alignAtEquals(_:)), keyEquivalent: "")
        m.addItem(withTitle: "Align At .", action: #selector(EquationView.alignAtDecimal(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Align At Top", action: #selector(EquationView.alignAtTop(_:)), keyEquivalent: "")
        m.addItem(withTitle: "Align At Center", action: #selector(EquationView.alignAtCenter(_:)), keyEquivalent: "")
        m.addItem(withTitle: "Align At Bottom", action: #selector(EquationView.alignAtBottom(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(submenuItem(ColorMenu.menu(), title: ColorMenu.title))
        m.addItem(withTitle: lineSpacingTitle, action: #selector(EquationView.lineSpacing(_:)), keyEquivalent: "")
        let matrix = NSMenu(title: "Matrix")
        for (title, action) in matrixItems { matrix.addItem(withTitle: title, action: action, keyEquivalent: "") }
        matrix.insertItem(.separator(), at: 4)
        matrix.insertItem(.separator(), at: 7)
        m.addItem(submenuItem(matrix, title: "Matrix"))
        // Fence Alignment…, Inline Equation, Reset Nudge (6.x Format menu, DM picture; #219).
        m.addItem(withTitle: fenceAlignmentTitle, action: #selector(EquationView.fenceAlignment(_:)), keyEquivalent: "")
        m.addItem(withTitle: inlineEquationTitle, action: #selector(EquationView.toggleInlineEquation(_:)), keyEquivalent: "")
        m.addItem(withTitle: resetNudgeTitle, action: #selector(EquationView.resetNudge(_:)), keyEquivalent: "")
        // Define Spacing… comes last (M3).
        m.addItem(.separator())
        let tail = StyleSizeMenus.formatMenu()
        for item in tail.items {
            tail.removeItem(item)
            m.addItem(item)
        }
        return m
    }

    public static let lineSpacingTitle = "Line Spacing…"
    public static let fenceAlignmentTitle = "Fence Alignment…"
    public static let inlineEquationTitle = "Inline Equation"
    public static let resetNudgeTitle = "Reset Nudge"

    /// Format > Matrix items, in menu order, with the MathType shortcut text.
    public static let matrixItems: [(String, Selector)] = [
        ("Add Row Above    ^M,A", #selector(EquationView.addRowAbove(_:))),
        ("Add Row Below    ^M,B", #selector(EquationView.addRowBelow(_:))),
        ("Add Column To Left    ^M,L", #selector(EquationView.addColumnLeft(_:))),
        ("Add Column To Right    ^M,R", #selector(EquationView.addColumnRight(_:))),
        ("Delete Row    ^M,D", #selector(EquationView.deleteRow(_:))),
        ("Delete Column    ^M,^D", #selector(EquationView.deleteColumn(_:))),
        ("Change Matrix…    ^M,C", #selector(EquationView.changeMatrix(_:))),
    ]

    private static func windowMenu() -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        m.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        return m
    }

    /// Help (#282, #328): the user guide, the bug form, Copy Diagnostics. The app sets the
    /// target (`SupportActions`).
    private static func helpMenu(appName: String) -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: "\(appName) Help", action: #selector(SupportActions.openHelp(_:)), keyEquivalent: "")
        m.addItem(withTitle: SupportActions.reportBugTitle, action: #selector(SupportActions.reportBugFromMenu(_:)),
                  keyEquivalent: "")
        m.addItem(withTitle: SupportActions.copyDiagnosticsTitle,
                  action: #selector(SupportActions.copyDiagnosticsFromMenu(_:)), keyEquivalent: "")
        return m
    }
}
