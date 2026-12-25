import Cocoa

/// What can go after the Dock clones' separator, in the order chosen in
/// Settings → Icons & Widgets (`dock_clones_widgets` in config.yml, or a
/// display's own list: see `CloneDisplay.widgets`).
enum WidgetSlot: String, CaseIterable {
  /// The Dock's own folders and stacks (Downloads…), as on the Dock.
  case folders
  case clock
  case calendar
  case battery
  case cpu
  case memory
  case weather
  case timer
  case trash

  /// What the clones showed before widgets: the Dock's own right side.
  static let defaults: [WidgetSlot] = [.folders, .trash]

  /// What Settings lists: no battery on Macs without one.
  static var offered: [WidgetSlot] {
    allCases.filter { $0 != .battery || SystemStats.hasBattery }
  }

  var label: String {
    switch self {
    case .folders: return "Folders from the Dock"
    case .clock: return "Clock"
    case .calendar: return "Calendar"
    case .battery: return "Battery"
    case .cpu: return "CPU Usage"
    case .memory: return "Memory Usage"
    case .weather: return "Weather"
    case .timer: return "Pomodoro Timer"
    case .trash: return "Trash"
    }
  }

  var symbol: String {
    switch self {
    case .folders: return "folder"
    case .clock: return "clock"
    case .calendar: return "calendar"
    case .battery: return "battery.75percent"
    case .cpu: return "cpu"
    case .memory: return "memorychip"
    case .weather: return "cloud.sun"
    case .timer: return "timer"
    case .trash: return "trash"
    }
  }

  var widget: DockWidget? {
    switch self {
    case .clock: return .clock
    case .calendar: return .calendar
    case .battery: return .battery
    case .cpu: return .cpu
    case .memory: return .memory
    case .weather: return .weather
    case .timer: return .timer
    case .folders, .trash: return nil
    }
  }

  /// As written in config.yml lists.
  static func parse(_ names: [String]) -> [WidgetSlot] {
    var out: [WidgetSlot] = []
    for name in names {
      if let slot = WidgetSlot(rawValue: name.lowercased()), !out.contains(slot) { out.append(slot) }
    }
    return out
  }
}

/// A live item of the clones' own: drawn by DockUtils, not read from the Dock.
enum DockWidget: Equatable {
  case clock, calendar, battery, cpu, memory, weather, timer

  var title: String {
    switch self {
    case .clock: return "Clock"
    case .calendar: return "Calendar"
    case .battery: return "Battery"
    case .cpu: return "CPU"
    case .memory: return "Memory"
    case .weather: return "Weather"
    case .timer: return "Pomodoro Timer"
    }
  }

  /// The app a click opens; the battery opens its settings instead, and
  /// the timer starts or pauses.
  var appBundleID: String? {
    switch self {
    case .clock: return "com.apple.clock"
    case .calendar: return "com.apple.iCal"
    case .cpu, .memory: return "com.apple.ActivityMonitor"
    case .weather: return "com.apple.weather"
    case .battery, .timer: return nil
    }
  }

