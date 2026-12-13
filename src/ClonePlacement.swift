import Cocoa

/// Where a Dock clone goes along its edge. Start is the left end of a
/// bottom clone and the top end of a side one (where Dock items begin).
enum CloneAlign: String, CaseIterable {
  case start, center, end
}

/// Where the clone goes on one display, remembered per display in
/// config.yml (see `AppConfig.cloneDisplays`).
enum ClonePlacement: Equatable {
  /// The real Dock's edge, centered: what unknown displays get.
  case followDock
  /// No clone on this display.
  case off
  case edge(DockEdge, CloneAlign)

  /// As written in config.yml: `follow`, `off`, `bottom`, `left-start`,
  /// `right-end`… (a bare edge is centered).
  var configValue: String {
    switch self {
    case .followDock: return "follow"
    case .off: return "off"
    case let .edge(edge, align): return align == .center ? edge.rawValue : "\(edge.rawValue)-\(align.rawValue)"
    }
  }

  init?(configValue raw: String) {
    let parts = raw.lowercased().split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
    switch parts.first {
    case "follow" where parts.count == 1: self = .followDock
    case "off" where parts.count == 1: self = .off
    default:
      guard let edge = parts.first.flatMap(DockEdge.init(rawValue:)),
            let align = parts.count == 2 ? CloneAlign(rawValue: parts[1]) : .center
      else { return nil }
      self = .edge(edge, align)
    }
  }
}

/// A display's remembered placement, icon size and widgets, with its
/// name for the comment in config.yml (so the file says which display a
/// UUID is).
struct CloneDisplay: Equatable {
  var placement: ClonePlacement
  var name = ""
  /// Icon size in points, set by dragging the clone's separator; nil
  /// follows the Dock's.
  var tileSize: CGFloat?
  /// What its clone shows after the separator; nil: the same as every
  /// display (`dock_clones_widgets`).
  var widgets: [WidgetSlot]?

  static let tileRange: ClosedRange<CGFloat> = 16...128

  /// Nothing to remember: placed, sized and filled like the rest.
  var isDefault: Bool { placement == .followDock && tileSize == nil && widgets == nil }

  /// As written in config.yml: the placement, then `size <points>` when
  /// resized and `widgets <names>` when it has its own, comma-separated
  /// (`bottom-end, size 40`, `follow, widgets clock calendar trash`).
  var configValue: String {
    var parts = [placement.configValue]
    if let tileSize { parts.append("size \(Int(tileSize))") }
    if let widgets { parts.append("widgets " + (widgets.isEmpty ? "none" : widgets.map(\.rawValue).joined(separator: " "))) }
    return parts.joined(separator: ", ")
  }

  init(placement: ClonePlacement, name: String = "", tileSize: CGFloat? = nil, widgets: [WidgetSlot]? = nil) {
    self.placement = placement
    self.name = name
    self.tileSize = tileSize
    self.widgets = widgets
  }

  /// Nil when the placement or an option is invalid. Unknown widget
  /// names are skipped, as in `dock_clones_widgets`.
  init?(configValue raw: String, name: String) {
    let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let first = parts.first, let placement = ClonePlacement(configValue: first) else { return nil }
    self.init(placement: placement, name: name)
    var names: [String]?
    for part in parts.dropFirst() {
      let words = part.lowercased().split(separator: " ").map(String.init)
      switch words.first {
      case "size":
        guard words.count == 2, let points = Double(words[1]) else { return nil }
        tileSize = CGFloat(points).clamped(Self.tileRange.lowerBound, Self.tileRange.upperBound)
      case "widgets":
        names = Array(words.dropFirst())
      default:
        // `widgets clock, calendar`: the list went on after a comma.
        guard names != nil else { return nil }
        names! += words
      }
    }
    if let names { widgets = names == ["none"] ? [] : WidgetSlot.parse(names) }
  }
}

extension NSScreen {
  /// Stable across reconnects and reboots, unlike `displayID`; lowercased,
  /// as config.yml keys are. Identical monitors that report no serial
  /// number share one.
  var displayUUID: String? {
    guard let id = displayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
    return (CFUUIDCreateString(nil, uuid) as String).lowercased()
  }
}
