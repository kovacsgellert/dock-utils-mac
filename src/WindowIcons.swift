import Cocoa
import ApplicationServices

/// The window number behind an AX window: a private but long-stable call
/// (window managers rely on it). Lets a window be followed while it's on
/// another Space, where AX doesn't list it.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Window icons: for the apps chosen in Settings → Window Icons, every
/// window but one gets a Dock icon of its own. The Dock only shows apps,
/// so each such icon is a tiny helper app (helper/main.swift) copied into
/// a bundle per app and slot, with the app's icon, and run while its
/// window is open. Being real Dock items, they get shortcut numbers,
/// badges and places on the Dock clones like any app. A click (on the
/// Dock, a clone or by number) brings that window forward.
///
/// The app's own icon stands for one window (the oldest, while it's
/// open); the others get icons, which the Dock puts after its kept apps.
/// Off (no timers, no helpers) while no app is chosen.
@MainActor
final class WindowIcons {
  static let shared = WindowIcons()

  // Shared with helper/main.swift.
  private static let notePrefix = "com.kovacsgellert.dock-utils.window-icon."
  private static let clickedNote = Notification.Name(notePrefix + "clicked")
  private static let closeNote = Notification.Name(notePrefix + "close")
  private static let quitByUserNote = Notification.Name(notePrefix + "quit-by-user")
  private static let readyNote = Notification.Name(notePrefix + "ready")
  private static let retireNote = Notification.Name(notePrefix + "retire")
  private static let titleNote = Notification.Name(notePrefix + "title")

  /// Windows being followed for one chosen app.
  private struct Tracked {
    var pid: pid_t
    var slots = WindowSlots()
    var elements: [CGWindowID: AXUIElement] = [:]
    var titles: [CGWindowID: String] = [:]
  }

  /// One wanted icon: which window it stands for.
  private struct Wanted {
    let appID: String
    let slot: Int
    let window: CGWindowID
  }

  private var config: [String] = []
  private var tracked: [String: Tracked] = [:]
  /// By helper bundle id.
  private var wanted: [String: Wanted] = [:]
  /// Helpers asked to launch, with when, so a slow launch isn't repeated.
  private var launching: [String: Date] = [:]
  /// The title each running helper was last given.
  private var sentTitles: [String: String] = [:]
  private var timer: Timer?
  private var started = false

