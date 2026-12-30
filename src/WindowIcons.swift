import Cocoa
import ApplicationServices

/// The window number behind an AX window: a private but long-stable call
/// (window managers rely on it). Lets a window be followed while it's on
/// another Space, where AX doesn't list it.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> Int32

/// The Spaces windows are on: private too, and as widely relied on.
@_silgen_name("CGSCopySpacesForWindows")
private func CGSCopySpacesForWindows(_ connection: Int32, _ mask: Int32, _ windows: CFArray) -> CFArray?

/// Window icons: on the Dock clones, every window but one of the apps
/// chosen in Settings → Icons & Widgets gets an icon of its own, right after
/// the app's icon. The app's icon stands for one window (the oldest,
/// while it's open). They're items of the clones only (see
/// `withWindowIcons`), numbered for the shortcuts in that order; the real
/// Dock doesn't show them. A click (on a clone or by number) brings that
/// window forward.
///
/// Off (no polling) while Dock clones are off or no app is chosen.
@MainActor
final class WindowIcons {
  static let shared = WindowIcons()

  /// Windows being followed for one chosen app.
  private struct Tracked {
    var pid: pid_t
    /// Matched against the Dock's item for the app.
    var bundlePath: String?
    var slots = WindowSlots()
    var elements: [CGWindowID: AXUIElement] = [:]
    var titles: [CGWindowID: String] = [:]
  }

  private var config: [String] = []
  private var tracked: [String: Tracked] = [:]
  /// What the icons were as of the last sync, to tell DockModel of changes.
  private var lastKey: [String] = []
  private var timer: Timer?
  private var started = false

  /// The icons only show on the clones.
  private var wantedApps: [String] {
    AppConfig.shared.dockClones ? AppConfig.shared.windowIconApps : []
  }