  /// The System Settings pane for it, as a menu item.
  var settings: (title: String, url: URL)? {
    switch self {
    case .clock, .calendar:
      return ("Date & Time Settings…", URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension")!)
    case .battery:
      return ("Battery Settings…", URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
    case .cpu, .memory, .weather, .timer:
      return nil
    }
  }

  /// The hover label: what the face only hints at.
  func hoverTitle(_ r: WidgetReadings) -> String {
    switch self {
    case .clock, .calendar:
      return r.date.formatted(date: .complete, time: .omitted)
    case .battery:
      guard let b = r.battery else { return "Battery" }
      let level = WidgetText.percent(b.level)
      if b.isCharging { return "Battery \(level), charging" }
      if b.isPluggedIn { return "Battery \(level), plugged in" }
      guard let minutes = b.minutesLeft else { return "Battery \(level)" }
      return "Battery \(level), \(minutes / 60):\(String(format: "%02d", minutes % 60)) left"
    case .cpu:
      return "CPU \(WidgetText.percent(r.cpu)) used"
    case .memory:
      guard let m = r.memoryBytes else { return "Memory" }
      let f = ByteCountFormatter()
      f.countStyle = .memory
      return "Memory \(f.string(fromByteCount: Int64(m.used))) of \(f.string(fromByteCount: Int64(m.total))) used"
    case .weather:
      return r.weather.hoverTitle
    case .timer:
      return r.timer.hoverTitle(at: r.date)
    }
  }

  /// How often the face changes: on the minute for the time and date (the
  /// date at midnight), every few seconds for the readings. The weather
  /// and the timer also redraw on `.widgetReadingsChanged`: this only has
  /// the weather check whether it's due for an update.
  var redrawInterval: TimeInterval {
    switch self {
    case .clock, .calendar, .weather, .timer: return 60
    case .battery: return 10
    case .cpu, .memory: return 2
    }
  }
}

/// Everything a widget's face can show, read at one moment.
struct WidgetReadings {
  var date = Date()
  /// 0...1.
  var cpu: Double?
  var memoryBytes: (used: UInt64, total: UInt64)?
  var battery: SystemStats.Battery?
  var weather = Weather.State()
  var timer = Pomodoro()

  var memory: Double? {
    memoryBytes.map { $0.total > 0 ? Double($0.used) / Double($0.total) : 0 }
  }

  /// Now, reading only what `widget` shows.
  @MainActor static func now(for widget: DockWidget) -> WidgetReadings {
    var r = WidgetReadings()
    switch widget {
    case .clock, .calendar: break
    case .battery: r.battery = SystemStats.battery()
    case .cpu: r.cpu = SystemStats.cpu()
    case .memory: r.memoryBytes = SystemStats.memory()
    case .weather: r.weather = Weather.shared.current()
    case .timer: r.timer = PomodoroTimer.shared.state
    }
    return r
  }
}

extension DockItem {
  static func widget(_ widget: DockWidget) -> DockItem {
    DockItem(kind: .widget(widget), title: widget.title, url: nil, isRunning: false, badge: nil, frame: .zero, element: nil)
  }

  static let separator = DockItem(kind: .separator, title: "", url: nil, isRunning: false, badge: nil, frame: .zero, element: nil)

  /// When the Dock's own Trash item wasn't read.
  static let trash = DockItem(kind: .trash, title: "Trash", url: URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"),
                              isRunning: false, badge: nil, frame: .zero, element: nil)
}

extension DockSnapshot {
  /// The Dock's items with its right side (folders and Trash, after the
  /// last separator) replaced by `slots`, in order. No separator when
  /// nothing goes there; no battery on a Mac without one.
  func withWidgets(_ slots: [WidgetSlot], hasBattery: Bool = SystemStats.hasBattery) -> DockSnapshot {
    var left = items
    var folders: [DockItem] = []
    var trash: DockItem?
    while let last = left.last, last.kind == .folder || last.kind == .trash || last.kind == .separator {
      left.removeLast()
      if last.kind == .folder { folders.insert(last, at: 0) }
      if last.kind == .trash { trash = last }
    }
    var right: [DockItem] = []
    for slot in slots {
      switch slot {
      case .folders: right += folders
      case .trash: right.append(trash ?? .trash)
      case .battery where !hasBattery: continue
      default: if let widget = slot.widget { right.append(.widget(widget)) }
      }
    }
    var out = self
    out.items = left
    if !right.isEmpty {
      if !left.isEmpty { out.items.append(.separator) }
      out.items += right
    }
    return out
  }
}

/// The widgets' faces, each on a card of its own so neighbors stay apart:
/// digits, short labels, a battery gauge and a weather symbol. One line along a
/// bottom clone (wider than an icon); stacked lines on a side clone
/// (taller than one).
enum WidgetText {
  enum Role { case accent, main, minor }

  /// Part of a line; a line's pieces share its baseline.
  enum Piece {
    case text(String, Role, size: CGFloat)
    /// A battery outline filled to `level`, `height` tall.
    case battery(level: Double?, charging: Bool, height: CGFloat)
    /// An SF Symbol, `height` tall in a box of one width for all.
    case symbol(String, height: CGFloat)
  }

  typealias Line = [Piece]

  /// What `widget` shows for readings `r`, line by line, for an icon size.
  static func lines(_ widget: DockWidget, _ r: WidgetReadings, tile: CGFloat, horizontal: Bool) -> [Line] {
    let date = r.date
    switch (widget, horizontal) {
    case (.clock, true):
      return [[.text(date.formatted(date: .omitted, time: .shortened), .main, size: tile * 0.56)]]
    case (.clock, false):
      var out: [Line] = [
        [.text(date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted))), .main, size: tile * 0.52)],
        [.text(date.formatted(.dateTime.minute(.twoDigits)), .main, size: tile * 0.52)],
      ]
      if uses12Hour {
        let amPM = date.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))).filter { !$0.isNumber }
          .trimmingCharacters(in: .whitespaces)
        out.append([.text(amPM, .minor, size: tile * 0.24)])
      }
      return out
    case (.calendar, true):
      // The weekday and date side by side: "SUN 13 Dec".
      return [[
        .text(weekday(date), .accent, size: tile * 0.46),
        .text(date.formatted(.dateTime.day().month(.abbreviated)), .main, size: tile * 0.5),
      ]]
    case (.calendar, false):
      return [
        [.text(weekday(date), .accent, size: tile * 0.24)],
        [.text(date.formatted(.dateTime.day()), .main, size: tile * 0.56)],
        [.text(date.formatted(.dateTime.month(.abbreviated)).uppercased(), .minor, size: tile * 0.24)],
      ]
    case (.battery, true):
      return [[gauge(r.battery, height: tile * 0.34), .text(percent(r.battery?.level), .main, size: tile * 0.5)]]
    case (.battery, false):
      return [[gauge(r.battery, height: tile * 0.3)], [.text(percent(r.battery?.level), .main, size: tile * 0.36)]]
    case (.cpu, true), (.memory, true):
      return [[.text(label(widget), .minor, size: tile * 0.3), .text(percent(value(widget, r)), .main, size: tile * 0.5)]]
    case (.cpu, false), (.memory, false):
      return [[.text(label(widget), .minor, size: tile * 0.24)], [.text(percent(value(widget, r)), .main, size: tile * 0.36)]]
    case (.weather, true):
      return [[.symbol(r.weather.symbol, height: tile * 0.46), .text(degrees(r.weather), .main, size: tile * 0.5)]]
    case (.weather, false):
      return [[.symbol(r.weather.symbol, height: tile * 0.42)], [.text(degrees(r.weather), .main, size: tile * 0.36)]]
    case (.timer, true):
      return [[.text(r.timer.label, .minor, size: tile * 0.3), .text(Pomodoro.clock(r.timer.secondsLeft(at: date)), .main, size: tile * 0.5)]]
    case (.timer, false):
      return [
        [.text(r.timer.label, .minor, size: tile * 0.22)],
        [.text(Pomodoro.clock(r.timer.secondsLeft(at: date)), .main, size: tile * 0.36)],
      ]
    }
  }

  private static func weekday(_ date: Date) -> String {
    date.formatted(.dateTime.weekday(.abbreviated)).uppercased()
  }

  private static func label(_ widget: DockWidget) -> String {
    widget == .cpu ? "CPU" : "RAM"
  }

  private static func value(_ widget: DockWidget, _ r: WidgetReadings) -> Double? {
    widget == .cpu ? r.cpu : r.memory
  }

  private static func degrees(_ weather: Weather.State) -> String {
    weather.report.map { Weather.Report.degrees($0.temperature) } ?? "–"
  }

  private static func gauge(_ battery: SystemStats.Battery?, height: CGFloat) -> Piece {
    .battery(level: battery?.level, charging: battery.map { $0.isCharging || $0.isPluggedIn } ?? false, height: height)
  }

  /// "87%", as the user's locale writes it; a dash while unknown.
  static func percent(_ value: Double?) -> String {
    value.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "–"
  }

  static var uses12Hour: Bool {
    DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") ?? false
  }

  static func font(_ role: Role, size: CGFloat) -> NSFont {
    let weight: NSFont.Weight = role == .main ? .semibold : .bold
    // Digits all one width, so the text doesn't shift as the time changes.
    return .monospacedDigitSystemFont(ofSize: size, weight: weight)
  }

  private static func string(_ text: String, _ role: Role, size: CGFloat, alpha: CGFloat = 1) -> NSAttributedString {
    let color: NSColor = switch role {
    case .accent: .systemRed
    case .main: .labelColor
    case .minor: .secondaryLabelColor
    }
    return NSAttributedString(string: text, attributes: [
      .font: font(role, size: size),
      .foregroundColor: color.withAlphaComponent(color.alphaComponent * alpha),
    ])
  }

  /// A piece's width, and how far it reaches above and below the baseline.
  private static func metrics(_ piece: Piece) -> (width: CGFloat, ascent: CGFloat, descent: CGFloat) {
    switch piece {
    case let .text(text, role, size):
      let f = font(role, size: size)
      return (string(text, role, size: size).size().width, f.ascender, -f.descender)
    case let .battery(_, _, height):
      return (batteryWidth(height), height, 0)
    case let .symbol(_, height):
      return (height * 1.25, height * 0.92, height * 0.08)
    }
  }

  private static func batteryWidth(_ height: CGFloat) -> CGFloat { height * 2.1 }

  /// Between a line's pieces.
  private static func gap(_ line: Line) -> CGFloat {
    let sizes = line.map { piece -> CGFloat in
      switch piece {
      case let .text(_, _, size): return size
      case let .battery(_, _, height): return height * 1.4
      case let .symbol(_, height): return height * 0.6
      }
    }
    return (sizes.max() ?? 0) * 0.24
  }

  private static func width(_ line: Line) -> CGFloat {
    line.map { metrics($0).width }.reduce(0, +) + gap(line) * CGFloat(max(0, line.count - 1))
  }

  /// Lines sit closer together than the fonts' own line height.
  private static func height(_ line: Line) -> (total: CGFloat, descent: CGFloat) {
    let ascent = line.map { metrics($0).ascent }.max() ?? 0
    let descent = line.map { metrics($0).descent }.max() ?? 0
    return ((ascent + descent) * 0.98, descent)
  }

  /// The widest and tallest the widget ever gets, so the clone keeps its
  /// size as the time, date and readings change: the longest weekday and
  /// month names, the widest hours, 100%.
  static func maxSize(_ widget: DockWidget, tile: CGFloat, horizontal: Bool) -> CGSize {
    let calendar = Calendar(identifier: .gregorian)
    var samples: [WidgetReadings] = []
    func at(_ c: DateComponents) {
      if let date = calendar.date(from: c) { samples.append(WidgetReadings(date: date)) }
    }
    switch widget {
    case .clock:
      for hour in [10, 22] { at(DateComponents(year: 2026, month: 1, day: 1, hour: hour, minute: 58)) }
    case .calendar:
      // 2026-02-01 is a Sunday: a week of weekdays, then every month on
      // a two-digit day.
      for day in 1...7 { at(DateComponents(year: 2026, month: 2, day: day)) }
      for month in 1...12 { at(DateComponents(year: 2026, month: month, day: 28)) }
    case .battery:
      for level in [1, 0.88] { samples.append(WidgetReadings(battery: .init(level: level, isCharging: false, isPluggedIn: false))) }
    case .cpu, .memory:
      for value in [1, 0.88] {
        samples.append(WidgetReadings(cpu: value, memoryBytes: (UInt64(value * 100), 100)))
      }
    case .weather:
      // -28° and, in Fahrenheit, 111°.
      for celsius in [-28.0, 44] {
        let report = Weather.Report(temperature: celsius, feelsLike: celsius, code: 0, isDay: true)
        samples.append(WidgetReadings(weather: .init(report: report)))
      }
    case .timer:
      // Two-digit minutes, under each label.
      let date = Date()
      var timer = Pomodoro(lengths: .init(focus: 88, shortBreak: 88))
      samples.append(WidgetReadings(date: date, timer: timer))
      timer.toggle(at: date)
      timer.toggle(at: date)
      samples.append(WidgetReadings(date: date, timer: timer))
      timer.skip(at: date)
      samples.append(WidgetReadings(date: date, timer: timer))
    }
    var size = CGSize.zero
    for r in samples {
      let lines = lines(widget, r, tile: tile, horizontal: horizontal)
      size.width = max(size.width, lines.map(width).max() ?? 0)
      size.height = max(size.height, lines.map { height($0).total }.reduce(0, +))
    }
    return CGSize(width: ceil(size.width), height: ceil(size.height))
  }

  /// Between the face and its card's ends. Less on a side clone, where the
  /// lines' own ascent and descent add to it.
  private static func cardPadding(tile: CGFloat, horizontal: Bool) -> CGFloat { tile * (horizontal ? 0.22 : 0.12) }

  /// The widget's slot along the clone: its face, the card's room around
  /// it and half the spacing to each neighbor; never shorter than an icon's.
  static func slotLength(_ widget: DockWidget, tile: CGFloat, horizontal: Bool) -> CGFloat {
    let size = maxSize(widget, tile: tile, horizontal: horizontal)
    return max(DockCloneLayout.slot(tile: tile), (horizontal ? size.width : size.height)
      + 2 * cardPadding(tile: tile, horizontal: horizontal) + CardStyle.spacing(tile: tile))
  }

  /// Draws the card and the face centered on it, faded while pressed. The
  /// card is fainter than a running app's: apps come first.
  @MainActor
  static func draw(_ widget: DockWidget, in rect: CGRect, tile: CGFloat, horizontal: Bool, pressed: Bool,
                   readings: WidgetReadings? = nil) {
    let readings = readings ?? .now(for: widget)
    let lines = lines(widget, readings, tile: tile, horizontal: horizontal)
    let alpha: CGFloat = pressed ? 0.5 : 1
    let card = CardStyle.rect(in: rect, tile: tile, horizontal: horizontal)
    CardStyle.draw(card, tile: tile, fill: pressed ? 0.18 : 0.09, edge: 0.12)
    if widget == .timer { drawRing(readings.timer, at: readings.date, on: card, tile: tile, alpha: alpha) }
    var y = rect.midY + lines.map { height($0).total }.reduce(0, +) / 2
    for line in lines {
      let (total, descent) = height(line)
      y -= total
      let baseline = y + descent
      var x = rect.midX - width(line) / 2
      for piece in line {
        switch piece {
        case let .text(text, role, size):
          let s = string(text, role, size: size, alpha: alpha)
          // A string's box starts at its descender.
          s.draw(at: CGPoint(x: x, y: baseline + font(role, size: size).descender))
        case let .battery(level, charging, height):
          drawBattery(level: level, charging: charging, in: CGRect(x: x, y: baseline, width: batteryWidth(height), height: height), alpha: alpha)
        case let .symbol(name, height):
          drawSymbol(name, in: CGRect(x: x, y: baseline - height * 0.08, width: metrics(piece).width, height: height), alpha: alpha)
        }
        x += metrics(piece).width + gap(line)
      }
    }
  }

  /// What's left of the timer's phase, along the card's edge: it runs out
  /// clockwise back to the top. Red for focus, green for a break, gray
  /// while paused; none before a focus is started.
  private static func drawRing(_ timer: Pomodoro, at now: Date, on card: CGRect, tile: CGFloat, alpha: CGFloat) {
    guard timer.status != .ready else { return }
    let color: NSColor = !timer.isRunning ? .secondaryLabelColor : timer.phase == .focus ? .systemRed : .systemGreen
    let line = max(1.5, tile * 0.05)
    let r = card.insetBy(dx: line / 2, dy: line / 2)
    let radius = tile * 0.24 - line / 2
    // From the top's middle, counterclockwise, so the end that moves as
    // time passes goes clockwise around the card.
    let path = CGMutablePath()
    path.move(to: CGPoint(x: r.midX, y: r.maxY))
    let corners = [CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)]
    for (i, corner) in corners.enumerated() {
      path.addArc(tangent1End: corner, tangent2End: i < 3 ? corners[i + 1] : CGPoint(x: r.midX, y: r.maxY), radius: radius)
    }
    path.closeSubpath()
    let length = 2 * (r.width + r.height) - 8 * radius + 2 * .pi * radius
    let ring = NSBezierPath(cgPath: path)
    ring.lineWidth = line
    ring.setLineDash([length * timer.fractionLeft(at: now), length], count: 2, phase: 0)
    color.withAlphaComponent(color.alphaComponent * alpha).setStroke()
    ring.stroke()
  }

  private static func drawSymbol(_ name: String, in r: CGRect, alpha: CGFloat) {
    let config = NSImage.SymbolConfiguration(pointSize: r.height, weight: .medium)
      .applying(.init(paletteColors: [.labelColor]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
    let scale = min(r.width / image.size.width, r.height / image.size.height)
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    image.draw(in: CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height),
               from: .zero, operation: .sourceOver, fraction: alpha)
  }

  /// Like the menu bar's: an outline with a nub, filled to the level;
  /// green while plugged in, red when low.
  private static func drawBattery(level: Double?, charging: Bool, in r: CGRect, alpha: CGFloat) {
    let line = max(1, (r.height * 0.09).rounded())
    let nub = CGSize(width: r.height * 0.14, height: r.height * 0.4)
    let body = CGRect(x: r.minX, y: r.minY, width: r.width - nub.width - line, height: r.height)
    let radius = r.height * 0.26
    NSColor.secondaryLabelColor.withAlphaComponent(NSColor.secondaryLabelColor.alphaComponent * alpha).set()
    let outline = NSBezierPath(roundedRect: body.insetBy(dx: line / 2, dy: line / 2), xRadius: radius, yRadius: radius)
    outline.lineWidth = line
    outline.stroke()
    let nubRect = CGRect(x: body.maxX + line * 0.6, y: r.midY - nub.height / 2, width: nub.width, height: nub.height)
    NSBezierPath(roundedRect: nubRect, xRadius: nub.width / 2, yRadius: nub.width / 2).fill()
    guard let level else { return }
    let inner = body.insetBy(dx: line * 2, dy: line * 2)
    let fill: NSColor = charging ? .systemGreen : level <= 0.2 ? .systemRed : .labelColor
    fill.withAlphaComponent(alpha).set()
    let filled = CGRect(x: inner.minX, y: inner.minY, width: max(inner.height * 0.3, inner.width * level), height: inner.height)
    let innerRadius = max(0, radius - line * 1.5)
    NSBezierPath(roundedRect: filled, xRadius: innerRadius, yRadius: innerRadius).fill()
  }
}
