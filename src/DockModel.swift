import Cocoa

extension Notification.Name {
  /// DockModel read the Dock again, or stopped reading it. The snapshot
  /// may or may not have changed: listeners compare.
  static let dockSnapshotUpdated = Notification.Name("dock-utils.dockSnapshotUpdated")
}

/// The Dock as last read, shared by the features that mirror it (Dock
/// clones, always-visible badges), so it's read once per change or poll
/// instead of once per feature. Idle while neither is on; the Option-hold
/// badges read the Dock fresh instead.
@MainActor
final class DockModel {
  static let shared = DockModel()

  private(set) var snapshot: DockSnapshot?

  private var isNeeded: Bool {
    AppConfig.shared.dockClones || AppConfig.shared.badgesAlwaysVisible
  }

  func start() {
    // Items, running state, order and Dock settings arrive as .dockChanged
    // (see DockWatcher).
    NotificationCenter.default.observeOnMain(.dockChanged) { [weak self] _ in self?.refresh() }
    NotificationCenter.default.observeOnMain(.appConfigChanged) { [weak self] _ in self?.refresh() }
    // Badge (unread count) changes and the real Dock moving to another
    // display send no event at all: a slow poll catches those.
    Timer.onMain(every: 1.0) { [weak self] _ in self?.refresh() }
    refresh()
  }

  func refresh() {
    guard isNeeded || snapshot != nil else { return }
    snapshot = isNeeded ? Self.read() : nil
    NotificationCenter.default.post(name: .dockSnapshotUpdated, object: nil)
  }

  /// The Dock read now, as the clones show it: with their window icons,
  /// their own choice after the separator (folders, widgets, Trash) and,
  /// while they replace the Dock, without Finder unless it has a window
  /// open.
  static func read() -> DockSnapshot? {
    guard var snapshot = DockReader.snapshot().map(WindowIcons.shared.withWindowIcons) else { return nil }
    snapshot = snapshot.withWidgets(AppConfig.shared.dockClonesWidgets)
    if DockReplacement.shared.isReplacing, !Finder.hasWindows() {
      snapshot = snapshot.withoutFinder()
    }
    return snapshot
  }

  /// Running apps numbered for the shortcuts, read now: in the clones'
  /// order, window icons included.
  static func runningApps() -> [DockApp] {
    read()?.runningApps ?? []
  }
}

/// Finder is always running, so the Dock always shows it; on clones that
/// replace the Dock it only shows while it has a window open.
enum Finder {
  static let bundleID = "com.apple.finder"

  /// Any Finder window open, on any Space or minimized. Finder's own
  /// helper windows (the desktop, strips the height of the menu bar, a
  /// small offscreen one) aren't at the normal window level or are tiny.
  static func hasWindows() -> Bool {
    guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier,
          let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]
    else { return false }
    return list.contains { info in
      guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
            (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
            let bounds = info[kCGWindowBounds as String] as? [String: Any],
            let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
      else { return false }
      return frame.width >= 100 && frame.height >= 100
    }
  }
}

extension DockSnapshot {
  /// Without Finder's item (its window icons stay: each stands for an
  /// open window), and without a separator that leaves leading.
  func withoutFinder() -> DockSnapshot {
    var out = self
    out.items = []
    for item in items {
      if item.kind == .app, item.window == nil, item.url?.lastPathComponent == "Finder.app",
         item.url?.path.hasPrefix("/System/") == true { continue }
      if item.kind == .separator, out.items.last.map({ $0.kind == .separator }) ?? true { continue }
      out.items.append(item)
    }
    if out.items.last?.kind == .separator { out.items.removeLast() }
    return out
  }
}