  func start() {
    guard !started else { return }
    started = true
    Self.removeHelperApps()
    NotificationCenter.default.observeOnMain(.appConfigChanged) { [weak self] _ in self?.configChanged() }
    NotificationCenter.default.observeOnMain(.accessibilityChanged) { [weak self] _ in self?.sync() }
    let ws = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
      ws.observeOnMain(name) { [weak self] note in
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard let self, let id = app?.bundleIdentifier, self.config.contains(id) else { return }
        self.sync()
      }
    }
    configChanged()
  }

  private func configChanged() {
    let fresh = wantedApps
    guard fresh != config || (timer == nil) != fresh.isEmpty else { return }
    config = fresh
    tracked = tracked.filter { config.contains($0.key) }
    if config.isEmpty {
      timer?.invalidate()
      timer = nil
    } else if timer == nil {
      // New windows, closed windows and title changes send DockUtils no
      // event it already listens for: a quick poll, only while needed.
      timer = Timer.onMain(every: 0.75) { [weak self] _ in self?.sync() }
    }
    sync()
  }

  // MARK: - Following windows

  /// Read the chosen apps' windows; the clones update if their icons changed.
  func sync() {
    if AXIsProcessTrusted() {
      let running = NSWorkspace.shared.runningApplications
      for appID in config {
        guard let app = running.first(where: { $0.bundleIdentifier == appID && !$0.isTerminated }) else {
          tracked[appID] = nil
          continue
        }
        var t = tracked[appID].flatMap { $0.pid == app.processIdentifier ? $0 : nil }
          ?? Tracked(pid: app.processIdentifier, bundlePath: app.bundleURL?.path)
        follow(&t)
        tracked[appID] = t
      }
    } else {
      tracked.removeAll()
    }
    let key = tracked.sorted { $0.key < $1.key }.flatMap { appID, t in
      t.slots.assigned.sorted { $0.value < $1.value }.map { "\(appID)|\($0.key)|\($0.value)|\(t.titles[$0.key] ?? "")" }
    }
    guard key != lastKey else { return }
    lastKey = key
    DockModel.shared.refresh()
  }

  /// Update an app's windows: those AX lists (the current Space), plus
  /// those already followed that still exist elsewhere (other Spaces,
  /// full screen), so icons don't come and go with the Space. A window's
  /// tabs count as one window: each is a window of its own to macOS, but
  /// AX only lists the selected one.
  private func follow(_ t: inout Tracked) {
    var current: [CGWindowID] = []
    for window in AX.windows(pid: t.pid) {
      guard let v = AX.values(window, [kAXSubroleAttribute, kAXTitleAttribute]),
            v[0] as? String == kAXStandardWindowSubrole
      else { continue }
      var id: CGWindowID = 0
      guard _AXUIElementGetWindow(window, &id) == .success, id != 0 else { continue }
      current.append(id)
      t.elements[id] = window
      if let title = v[1] as? String { t.titles[id] = title }
    }
    let missing = t.slots.windows.filter { !current.contains($0) }
    if !missing.isEmpty {
      let existing = Self.windowNumbers(pid: t.pid)
      for id in missing {
        // Closed windows' elements stop answering; windows elsewhere
        // still do, and still have a window number.
        if existing.contains(id), !Self.isBackgroundTab(id),
           let el = t.elements[id], AX.value(el, kAXRoleAttribute) != nil {
          current.append(id)
        }
      }
    }
    t.slots.update(current)
    t.elements = t.elements.filter { current.contains($0.key) }
    t.titles = t.titles.filter { current.contains($0.key) }
  }

  /// The app's windows on any Space.
  private static func windowNumbers(pid: pid_t) -> Set<CGWindowID> {
    let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    return Set(list.compactMap { info in
      guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
            (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
      else { return nil }
      return (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
    })
  }

  /// A tab behind its window's selected one is on no Space at all, unlike
  /// windows on other Spaces, minimized ones and those of hidden apps.
  private static func isBackgroundTab(_ window: CGWindowID) -> Bool {
    let allSpaces: Int32 = 7
    guard let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), allSpaces, [window] as CFArray) else { return false }
    return CFArrayGetCount(spaces) == 0
  }

  // MARK: - Items

  /// The Dock's items with the chosen apps' window icons on the clones.
  func withWindowIcons(_ snapshot: DockSnapshot) -> DockSnapshot {
    guard !tracked.isEmpty else { return snapshot }
    var icons: [String: [WindowIcon]] = [:]
    for t in tracked.values {
      guard let path = t.bundlePath else { continue }
      icons[path] = t.slots.assigned.sorted { $0.value < $1.value }.map { window, slot in
        WindowIcon(window: window, slot: slot, title: t.titles[window])
      }
    }
    return Self.inserting(icons, into: snapshot)
  }

  struct WindowIcon: Equatable {
    let window: CGWindowID
    let slot: Int
    let title: String?
  }

  /// `snapshot` with window icons (by app bundle path, in order) right
  /// after their app's icon, labeled by window title ("Visual Studio
  /// Code 2" until it has one). No unread badge: that stays on the app's
  /// icon.
  nonisolated static func inserting(_ icons: [String: [WindowIcon]], into snapshot: DockSnapshot) -> DockSnapshot {
    var out = snapshot
    out.items = []
    var done: Set<String> = []
    for item in snapshot.items {
      out.items.append(item)
      guard item.kind == .app, item.window == nil, let path = item.url?.path,
            let windows = icons[path], done.insert(path).inserted
      else { continue }
      for icon in windows {
        let title = icon.title.flatMap { $0.isEmpty ? nil : $0 } ?? "\(item.title) \(icon.slot + 1)"
        out.items.append(DockItem(
          kind: .app, title: title, url: item.url, isRunning: true, badge: nil,
          frame: .zero, element: nil, window: icon.window
        ))
      }
    }
    return out
  }

  // MARK: - Actions

  private func find(_ window: CGWindowID) -> (app: NSRunningApplication, element: AXUIElement, title: String, appID: String)? {
    for (appID, t) in tracked {
      guard let el = t.elements[window], let app = NSRunningApplication(processIdentifier: t.pid) else { continue }
      return (app, el, t.titles[window] ?? "", appID)
    }
    return nil
  }

  /// Bring a window icon's window forward.
  @discardableResult
  func focus(window: CGWindowID) -> Bool {
    guard let found = find(window) else { return false }
    if found.app.isHidden { found.app.unhide() }
    AppActivator.focusWindow(app: found.app, window: found.element)
    return true
  }

  /// Bring forward the window an app's own icon stands for. False for
  /// apps without window icons or with a single window: those activate
  /// the usual way, which leaves the choice of window to the app.
  func focusPrimary(ofAppAt url: URL?) -> Bool {
    guard let path = url?.path, let t = tracked.values.first(where: { $0.bundlePath == path }),
          t.slots.windows.count > 1, let window = t.slots.primary,
          // Closed since the last sync.
          let el = t.elements[window], AX.value(el, kAXRoleAttribute) != nil
    else { return false }
    return focus(window: window)
  }

  private func close(window: CGWindowID) {
    guard let found = find(window) else { return }
    if let button = AX.value(found.element, kAXCloseButtonAttribute) {
      AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.sync() }
  }

  /// Leave a window off the clones until it closes.
  private func remove(window: CGWindowID) {
    guard let appID = find(window)?.appID else { return }
    tracked[appID]?.slots.suppress(window)
    sync()
  }

  /// A window icon's right-click menu: the window, Close Window and
  /// Remove from Dock. Nil for any other item.
  func cloneMenu(for item: DockItem) -> NSMenu? {
    guard let window = item.window else { return nil }
    let menu = NSMenu()
    if let found = find(window) {
      menu.addItem(ActionMenuItem(found.title.isEmpty ? "Window" : found.title) { [weak self] in self?.focus(window: window) })
      menu.addItem(.separator())
      menu.addItem(ActionMenuItem("Close Window") { [weak self] in self?.close(window: window) })
    }
    menu.addItem(ActionMenuItem("Remove from Dock") { [weak self] in self?.remove(window: window) })
    return menu
  }

  // MARK: - Before 2.5.0

  /// Window icons used to be helper apps on the real Dock. Any still
  /// running quit with the DockUtils that started them; their bundles
  /// are left in Application Support: delete them.
  private static func removeHelperApps() {
    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.kovacsgellert.dock-utils.cli")
      .appendingPathComponent("Window Icons")
    guard FileManager.default.fileExists(atPath: folder.path) else { return }
    DispatchQueue.global(qos: .utility).async { try? FileManager.default.removeItem(at: folder) }
  }
}