  func start() {
    guard !started else { return }
    started = true
    let center = DistributedNotificationCenter.default()
    center.observeOnMain(Self.clickedNote) { [weak self] note in
      (note.object as? String).map { _ = self?.focus(helperID: $0) }
    }
    center.observeOnMain(Self.closeNote) { [weak self] note in
      (note.object as? String).map { self?.closeWindow(helperID: $0) }
    }
    center.observeOnMain(Self.quitByUserNote) { [weak self] note in
      (note.object as? String).map { self?.quitByUser(helperID: $0) }
    }
    center.observeOnMain(Self.readyNote) { [weak self] note in
      guard let self, let id = note.object as? String else { return }
      self.sentTitles[id] = nil
      self.reconcile()
    }
    NotificationCenter.default.observeOnMain(.appConfigChanged) { [weak self] _ in self?.configChanged() }
    NotificationCenter.default.observeOnMain(.accessibilityChanged) { [weak self] _ in self?.sync() }
    let ws = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
      ws.observeOnMain(name) { [weak self] note in
        // Not for the helpers' own comings and goings.
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard let self, let id = app?.bundleIdentifier, !id.hasPrefix(Self.helperPrefix) else { return }
        if self.config.contains(id) { self.sync() }
      }
    }
    // Helpers left over from a DockUtils that didn't get to clean up.
    for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier?.hasPrefix(Self.helperPrefix) == true {
      retire(app.bundleIdentifier!)
    }
    configChanged()
  }

  private func configChanged() {
    let fresh = AppConfig.shared.windowIconApps
    guard fresh != config || timer == nil else { return }
    config = fresh
    for id in tracked.keys where !config.contains(id) { tracked[id] = nil }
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

  /// Every helper quits: DockUtils is quitting.
  func retireAll() {
    for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier?.hasPrefix(Self.helperPrefix) == true {
      retire(app.bundleIdentifier!)
    }
  }

  // MARK: - Following windows

  /// Read the chosen apps' windows and start or stop helpers to match.
  func sync() {
    var want: [String: Wanted] = [:]
    if AXIsProcessTrusted() {
      let running = NSWorkspace.shared.runningApplications
      for appID in config {
        guard let app = running.first(where: { $0.bundleIdentifier == appID && !$0.isTerminated }) else {
          tracked[appID] = nil
          continue
        }
        var t = tracked[appID].flatMap { $0.pid == app.processIdentifier ? $0 : nil } ?? Tracked(pid: app.processIdentifier)
        follow(&t)
        tracked[appID] = t
        for (window, slot) in t.slots.assigned {
          want[Self.helperID(appID, slot)] = Wanted(appID: appID, slot: slot, window: window)
        }
      }
    } else {
      tracked.removeAll()
    }
    wanted = want
    reconcile()
  }

  /// Update an app's windows: those AX lists (the current Space), plus
  /// those already followed that still exist elsewhere (other Spaces,
  /// full screen), so icons don't come and go with the Space.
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
        if existing.contains(id), let el = t.elements[id], AX.value(el, kAXRoleAttribute) != nil {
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

  // MARK: - Helpers

  /// Start the wanted helpers that aren't running, retire the rest, and
  /// keep each one's Dock label on its window's title.
  private func reconcile() {
    let running = NSWorkspace.shared.runningApplications.filter {
      $0.bundleIdentifier?.hasPrefix(Self.helperPrefix) == true && !$0.isTerminated
    }
    let runningIDs = Set(running.compactMap(\.bundleIdentifier))
    for id in runningIDs where wanted[id] == nil {
      retire(id)
    }
    let now = Date()
    for (id, w) in wanted where !runningIDs.contains(id) {
      if let since = launching[id], now.timeIntervalSince(since) < 10 { continue }
      launching[id] = now
      sentTitles[id] = nil
      launch(id, w)
    }
    for app in running {
      guard let id = app.bundleIdentifier, let w = wanted[id] else { continue }
      launching[id] = nil
      let title = tracked[w.appID]?.titles[w.window] ?? ""
      guard !title.isEmpty, sentTitles[id] != title else { continue }
      sentTitles[id] = title
      DistributedNotificationCenter.default().postNotificationName(
        Self.titleNote, object: id, userInfo: ["title": title], deliverImmediately: true
      )
    }
  }

  private func retire(_ id: String) {
    launching[id] = nil
    sentTitles[id] = nil
    DistributedNotificationCenter.default().postNotificationName(Self.retireNote, object: id, userInfo: nil, deliverImmediately: true)
  }

  private func launch(_ id: String, _ w: Wanted) {
    guard let target = NSWorkspace.shared.urlForApplication(withBundleIdentifier: w.appID)
      ?? NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == w.appID })?.bundleURL
    else { return }
    let name = FileManager.default.displayName(atPath: target.path).replacingOccurrences(of: ".app", with: "")
    let label = "\(name) \(w.slot + 1)"
    let owner = ProcessInfo.processInfo.processIdentifier
    // Making a bundle the first time runs codesign: off the main thread.
    DispatchQueue.global(qos: .userInitiated).async {
      let bundle: URL
      do {
        bundle = try WindowIconBundle.make(id: id, label: label, target: target)
      } catch {
        NSLog("DockUtils: couldn't make the window icon \(id): \(error)")
        return
      }
      let config = NSWorkspace.OpenConfiguration()
      config.activates = false
      config.addsToRecentItems = false
      config.arguments = ["--owner-pid", "\(owner)"]
      NSWorkspace.shared.openApplication(at: bundle, configuration: config) { _, error in
        if let error { NSLog("DockUtils: couldn't start the window icon \(id): \(error)") }
        DispatchQueue.main.async { DockWatcher.shared.post() }
      }
    }
  }

  // MARK: - Clicks

  /// Every helper's bundle id starts with this. Per DockUtils bundle id,
  /// so the dev build and the installed app keep apart.
  static let helperPrefix = (Bundle.main.bundleIdentifier ?? "com.kovacsgellert.dock-utils.cli") + ".window-icon."

  /// A helper's bundle id: the app's bundle id (made safe) and the slot.
  static func helperID(_ appID: String, _ slot: Int) -> String {
    let safe = String(appID.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? $0 : "-" })
    return "\(helperPrefix)\(safe).\(slot)"
  }

  private func window(helperID id: String) -> (app: NSRunningApplication, window: AXUIElement, title: String)? {
    guard let w = wanted[id], let t = tracked[w.appID], let el = t.elements[w.window],
          let app = NSRunningApplication(processIdentifier: t.pid)
    else { return nil }
    return (app, el, t.titles[w.window] ?? "")
  }

  /// Bring forward the window a helper stands for. False when `helperID`
  /// isn't a window icon (or its window has gone).
  @discardableResult
  func focus(helperID id: String?) -> Bool {
    guard let id, id.hasPrefix(Self.helperPrefix) else { return false }
    guard let found = window(helperID: id) else { return true }
    if found.app.isHidden { found.app.unhide() }
    AppActivator.focusWindow(app: found.app, window: found.window)
    return true
  }

  private func closeWindow(helperID id: String) {
    guard let found = window(helperID: id) else { return }
    if let button = AX.value(found.window, kAXCloseButtonAttribute) {
      AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.sync() }
  }

  /// The user quit a window's icon: leave that window off the Dock until
  /// it closes.
  private func quitByUser(helperID id: String) {
    guard let w = wanted[id] else { return }
    tracked[w.appID]?.slots.suppress(w.window)
    sync()
  }

  /// A window icon's window title, for the clones' hover label: nil for
  /// anything else, or before the title is known.
  func title(for url: URL?) -> String? {
    guard let url, url.path.hasPrefix(WindowIconBundle.directory.path),
          let id = Bundle(url: url)?.bundleIdentifier,
          let title = window(helperID: id)?.title, !title.isEmpty
    else { return nil }
    return title
  }

  /// The right-click menu of a window icon on a Dock clone: the window,
  /// Close Window and Remove from Dock. Nil for anything else.
  func cloneMenu(for url: URL?) -> NSMenu? {
    guard let url, let id = Bundle(url: url)?.bundleIdentifier, id.hasPrefix(Self.helperPrefix) else { return nil }
    let menu = NSMenu()
    if let title = window(helperID: id)?.title {
      menu.addItem(ActionMenuItem(title.isEmpty ? "Window" : title) { [weak self] in self?.focus(helperID: id) })
      menu.addItem(.separator())
      menu.addItem(ActionMenuItem("Close Window") { [weak self] in self?.closeWindow(helperID: id) })
    }
    menu.addItem(ActionMenuItem("Remove from Dock") { [weak self] in self?.quitByUser(helperID: id) })
    return menu
  }
}

