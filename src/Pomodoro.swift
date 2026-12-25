import Cocoa
import UserNotifications

/// The Pomodoro rules, without a clock of their own: focus, then a short
/// break, with a long one after every fourth focus. Breaks start by
/// themselves; a focus waits for a click.
struct Pomodoro: Equatable {
  enum Phase { case focus, shortBreak, longBreak }

  /// Minutes, as `pomodoro_minutes` in config.yml.
  struct Lengths: Equatable {
    var focus = 25
    var shortBreak = 5
    var longBreak = 15

    static let range = 1...99

    init(focus: Int = 25, shortBreak: Int = 5, longBreak: Int = 15) {
      (self.focus, self.shortBreak, self.longBreak) = (focus, shortBreak, longBreak)
    }

    /// "25, 5, 15"; nil unless it's three lengths in range.
    init?(configValue raw: String) {
      let parts = raw.split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) }
      let minutes = parts.compactMap { $0 }.filter(Self.range.contains)
      guard parts.count == 3, minutes.count == 3 else { return nil }
      self.init(focus: minutes[0], shortBreak: minutes[1], longBreak: minutes[2])
    }

    var configValue: String { "\(focus), \(shortBreak), \(longBreak)" }

    func seconds(_ phase: Phase) -> Int {
      switch phase {
      case .focus: return focus * 60
      case .shortBreak: return shortBreak * 60
      case .longBreak: return longBreak * 60
      }
    }
  }

  enum Status: Equatable {
    case ready, running(until: Date), paused(left: Int)
  }

  static let focusesPerRound = 4

  var lengths = Lengths()
  private(set) var phase = Phase.focus
  private(set) var status = Status.ready
  /// Finished since the last long break.
  private(set) var focusesDone = 0

  var isRunning: Bool {
    if case .running = status { return true }
    return false
  }

  /// Nothing to reset.
  var isUntouched: Bool { phase == .focus && status == .ready && focusesDone == 0 }

  func secondsLeft(at now: Date) -> Int {
    switch status {
    case .ready: return lengths.seconds(phase)
    case let .running(end): return max(0, Int(end.timeIntervalSince(now).rounded(.up)))
    case let .paused(left): return left
    }
  }

  /// What's left of the phase, 1 down to 0.
  func fractionLeft(at now: Date) -> Double {
    min(1, Double(secondsLeft(at: now)) / Double(lengths.seconds(phase)))
  }

  /// A click: start, pause or carry on.
  mutating func toggle(at now: Date) {
    if isRunning {
      status = .paused(left: secondsLeft(at: now))
    } else {
      run(secondsLeft(at: now), from: now)
    }
  }

  /// Ends the phase when its time is up; returns the one that ended.
  mutating func tick(at now: Date) -> Phase? {
    guard isRunning, secondsLeft(at: now) == 0 else { return nil }
    let ended = phase
    if ended == .focus { focusesDone += 1 }
    advance(at: now)
    return ended
  }

  /// On to the next phase now. A focus cut short doesn't count.
  mutating func skip(at now: Date) {
    advance(at: now)
  }

  mutating func reset() {
    self = Pomodoro(lengths: lengths)
  }

  init(lengths: Lengths = Lengths()) {
    self.lengths = lengths
  }

  private mutating func advance(at now: Date) {
    switch phase {
    case .focus:
      phase = focusesDone >= Self.focusesPerRound ? .longBreak : .shortBreak
      run(lengths.seconds(phase), from: now)
    case .shortBreak, .longBreak:
      if phase == .longBreak { focusesDone = 0 }
      phase = .focus
      status = .ready
    }
  }

  /// Ends on a whole second, like the redraws, so the countdown never
  /// skips or repeats one.
  private mutating func run(_ seconds: Int, from now: Date) {
    let start = now.timeIntervalSinceReferenceDate.rounded(.down)
    status = .running(until: Date(timeIntervalSinceReferenceDate: start + Double(seconds)))
  }

  // MARK: Words

  /// The label on the widget.
  var label: String {
    if case .paused = status { return "PAUSED" }
    return phase == .focus ? "FOCUS" : "BREAK"
  }

  /// "24:59".
  static func clock(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
  }

  func hoverTitle(at now: Date) -> String {
    let name = switch phase {
    case .focus: "Focus \(min(focusesDone + 1, Self.focusesPerRound)) of \(Self.focusesPerRound)"
    case .shortBreak: "Short break"
    case .longBreak: "Long break"
    }
    let left = Self.clock(secondsLeft(at: now))
    switch status {
    case .ready: return "\(name), \(left). Click to start"
    case .running: return "\(name), \(left) left. Click to pause"
    case .paused: return "\(name), \(left) left. Click to continue"
    }
  }
}

/// The one timer every clone's Pomodoro widget shows. Ticks only while it
/// runs; stops when the widget is taken off every clone.
@MainActor
final class PomodoroTimer {
  static let shared = PomodoroTimer()

  private(set) var state = Pomodoro(lengths: AppConfig.shared.pomodoro)
  private var ticker: Timer?

  private init() {
    NotificationCenter.default.observeOnMain(.appConfigChanged) { [weak self] _ in self?.configChanged() }
  }

  func toggle() {
    if !state.isRunning { askToNotify() }
    change { $0.toggle(at: Date()) }
  }

  func skip() { change { $0.skip(at: Date()) } }
  func reset() { change { $0.reset() } }

  private func change(_ body: (inout Pomodoro) -> Void) {
    let old = state
    body(&state)
    guard state != old else { return }
    updateTicker()
    NotificationCenter.default.post(name: .widgetReadingsChanged, object: nil)
  }

  private func configChanged() {
    let config = AppConfig.shared
    let shown = config.dockClones && (config.dockClonesWidgets + config.cloneDisplays.values.flatMap { $0.widgets ?? [] }).contains(.timer)
    change {
      $0.lengths = config.pomodoro
      if !shown { $0.reset() }
    }
  }

  private func updateTicker() {
    guard state.isRunning else {
      ticker?.invalidate()
      ticker = nil
      return
    }
    guard ticker == nil else { return }
    let next = Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down) + 1)
    let timer = Timer(fire: next, interval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    timer.tolerance = 0.1
    RunLoop.main.add(timer, forMode: .common)
    ticker = timer
  }

  private func tick() {
    let ended = state.tick(at: Date())
    updateTicker()
    NotificationCenter.default.post(name: .widgetReadingsChanged, object: nil)
    if let ended { announce(ended) }
  }

  // MARK: Telling the user

  /// Notifications need an app bundle: asking from a bare binary crashes.
  private func askToNotify() {
    guard DockUtils.isAppBundle else { return }
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
  }

  /// A sound, and a notification for when the clones are out of sight.
  private func announce(_ ended: Pomodoro.Phase) {
    NSSound(named: "Glass")?.play()
    guard DockUtils.isAppBundle else { return }
    let content = UNMutableNotificationContent()
    if ended == .focus {
      content.title = "Time for a break"
      content.body = "\(state.lengths.seconds(state.phase) / 60) minutes, already counting."
    } else {
      content.title = "Break's over"
      content.body = "Click the timer to start the next focus."
    }
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "pomodoro", content: content, trigger: nil))
  }
}

extension Notification.Name {
  /// The timer or the weather changed: their widgets redraw.
  static let widgetReadingsChanged = Notification.Name("dock-utils.widgetReadingsChanged")
}
