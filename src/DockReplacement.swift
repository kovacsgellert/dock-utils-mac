import Cocoa

extension Notification.Name {
  /// DockUtils hid the Dock or brought it back.
  static let dockReplacementChanged = Notification.Name("dock-utils.dockReplacementChanged")
}

/// The two Dock settings DockUtils changes to hide the Dock, as they are
/// or as they were before. nil: not set (the macOS default).
struct DockHidingPrefs: Codable, Equatable {
  var autohide: Bool?
  var autohideDelay: Double?

  enum CodingKeys: String, CodingKey {
    case autohide
    case autohideDelay = "autohide-delay"
  }

  /// Auto-hidden, and shown only after the pointer rests at the screen
  /// edge for over 15 minutes: gone, yet still running for Mission
  /// Control, Spaces, Command-Tab and the clones' clicks. The usual way
  /// to hide the Dock (`defaults write com.apple.dock autohide-delay`).
  static let hidden = DockHidingPrefs(autohide: true, autohideDelay: 1000)

  /// Whether these settings keep the Dock hidden.
  var hidesDock: Bool { autohide == true && delayIsHidden }

  private var delayIsHidden: Bool {
    autohideDelay.map { abs($0 - Self.hidden.autohideDelay!) < 0.5 } ?? false
  }

  /// These settings with `original` put back. A setting changed since the
  /// Dock was hidden (Command+Option+D, System Settings) is the user's
  /// newer choice and stays.
  func restored(to original: DockHidingPrefs) -> DockHidingPrefs {
    var out = self
    if autohide == Self.hidden.autohide { out.autohide = original.autohide }
    if delayIsHidden { out.autohideDelay = original.autohideDelay }
    return out
  }

  /// What to back up before hiding. Settings that already hide the Dock
  /// with no backup to say so (one deleted, or hidden by hand) would hide
  /// it again on the way back: the delay goes back to the default, so the
  /// Dock always returns.
  var backup: DockHidingPrefs {
    var out = self
    if hidesDock { out.autohideDelay = nil }
    return out
  }
}

/// Replaces the macOS Dock with the Dock clones: hides the Dock (see
/// `DockHidingPrefs.hidden`) and puts a clone on its display too. The
/// Dock comes back, with its own settings as they were, whenever:
/// - the setting is turned off, or Dock clones are;
/// - DockUtils quits, or is sent SIGTERM, SIGINT or SIGHUP;
/// - DockUtils crashes or is killed: a watchdog process (this binary with
///   `--dock-watchdog`) restores it when DockUtils exits without having
///   done so itself;
/// - Accessibility is revoked, or the Dock can't be read for 10 seconds,
///   so there would be no clone;
/// - the Dock's settings are changed elsewhere (Command+Option+D, System
///   Settings, `dock-utils --restore-dock`): DockUtils lets the Dock be
///   until the setting is turned off and on again;
/// - DockUtils starts with a backup left behind (a power cut) and isn't
///   set to replace the Dock.
/// The backup is a plist at `backupURL`, written before the Dock's
/// settings are touched and deleted once they're restored.
@MainActor
final class DockReplacement {
  static let shared = DockReplacement()

  /// The Dock's settings from before DockUtils hid it; nil while it isn't.
  private(set) var original: DockHidingPrefs?
  var isReplacing: Bool { original != nil }
  /// Why the Dock came back without the setting being turned off. It
  /// stays back until the setting is turned off and on again.
  private(set) var interruption: String?
  private var watchdogPID: pid_t?
  private var watchdogSources: [pid_t: DispatchSourceProcess] = [:]
  /// Since when the Dock couldn't be read (no clone to show) while hidden.
  private var unreadableSince: Date?
  /// The Dock process last seen, to tell when it restarts.
  private var dockPID: pid_t?
  private static let unreadableLimit: TimeInterval = 10

  private var isEnabled: Bool {
    AppConfig.shared.dockClones && AppConfig.shared.dockClonesReplaceDock
  }

  private var canShowClone: Bool {
    DockModel.shared.snapshot.map { !$0.items.isEmpty } ?? false
  }

  func start() {
    // Hidden by an earlier run that didn't get to restore it (a power
    // cut, or quit before its watchdog could act): carry on if still
    // wanted, else bring the Dock back.
    if let backup = Self.readBackup() {
      if isEnabled, AXIsProcessTrusted(), Self.readPrefs().hidesDock {
        original = backup
        startWatchdog()
      } else {
        Self.restore(backup)
      }
    }
    for name in [Notification.Name.appConfigChanged, .accessibilityChanged, .dockChanged, .dockSnapshotUpdated] {
      NotificationCenter.default.observeOnMain(name) { [weak self] _ in self?.update() }
    }
    dockPID = Self.currentDockPID()
    if isReplacing { Self.releaseDockSpace() }
    update()
    if isReplacing { NotificationCenter.default.post(name: .dockReplacementChanged, object: nil) }
  }