/// Which windows of one app get an icon, and in which slot. Pure, so
/// it's testable: fed the app's windows on every poll.
struct WindowSlots: Equatable {
  /// Windows in the order they were first seen.
  private(set) var windows: [CGWindowID] = []
  /// The window the app's own icon stands for.
  private(set) var primary: CGWindowID?
  /// Window → slot (1, 2, …) for those with an icon of their own.
  private(set) var assigned: [CGWindowID: Int] = [:]
  /// Windows whose icon the user removed, until they close.
  private(set) var suppressed: Set<CGWindowID> = []

  mutating func update(_ current: [CGWindowID]) {
    windows = windows.filter(current.contains) + current.filter { !windows.contains($0) }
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

/// Makes and reuses the helper app bundles: Application Support/<DockUtils
/// bundle id>/Window Icons/<helper id>/<label>.app (the Dock labels an
/// app it doesn't keep by its file name), holding a copy of the helper
/// binary, the app's icon and a label. Remade when DockUtils' helper
/// binary or the app's location changes.
enum WindowIconBundle {
  static let directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.kovacsgellert.dock-utils.cli")
    .appendingPathComponent("Window Icons")

  /// The helper binary shipped in DockUtils.app, or next to a dev build's.
  static var helperBinary: URL? {
    let name = "dock-utils-window-icon"
    let candidates = [
      Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(name)"),
      Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(name),
    ].compactMap { $0 }
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
  }

  enum Failure: Error { case noHelper, codesign(Int32) }

  static func make(id: String, label: String, target: URL) throws -> URL {
    guard let helper = helperBinary else { throw Failure.noHelper }
    let fm = FileManager.default
    let folder = directory.appendingPathComponent(id)
    let bundle = folder.appendingPathComponent("\(label.replacingOccurrences(of: "/", with: "-")).app")
    let attrs = try fm.attributesOfItem(atPath: helper.path)
    let stamp = "\(attrs[.size] ?? 0)-\((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)|\(target.path)|\(label)"
    let plistURL = bundle.appendingPathComponent("Contents/Info.plist")
    if let plist = NSDictionary(contentsOf: plistURL), plist["DockUtilsStamp"] as? String == stamp {
      return bundle
    }
    try? fm.removeItem(at: folder)
    // Bundles from before they had folders of their own.
    try? fm.removeItem(at: directory.appendingPathComponent("\(id).app"))
    let macOS = bundle.appendingPathComponent("Contents/MacOS")
    let resources = bundle.appendingPathComponent("Contents/Resources")
    try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
    try fm.createDirectory(at: resources, withIntermediateDirectories: true)
    try fm.copyItem(at: helper, to: macOS.appendingPathComponent("window-icon"))
    let icon = DispatchQueue.main.sync { NSWorkspace.shared.icon(forFile: target.path) }
    try writeICNS(icon, to: resources.appendingPathComponent("icon.icns"))
    let plist: NSDictionary = [
      "CFBundleExecutable": "window-icon",
      "CFBundleIdentifier": id,
      "CFBundleName": label,
      "CFBundleDisplayName": label,
      "CFBundlePackageType": "APPL",
      "CFBundleIconFile": "icon",
      "CFBundleInfoDictionaryVersion": "6.0",
      "CFBundleShortVersionString": "1.0",
      "CFBundleVersion": "1",
      "LSMinimumSystemVersion": "14.0",
      "NSHighResolutionCapable": true,
      "DockUtilsTargetPath": target.path,
      "DockUtilsStamp": stamp,
    ]
    try plist.write(to: plistURL)
    // A fresh ad-hoc seal over the new Info.plist and icon. Never
    // quarantined (made here, not downloaded), so Gatekeeper lets it run.
    let sign = Process()
    sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    sign.arguments = ["--force", "--sign", "-", bundle.path]
    sign.standardOutput = FileHandle.nullDevice
    sign.standardError = FileHandle.nullDevice
    try sign.run()
    sign.waitUntilExit()
    guard sign.terminationStatus == 0 else { throw Failure.codesign(sign.terminationStatus) }
    return bundle
  }

  /// An .icns with the sizes the Dock and Finder use.
  private static func writeICNS(_ image: NSImage, to url: URL) throws {
    let sizes = [16, 32, 64, 128, 256, 512, 1024]
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "com.apple.icns" as CFString, sizes.count, nil) else {
      throw CocoaError(.fileWriteUnknown)
    }
    for px in sizes {
      guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ) else { continue }
      rep.size = CGSize(width: px, height: px)
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
      image.draw(in: CGRect(x: 0, y: 0, width: px, height: px))
      NSGraphicsContext.restoreGraphicsState()
      if let cg = rep.cgImage { CGImageDestinationAddImage(dest, cg, nil) }
    }
    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
  }
}
