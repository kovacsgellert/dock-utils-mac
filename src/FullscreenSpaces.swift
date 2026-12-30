import Cocoa
import ApplicationServices

extension Notification.Name {
  /// A display started or stopped showing a full-screen app.
  static let fullscreenDisplaysChanged = Notification.Name("dock-utils.fullscreenDisplaysChanged")
}

/// Displays showing a full-screen app. The real Dock hides in a full-screen
/// Space, so the Dock clones and shortcut badges stay off those displays too.
/// Panels that join all Spaces would otherwise show over the full-screen app.
/// Some apps (VLC unless set to native full screen, many games) instead
/// cover the display with a borderless window, on the Space they were on;
/// those count too.
@MainActor
final class FullscreenSpaces {
  static let shared = FullscreenSpaces()

  var displays: Set<CGDirectDisplayID> { native.union(covered) }
  /// Displays on a full-screen Space.
  private var native: Set<CGDirectDisplayID> = []
  /// Displays covered by an app's borderless window.
  private var covered: Set<CGDirectDisplayID> = []

  func start() {
    update()
    // Native full screen arrives as Space changes (entering or leaving a
    // full-screen Space); the check reads the windows' own AXFullScreen
    // state, so it never polls. Display changes and a permission change
    // can alter what is visible too.
    NSWorkspace.shared.notificationCenter.observeOnMain(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in
      self?.mayHaveChanged()
    }
    for name in [NSApplication.didChangeScreenParametersNotification, .accessibilityChanged] {
      NotificationCenter.default.observeOnMain(name) { [weak self] _ in self?.mayHaveChanged() }
    }
    // A borderless window covering the display sends no event: checked
    // along with the Dock (every second while clones or badges are on),
    // and when another app comes forward.
    NotificationCenter.default.observeOnMain(.dockSnapshotUpdated) { [weak self] _ in self?.checkCovered() }
    NSWorkspace.shared.notificationCenter.observeOnMain(NSWorkspace.didActivateApplicationNotification) { [weak self] _ in
      self?.checkCovered()
    }
  }

  /// Look again for borderless full-screen windows, for callers about to
  /// draw while nothing polls (see start).
  func checkCovered() {
    let old = displays
    covered = Self.scanCovered()
    if displays != old { NotificationCenter.default.post(name: .fullscreenDisplaysChanged, object: nil) }
  }

  func contains(_ screen: NSScreen) -> Bool {
    screen.displayID.map(displays.contains) ?? false
  }

  /// The Space notification can precede the window settling into its Space,
  /// so take a couple more looks shortly after; these are single follow-ups,
  /// not a poll. Listeners only hear about it when the set actually changed.
  private func mayHaveChanged() {
    update()
    for delay in [0.4, 1.0] {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.update() }
    }
  }

  private func update() {
    let old = displays
    native = Self.scan()
    covered = Self.scanCovered()
    if displays != old { NotificationCenter.default.post(name: .fullscreenDisplaysChanged, object: nil) }
  }

  /// Displays showing a full-screen app, from each window's own
  /// `AXFullScreen` state: the system's full-screen signal for another app's
  /// window (`NSWindow.styleMask` is only available for our own windows).
  /// A window in a background Space still reports that state, so a window
  /// only counts while it is in the on-screen window list.
  private static func scan() -> Set<CGDirectDisplayID> {
    let screens = NSScreen.screens
    guard !screens.isEmpty, AXIsProcessTrusted() else { return [] }
    let visible = onScreenWindows()
    let apps = NSWorkspace.shared.runningApplications.filter { app in
      app.activationPolicy == .regular
        && app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        && visible.contains { $0.pid == app.processIdentifier }
    }
    var fullscreen: Set<CGDirectDisplayID> = []
    for app in apps {
      let appEl = AXUIElementCreateApplication(app.processIdentifier)
      let windows = AX.value(appEl, kAXWindowsAttribute) as? [AXUIElement] ?? []
      for window in windows {
        guard AX.bool(window, "AXFullScreen"),
              let frame = AX.frame(window),
              visible.contains(where: { $0.pid == app.processIdentifier && sameFrame($0.frame, frame) })
        else { continue }
        // AX and CGWindow frames share the top-left origin, unlike NSScreen.
        for screen in screens {
          guard let id = screen.displayID, !fullscreen.contains(id),
                Coords.flip(screen.frame).intersects(frame) else { continue }
          fullscreen.insert(id)
        }
      }
    }
    return fullscreen
  }

  /// Displays covered by an app's borderless window. A maximized window
  /// can cover a display just as fully (one without menu bar and Dock),
  /// but has a close button. AX is only asked about windows that cover one.
  private static func scanCovered() -> Set<CGDirectDisplayID> {
    guard AXIsProcessTrusted() else { return [] }
    let screens = NSScreen.screens.compactMap { s in s.displayID.map { (id: $0, frame: Coords.flip(s.frame)) } }
    let own = ProcessInfo.processInfo.processIdentifier
    let covering = covering(windows: onScreenWindows().filter { $0.pid != own }, screens: screens)
    return Set(covering.filter { _, window in
      NSRunningApplication(processIdentifier: window.pid)?.activationPolicy == .regular
        && AX.windows(pid: window.pid).contains { el in
          AX.frame(el).map { sameFrame($0, window.frame) } == true && AX.value(el, kAXCloseButtonAttribute) == nil
        }
    }.keys)
  }

  /// The window covering each display, unless another app has a window in
  /// front of it there. `windows` front to back; tiny and invisible ones,
  /// and floating panels (the app's own controls, picture in picture)
  /// don't count as in front. Pure, so it's testable.
  nonisolated static func covering(
    windows: [ScreenWindow], screens: [(id: CGDirectDisplayID, frame: CGRect)]
  ) -> [CGDirectDisplayID: ScreenWindow] {
    let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
    let visible = windows.filter { $0.alpha > 0.05 && (0..<dockLevel).contains($0.layer) }
    var out: [CGDirectDisplayID: ScreenWindow] = [:]
    for screen in screens {
      guard let cover = visible.firstIndex(where: { sameFrame($0.frame, screen.frame) }) else { continue }
      let blocked = visible[..<cover].contains { window in
        let overlap = window.frame.intersection(screen.frame)
        return window.layer == 0 && window.pid != visible[cover].pid
          && !overlap.isNull && overlap.width >= 100 && overlap.height >= 100
      }
      if !blocked { out[screen.id] = visible[cover] }
    }
    return out
  }

  struct ScreenWindow: Equatable {
    var pid: pid_t
    var frame: CGRect
    var layer = 0
    var alpha = 1.0
  }

  /// Windows currently on screen, front to back, in AX (top-left origin)
  /// coordinates.
  private static func onScreenWindows() -> [ScreenWindow] {
    guard let windows = CGWindowListCopyWindowInfo(
      [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
    ) as? [[String: Any]] else { return [] }
    return windows.compactMap { window -> ScreenWindow? in
      guard let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
            let bounds = window[kCGWindowBounds as String] as? [String: Any],
            let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
      else { return nil }
      return ScreenWindow(
        pid: pid, frame: frame,
        layer: (window[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
        alpha: (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
      )
    }
  }

  private nonisolated static func sameFrame(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2
      && abs(a.width - b.width) < 2 && abs(a.height - b.height) < 2
  }
}
