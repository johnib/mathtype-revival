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
            case "Format": menu = StyleSizeMenus.formatMenu()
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
