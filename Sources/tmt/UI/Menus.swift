import AppKit

/// Every key without a menu item goes to the terminal.
enum Menus {
    /// The Window menu lists the tabs below this line; MainWindow keeps that list.
    static let aboveTabs = NSMenuItem.separator()

    static func main() -> NSMenu {
        let bar = NSMenu()
        add("tmt", to: bar, [
            item("About tmt", #selector(AppDelegate.showAbout)), .separator(),
            item("Settings…", #selector(AppDelegate.showSettings), ","),
            item("Keep Mac Awake", #selector(AppDelegate.toggleAwake)), .separator(),
            item("Hide tmt", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))), .separator(),
            item("Quit tmt", #selector(NSApplication.terminate(_:)), "q"),
        ])
        // Cut and Select All do nothing in the terminal; they are here for the text fields.
        add("Edit", to: bar, [
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(TerminalView.copy(_:)), "c"),
            item("Paste", #selector(TerminalView.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        NSApp.windowsMenu = add("Window", to: bar, [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]), .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"), .separator(),
            item("Arrange Tabs", #selector(AppDelegate.toggleOrder)), orders(), aboveTabs,
        ])
        return bar
    }

    private static func orders() -> NSMenuItem {
        let menu = orderMenu(), item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    /// The orders to choose from, in the Window menu and on a right click on the title bar's switch.
    /// Choosing one turns it on.
    static func orderMenu() -> NSMenu {
        let menu = NSMenu(title: "Arrange Tabs By")
        for order in Order.allCases where order != .flat {
            let item = item(order.title, #selector(AppDelegate.chooseOrder(_:)))
            item.representedObject = order
            menu.addItem(item)
        }
        return menu
    }

    private static func item(_ title: String, _ action: Selector, _ key: String = "",
                             _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    @discardableResult
    private static func add(_ title: String, to bar: NSMenu, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
        return menu
    }
}
