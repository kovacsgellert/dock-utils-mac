import Cocoa

// A window icon: a tiny app that stands in for one window of another app
// on the Dock. DockUtils copies this binary into a bundle of its own per
// app and slot (see src/WindowIcons.swift), with the app's icon, and
// launches it while that window is open. The Dock shows it like any
// running app, so it gets a Dock icon, a shortcut number and a place on
// the Dock clones. All it does itself is tell DockUtils when it's clicked;
// DockUtils brings the window forward.
//
// The names below are shared with src/WindowIcons.swift.

let notePrefix = "com.kovacsgellert.dock-utils.window-icon."
/// Helper → DockUtils, object: the helper's bundle id.
let clickedNote = Notification.Name(notePrefix + "clicked")
let closeNote = Notification.Name(notePrefix + "close")
let quitByUserNote = Notification.Name(notePrefix + "quit-by-user")
/// Ready to be told its window's title.
let readyNote = Notification.Name(notePrefix + "ready")
/// DockUtils → helper, object: the helper's bundle id.
let retireNote = Notification.Name(notePrefix + "retire")
let titleNote = Notification.Name(notePrefix + "title")

final class Helper: NSObject, NSApplicationDelegate {
  let id = Bundle.main.bundleIdentifier ?? ""
  let ownerPID: pid_t
  let center = DistributedNotificationCenter.default()
  var retiring = false
  var title: String?
  var ownerWatch: DispatchSourceProcess?

  init(ownerPID: pid_t) {
    self.ownerPID = ownerPID
  }

  func applicationDidFinishLaunching(_: Notification) {
    // The bundle carries the app's icon; set it again in case the Dock
    // still has an older one cached for this path.
    if let path = Bundle.main.object(forInfoDictionaryKey: "DockUtilsTargetPath") as? String {
      NSApp.applicationIconImage = NSWorkspace.shared.icon(forFile: path)
    }
    center.addObserver(forName: retireNote, object: id, queue: .main) { [weak self] _ in
      self?.retiring = true
      NSApp.terminate(nil)
    }
    center.addObserver(forName: titleNote, object: id, queue: .main) { [weak self] note in
      // Shown at the top of the Dock menu. (The Dock's own label is the
      // bundle's file name, read once at launch: "Code 2".)
      self?.title = note.userInfo?["title"] as? String
    }
    // Leave with DockUtils, however it goes (quit, crash, Ctrl+C).
    if ownerPID <= 0 || kill(ownerPID, 0) != 0 { retiring = true; NSApp.terminate(nil); return }
    let exit = DispatchSource.makeProcessSource(identifier: ownerPID, eventMask: .exit, queue: .main)
    exit.setEventHandler { [weak self] in self?.retiring = true; NSApp.terminate(nil) }
    exit.resume()
    ownerWatch = exit
    // Only now listening: ask for the title (one sent earlier is lost).
    center.postNotificationName(readyNote, object: id, userInfo: nil, deliverImmediately: true)
  }

  func applicationDidBecomeActive(_: Notification) { clicked() }

  func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
    clicked()
    return false
  }

  func clicked() {
    center.postNotificationName(clickedNote, object: id, userInfo: nil, deliverImmediately: true)
  }

  func applicationDockMenu(_: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    if let title {
      let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      header.isEnabled = false
      menu.addItem(header)
    }
    menu.addItem(NSMenuItem(title: "Close Window", action: #selector(closeWindow), keyEquivalent: ""))
    return menu
  }

  @objc func closeWindow() {
    center.postNotificationName(closeNote, object: id, userInfo: nil, deliverImmediately: true)
  }

  func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
    // Quit from the Dock: DockUtils stops showing this window on the Dock
    // (until it's closed) rather than bringing the icon straight back.
    if !retiring {
      center.postNotificationName(quitByUserNote, object: id, userInfo: nil, deliverImmediately: true)
    }
    return .terminateNow
  }
}

var ownerPID: pid_t = 0
if let i = CommandLine.arguments.firstIndex(of: "--owner-pid"), i + 1 < CommandLine.arguments.count {
  ownerPID = pid_t(CommandLine.arguments[i + 1]) ?? 0
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let helper = Helper(ownerPID: ownerPID)
app.delegate = helper
app.run()
