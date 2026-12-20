import AppKit

/// Builds the main menu that shows while the editor window is open.
@MainActor
public enum MainMenu {
    /// Top-level titles after the app menu, in order.
    public static let titles = ["File", "Edit", "View", "Format", "Style", "Size", "Window", "Help"]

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
        return m
    }

    private static func editMenu() -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = m.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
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
        m.addItem(.separator())
        let matrix = NSMenu(title: "Matrix")
        for (title, action) in matrixItems { matrix.addItem(withTitle: title, action: action, keyEquivalent: "") }
        matrix.insertItem(.separator(), at: 4)
        matrix.insertItem(.separator(), at: 7)
        m.addItem(submenuItem(matrix, title: "Matrix"))
        // Define Spacing… comes last (M3).
        m.addItem(.separator())
        let tail = StyleSizeMenus.formatMenu()
        for item in tail.items {
            tail.removeItem(item)
            m.addItem(item)
        }
        return m
    }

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

    private static func helpMenu(appName: String) -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: "\(appName) Help", action: nil, keyEquivalent: "")
        return m
    }
}