/// Which windows of one app get an icon, and in which slot. Pure, so
/// it's testable: fed the app's windows on every poll.
struct WindowSlots: Equatable {
  /// Oldest first: in the order they were first seen, those seen at once
  /// by window number (macOS counts up; AX lists them front to back).
  private(set) var windows: [CGWindowID] = []
  /// The window the app's own icon stands for.
  private(set) var primary: CGWindowID?
  /// Window → slot (1, 2, …) for those with an icon of their own.
  private(set) var assigned: [CGWindowID: Int] = [:]
  /// Windows whose icon the user removed, until they close.
  private(set) var suppressed: Set<CGWindowID> = []

  mutating func update(_ current: [CGWindowID]) {
    windows = windows.filter(current.contains) + current.filter { !windows.contains($0) }.sorted()
    suppressed = suppressed.filter(current.contains)
    assigned = assigned.filter { current.contains($0.key) && !suppressed.contains($0.key) }
    let eligible = windows.filter { !suppressed.contains($0) }
    guard !eligible.isEmpty else { primary = nil; assigned = [:]; return }
    // The app's icon keeps its window while that's open. When it closes,
    // the oldest window without an icon takes over, else the oldest
    // window gives up its icon (one icon goes away either way).
    if primary.map({ !eligible.contains($0) }) ?? true {
      primary = eligible.first { assigned[$0] == nil } ?? eligible.first
    }
    assigned[primary!] = nil
    for window in eligible where window != primary && assigned[window] == nil {
      let taken = Set(assigned.values)
      assigned[window] = (1...).first { !taken.contains($0) }
    }
  }

  mutating func suppress(_ window: CGWindowID) {
    guard windows.contains(window) else { return }
    suppressed.insert(window)
    assigned[window] = nil
  }
}