  /// Bring the Dock back: DockUtils is quitting.
  func stop() {
    bringBack(because: nil)
  }

  private func update() {
    // A new Dock process, whoever restarted it (DockUtils hiding it, a
    // crash, killall): NSWorkspace announces no launch for the Dock, but
    // this runs at least every second (see DockModel).
    let pid = Self.currentDockPID()
    if pid != dockPID {
      dockPID = pid
      if pid != nil, isReplacing { dockStarted() }
    }
    // Turning the setting off ends an interruption.
    if !isEnabled, interruption != nil {
      interruption = nil
      NotificationCenter.default.post(name: .dockReplacementChanged, object: nil)
    }
    guard isReplacing else {
      if isEnabled, interruption == nil, AXIsProcessTrusted(), canShowClone { hide() }
      return
    }
    if !Self.readPrefs().hidesDock {
      bringBack(because: "The Dock was brought back outside DockUtils (Command+Option+D, System Settings or dock-utils --restore-dock).")
    } else if !isEnabled || !AXIsProcessTrusted() {
      bringBack(because: nil)
    } else if canShowClone {
      unreadableSince = nil
    } else if let since = unreadableSince {
      if Date().timeIntervalSince(since) > Self.unreadableLimit {
        bringBack(because: "DockUtils couldn't read the Dock to clone it.")
      }
    } else {
      // The Dock restarting (as it does when hidden) is unreadable for a moment.
      unreadableSince = Date()
    }
  }

  private func hide() {
    let current = Self.readPrefs()
    let backup = current.backup
    // No backup, no hiding: the way back depends on it.
    guard Self.writeBackup(backup) else { return }
    original = backup
    unreadableSince = nil
    startWatchdog()
    Self.writePrefs(.hidden)
    Self.restartDock()
    NotificationCenter.default.post(name: .dockReplacementChanged, object: nil)
  }

  /// A Dock that starts auto-hidden never hands back the screen space the
  /// one before it held (`visibleFrame` stays short by a whole Dock, so
  /// windows stop well short of that edge) until it's told again that
  /// auto-hide is on. Once it's had time to start, and again in case it
  /// hadn't.
  private static func currentDockPID() -> pid_t? {
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
  }

