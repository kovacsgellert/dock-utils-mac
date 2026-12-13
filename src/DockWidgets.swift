import Cocoa

/// What can go after the Dock clones' separator, in the order chosen in
/// Settings → Widgets (`dock_clones_widgets` in config.yml).
enum WidgetSlot: String, CaseIterable {
  /// The Dock's own folders and stacks (Downloads…), as on the Dock.
  case folders
  case clock
  case calendar
  case trash

  /// What the clones showed before widgets: the Dock's own right side.
  static let defaults: [WidgetSlot] = [.folders, .trash]

  var label: String {
    switch self {
    case .folders: return "Folders from the Dock"
    case .clock: return "Clock"
    case .calendar: return "Calendar"
    case .trash: return "Trash"
    }
  }

  var symbol: String {
    switch self {
    case .folders: return "folder"
    case .clock: return "clock"
    case .calendar: return "calendar"
    case .trash: return "trash"
    }
  }

  var widget: DockWidget? {
    switch self {
    case .clock: return .clock
    case .calendar: return .calendar
    case .folders, .trash: return nil
    }
  }
}

/// A live item of the clones' own: drawn by DockUtils, not read from the Dock.
enum DockWidget: Equatable {
  case clock, calendar

  var title: String {
    switch self {
    case .clock: return "Clock"
    case .calendar: return "Calendar"
    }
  }

  /// The app a click opens.
  var appBundleID: String {
    switch self {
    case .clock: return "com.apple.clock"
    case .calendar: return "com.apple.iCal"
    }
  }

  /// The hover label: today's full date, which neither face spells out.
  func hoverTitle(now: Date = Date()) -> String {
    now.formatted(date: .complete, time: .omitted)
  }

  /// Both change on the minute (the date at midnight).
  var redrawInterval: TimeInterval { 60 }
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
  /// nothing goes there.
  func withWidgets(_ slots: [WidgetSlot]) -> DockSnapshot {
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
      case .clock, .calendar: right.append(.widget(slot.widget!))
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

/// The widgets' faces: the time or date in digits, drawn straight on the
/// clone's glass like the menu bar clock. One line along a bottom clone
/// (wider than an icon); stacked lines on a side clone (taller than one).
enum WidgetText {
  enum Role { case accent, main, minor }

  struct Line {
    let text: String
    let role: Role
    let size: CGFloat
  }

  /// What `widget` shows at `date`, line by line, for an icon size.
  static func lines(_ widget: DockWidget, at date: Date, tile: CGFloat, horizontal: Bool) -> [Line] {
    switch (widget, horizontal) {
    case (.clock, true):
      return [Line(text: date.formatted(date: .omitted, time: .shortened), role: .main, size: tile * 0.56)]
    case (.clock, false):
      var out = [
        Line(text: date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted))), role: .main, size: tile * 0.52),
        Line(text: date.formatted(.dateTime.minute(.twoDigits)), role: .main, size: tile * 0.52),
      ]
      if uses12Hour {
        out.append(Line(text: date.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))).filter { !$0.isNumber }
          .trimmingCharacters(in: .whitespaces), role: .minor, size: tile * 0.24))
      }
      return out
    case (.calendar, true):
      return [
        Line(text: weekday(date), role: .accent, size: tile * 0.28),
        Line(text: date.formatted(.dateTime.day().month(.abbreviated)), role: .main, size: tile * 0.44),
      ]
    case (.calendar, false):
      return [
        Line(text: weekday(date), role: .accent, size: tile * 0.24),
        Line(text: date.formatted(.dateTime.day()), role: .main, size: tile * 0.56),
        Line(text: date.formatted(.dateTime.month(.abbreviated)).uppercased(), role: .minor, size: tile * 0.24),
      ]
    }
  }

  private static func weekday(_ date: Date) -> String {
    date.formatted(.dateTime.weekday(.abbreviated)).uppercased()
  }

  static var uses12Hour: Bool {
    DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") ?? false
  }

  static func font(_ line: Line) -> NSFont {
    let weight: NSFont.Weight = line.role == .main ? .semibold : .bold
    // Digits all one width, so the text doesn't shift as the time changes.
    return .monospacedDigitSystemFont(ofSize: line.size, weight: weight)
  }

  private static func string(_ line: Line, color: NSColor = .labelColor) -> NSAttributedString {
    NSAttributedString(string: line.text, attributes: [.font: font(line), .foregroundColor: color])
  }

  /// Lines sit closer together than the fonts' own line height.
  private static func height(_ line: Line) -> CGFloat {
    let f = font(line)
    return (f.ascender - f.descender) * 0.98
  }

  /// The widest and tallest the widget ever gets, so the clone keeps its
  /// size as the time and date change: the longest weekday and month
  /// names, and the widest hours.
  static func maxSize(_ widget: DockWidget, tile: CGFloat, horizontal: Bool) -> CGSize {
    let calendar = Calendar(identifier: .gregorian)
    var samples: [Date] = []
    switch widget {
    case .clock:
      for hour in [10, 22] {
        samples += calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour, minute: 58)).map { [$0] } ?? []
      }
    case .calendar:
      // 2026-02-01 is a Sunday: a week of weekdays, then every month on
      // a two-digit day.
      for day in 1...7 { samples += calendar.date(from: DateComponents(year: 2026, month: 2, day: day)).map { [$0] } ?? [] }
      for month in 1...12 { samples += calendar.date(from: DateComponents(year: 2026, month: month, day: 28)).map { [$0] } ?? [] }
    }
    var size = CGSize.zero
    for date in samples {
      let lines = lines(widget, at: date, tile: tile, horizontal: horizontal)
      size.width = max(size.width, lines.map { string($0).size().width }.max() ?? 0)
      size.height = max(size.height, lines.map(height).reduce(0, +))
    }
    return CGSize(width: ceil(size.width), height: ceil(size.height))
  }

  /// The widget's slot along the clone: its text plus room on both sides,
  /// never shorter than an icon's.
  static func slotLength(_ widget: DockWidget, tile: CGFloat, horizontal: Bool) -> CGFloat {
    let size = maxSize(widget, tile: tile, horizontal: horizontal)
    return max(DockCloneLayout.slot(tile: tile), (horizontal ? size.width : size.height) + tile * 0.4)
  }

  /// Draws the lines centered in `rect`, faded while pressed.
  static func draw(_ widget: DockWidget, in rect: CGRect, tile: CGFloat, horizontal: Bool, pressed: Bool, now: Date = Date()) {
    let lines = lines(widget, at: now, tile: tile, horizontal: horizontal)
    let alpha: CGFloat = pressed ? 0.5 : 1
    var y = rect.midY + lines.map(height).reduce(0, +) / 2
    for line in lines {
      let color: NSColor = switch line.role {
      case .accent: .systemRed
      case .main: .labelColor
      case .minor: .secondaryLabelColor
      }
      let text = string(line, color: color.withAlphaComponent(color.alphaComponent * alpha))
      y -= height(line)
      // The line's box starts at its descender: its bottom goes at y.
      text.draw(at: CGPoint(x: rect.midX - text.size().width / 2, y: y))
    }
  }
}
