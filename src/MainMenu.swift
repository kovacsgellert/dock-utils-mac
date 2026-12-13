import Cocoa

/// The app's main menu. DockUtils is a menu-bar app, so macOS never shows
/// it, but its key equivalents still work while Settings is open: ⌘W,
/// ⌘Q, ⌘, and the editing shortcuts in text fields, as in any Mac app.
@MainActor
enum MainMenu {
  static func make() -> NSMenu {
    let main = NSMenu()

    let app = NSMenu(title: "DockUtils")
    app.addItem(withTitle: "About DockUtils", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
    app.addItem(.separator())
    let settings = app.addItem(withTitle: "Settings…", action: #selector(SettingsWindowController.showFromMenu(_:)), keyEquivalent: ",")
    settings.target = SettingsWindowController.shared
    app.addItem(.separator())
    app.addItem(withTitle: "Quit DockUtils", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    main.addItem(submenu: app)

    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(.separator())
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    main.addItem(submenu: edit)

    let window = NSMenu(title: "Window")
    window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    main.addItem(submenu: window)
    NSApp.windowsMenu = window
    return main
  }
}

private extension NSMenu {
  func addItem(submenu: NSMenu) {
    let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
    item.submenu = submenu
    addItem(item)
  }
}