  private func dockStarted() {
    for delay in [1.0, 3.0] {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
        guard self?.isReplacing == true, Self.readPrefs().hidesDock else { return }
        Self.releaseDockSpace()
      }
    }
  }

  /// Auto-hide on, as System Settings sets it: the Dock applies it live
  /// and sets its reserved area to nothing. It's on already, so the
  /// settings don't change.
  nonisolated static func releaseDockSpace() {
    guard let services = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_NOW),
          let set = dlsym(services, "CoreDockSetAutoHideEnabled")
    else { return }
    unsafeBitCast(set, to: (@convention(c) (UInt8) -> Void).self)(1)
  }

  private func bringBack(because reason: String?) {
    guard let original else { return }
    Self.restore(original)
    self.original = nil
    unreadableSince = nil
    // After the restore: until it's done, the watchdog still covers a crash.
    stopWatchdog()
    interruption = reason
    if let reason { NSLog("DockUtils: brought the Dock back. \(reason)") }
    NotificationCenter.default.post(name: .dockReplacementChanged, object: nil)
  }

  // MARK: - Watchdog

  /// A process of its own (its own session, so a terminal's Ctrl+C doesn't
  /// reach it) that restores the Dock once DockUtils exits, if DockUtils
  /// didn't. See `runWatchdog`.
  private func startWatchdog() {
    guard watchdogPID == nil, let exe = Bundle.main.executablePath else { return }
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
    var files: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&files)
    defer { posix_spawn_file_actions_destroy(&files) }
    posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0)
    // Its messages go to the same place as DockUtils' own; no other
    // descriptors are inherited.
    posix_spawn_file_actions_addinherit_np(&files, 1)
    posix_spawn_file_actions_addinherit_np(&files, 2)
    let args = [exe, DockUtils.watchdogFlag, "\(getpid())"]
    var argv = args.map { strdup($0) } + [nil]
    defer { for arg in argv { free(arg) } }
    var pid: pid_t = 0
    let status = posix_spawn(&pid, exe, &files, &attr, &argv, environ)
    guard status == 0 else {
      NSLog("DockUtils: couldn't start the Dock watchdog: \(String(cString: strerror(status)))")
      return
    }
    watchdogPID = pid
    let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
    source.setEventHandler { [weak self] in
      MainActor.assumeIsolated { self?.watchdogExited(pid) }
    }
    watchdogSources[pid] = source
    source.resume()
  }

  private func stopWatchdog() {
    guard let pid = watchdogPID else { return }
    watchdogPID = nil
    // SIGKILL: on SIGTERM it would restore the Dock, which a quick
    // switch off and on again could have hidden anew by then.
    kill(pid, SIGKILL)
  }

  private func watchdogExited(_ pid: pid_t) {
    var status: Int32 = 0
    waitpid(pid, &status, WNOHANG)
    watchdogSources.removeValue(forKey: pid)?.cancel()
    guard watchdogPID == pid else { return }
    watchdogPID = nil
    // Sent a signal, it brought the Dock back on its way out (update()
    // notices); killed outright, the Dock needs a new one.
    update()
    if isReplacing { startWatchdog() }
  }

  // MARK: - The Dock's settings (any thread: the watchdog runs these too)

  private nonisolated static var domain: CFString { "com.apple.dock" as CFString }

  nonisolated static func readPrefs() -> DockHidingPrefs {
    // The Dock writes these from its own process; drop our cached copy.
    CFPreferencesAppSynchronize(domain)
    return DockHidingPrefs(
      autohide: (CFPreferencesCopyAppValue("autohide" as CFString, domain) as? NSNumber)?.boolValue,
      autohideDelay: (CFPreferencesCopyAppValue("autohide-delay" as CFString, domain) as? NSNumber)?.doubleValue
    )
  }

  nonisolated static func writePrefs(_ prefs: DockHidingPrefs) {
    CFPreferencesSetAppValue("autohide" as CFString, prefs.autohide.map { $0 as NSNumber }, domain)
    CFPreferencesSetAppValue("autohide-delay" as CFString, prefs.autohideDelay.map { $0 as NSNumber }, domain)
    CFPreferencesAppSynchronize(domain)
  }

  /// The Dock reads these settings at launch. launchd starts it again.
  nonisolated static func restartDock() {
    let killall = Process()
    killall.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
    killall.arguments = ["Dock"]
    try? killall.run()
    killall.waitUntilExit()
  }

  /// Put the backed-up settings back, restart the Dock if that changed
  /// them, and delete the backup.
  nonisolated static func restore(_ original: DockHidingPrefs) {
    let current = readPrefs()
    let target = current.restored(to: original)
    if target != current {
      writePrefs(target)
      restartDock()
    }
    try? FileManager.default.removeItem(at: backupURL)
  }

  // MARK: - Backup

  /// Shared by every copy of DockUtils (installed and dev builds), since
  /// they hide the same Dock.
  nonisolated static let backupURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("DockUtils/dock-backup.plist")

  nonisolated static func readBackup() -> DockHidingPrefs? {
    guard let data = try? Data(contentsOf: backupURL) else { return nil }
    // Unreadable: back to the macOS defaults, which show the Dock.
    return (try? PropertyListDecoder().decode(DockHidingPrefs.self, from: data)) ?? DockHidingPrefs()
  }

  private nonisolated static func writeBackup(_ prefs: DockHidingPrefs) -> Bool {
    do {
      try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      let encoder = PropertyListEncoder()
      encoder.outputFormat = .xml
      try encoder.encode(prefs).write(to: backupURL, options: .atomic)
      return true
    } catch {
      NSLog("DockUtils: couldn't back up the Dock's settings, so it stays: \(error)")
      return false
    }
  }

  // MARK: - Command line

  /// `--restore-dock`: bring the Dock back, from the backup if there is
  /// one, else to the macOS defaults if it's still hidden.
  nonisolated static func restoreFromCommandLine() {
    if let backup = readBackup() {
      restore(backup)
      print("Restored the Dock's settings from before DockUtils hid it.")
    } else if readPrefs().hidesDock {
      writePrefs(DockHidingPrefs())
      restartDock()
      print("No backup found: reset the Dock's auto-hide settings to the macOS defaults.")
    } else {
      print("The Dock isn't hidden.")
    }
  }

  /// `--dock-watchdog <pid>`: wait for DockUtils (`parent`) to exit, or
  /// for a signal to this process, then restore the Dock if a backup is
  /// still there (DockUtils deletes it when it restores the Dock itself).
  nonisolated static func runWatchdog(parent: pid_t) -> Never {
    let signals = [SIGTERM, SIGINT, SIGHUP]
    let kq = kqueue()
    var changes = [Darwin.kevent(
      ident: UInt(parent), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT),
      fflags: NOTE_EXIT, data: 0, udata: nil
    )]
    for sig in signals {
      // Ignored, so it's reported here instead of ending the process.
      signal(sig, SIG_IGN)
      changes.append(Darwin.kevent(
        ident: UInt(sig), filter: Int16(EVFILT_SIGNAL), flags: UInt16(EV_ADD), fflags: 0, data: 0, udata: nil
      ))
    }
    var event = Darwin.kevent()
    // Returns on DockUtils' exit, a signal, or an error (DockUtils
    // already gone when this started, or no kqueue): restore on any.
    if kq >= 0 {
      var n: Int32
      repeat {
        n = kevent(kq, &changes, Int32(changes.count), &event, 1, nil)
        changes = []
      } while n < 0 && errno == EINTR
    }
    if let backup = readBackup() {
      NSLog("DockUtils watchdog: DockUtils exited without bringing the Dock back; restoring it.")
      restore(backup)
    }
    exit(0)
  }
}
