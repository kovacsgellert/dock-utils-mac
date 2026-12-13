import Cocoa

/// Geometry of one Dock clone on one screen, in Cocoa (bottom-left origin)
/// global coordinates. Proportions follow the system Dock: a bar `tile + 2·pad`
/// thick, flush with the screen edge, centered along it unless the display's
/// placement puts it at one end.
struct DockCloneLayout: Equatable {
  let edge: DockEdge
  let tile: CGFloat
  /// Running apps on cards with their number (and name): always-visible
  /// badges. Nil: plain icons, numbered by the badge overlay.
  let cards: CardStyle?
  /// Panel frame while shown.
  let frame: CGRect
  /// Item rects in the panel's own coordinates (index-aligned with items).
  let itemRects: [CGRect]
  /// The band windows should keep clear of: the full screen length along
  /// the Dock's edge, as deep as the Dock, like `visibleFrame` does.
  let reserved: CGRect

  // Ratios measured on the macOS 26 Dock (36 pt icons: 56 pt thick bar,
  // 38 pt slots, 17 pt separator, ~3.5 pt at each end).
  /// Between icon and bar edge, across the bar.
  static func padding(tile: CGFloat) -> CGFloat { (tile * 0.28).rounded() }
  /// At each end of the bar, along it.
  static func endPadding(tile: CGFloat) -> CGFloat { tile * 0.096 }
  static func slot(tile: CGFloat) -> CGFloat { tile * 19 / 18 }
  static func separatorSlot(tile: CGFloat) -> CGFloat { tile * 0.475 }

  /// Room a card takes along the clone after its icon: the number (and
  /// name, on a bottom clone) beside it, or the number below it on a side
  /// clone.
  static func cardExtra(tile: CGFloat, _ style: CardStyle, horizontal: Bool) -> CGFloat {
    let gap = CardStyle.gap(tile: tile)
    let number = CardStyle.numberSize(tile: tile) + gap * 1.5
    return number + (horizontal && style.titles ? CardStyle.titleWidth(tile: tile) + gap : 0)
  }

  /// `edge` defaults to the real Dock's. `top` is where a side clone at the
  /// `.start` end stops, below the menu bar (defaults to the screen top).
  init(items: [DockItem], prefs: DockPrefs, screen: CGRect, edge: DockEdge? = nil, align: CloneAlign = .center,
       top: CGFloat? = nil, cards: CardStyle? = nil) {
    let edge = edge ?? prefs.edge
    self.edge = edge
    let tile = prefs.tileSize
    self.tile = tile
    self.cards = cards
    let pad = Self.padding(tile: tile)
    let horizontal = edge == .bottom
    let extra = cards.map { Self.cardExtra(tile: tile, $0, horizontal: horizontal) } ?? 0
    let thick = tile + 2 * pad

    var rects: [CGRect] = []
    let endPad = Self.endPadding(tile: tile)
    var along = endPad
    for item in items {
      let len = switch item.kind {
      case .separator: Self.separatorSlot(tile: tile)
      // Wider along a bottom clone, taller along a side one.
      case let .widget(widget): WidgetText.slotLength(widget, tile: tile, horizontal: horizontal)
      case .app where CardStyle.isCard(item, cards): Self.slot(tile: tile) + extra
      default: Self.slot(tile: tile)
      }
      rects.append(horizontal
        ? CGRect(x: along, y: 0, width: len, height: thick)
        : CGRect(x: 0, y: along, width: thick, height: len))
      along += len
    }
    let top = min(top ?? screen.maxY, screen.maxY)
    let room = horizontal ? screen.width : align == .start ? top - screen.minY : screen.height
    let length = min((along + endPad).rounded(), room)
    if !horizontal {
      // Cocoa y grows upward but Dock items run top to bottom.
      rects = rects.map { CGRect(x: $0.minX, y: length - $0.maxY, width: $0.width, height: $0.height) }
    }
    itemRects = rects

    // Where the bar starts along its edge (left end, or bottom end in Cocoa y).
    let x = switch align {
    case .start: screen.minX
    case .center: screen.midX - length / 2
    case .end: screen.maxX - length
    }
    let y = switch align {
    case .start: top - length
    case .center: screen.midY - length / 2
    case .end: screen.minY
    }
    switch edge {
    case .bottom:
      frame = CGRect(x: x, y: screen.minY, width: length, height: thick)
      reserved = CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: thick)
    case .left:
      frame = CGRect(x: screen.minX, y: y, width: thick, height: length)
      reserved = CGRect(x: screen.minX, y: screen.minY, width: thick, height: screen.height)
    case .right:
      frame = CGRect(x: screen.maxX - thick, y: y, width: thick, height: length)
      reserved = CGRect(x: screen.maxX - thick, y: screen.minY, width: thick, height: screen.height)
    }
  }

  /// Where an item's icon goes in its slot (the slot's own coordinates):
  /// centered, except on a card, which it leads: its number follows it to
  /// the right on a bottom clone, below it on a side one.
  func iconRect(in bounds: CGRect, item: DockItem) -> CGRect {
    var center = CGPoint(x: bounds.midX, y: bounds.midY)
    if CardStyle.isCard(item, cards) {
      if edge == .bottom {
        center.x = bounds.minX + Self.slot(tile: tile) / 2
      } else {
        center.y = bounds.maxY - Self.slot(tile: tile) / 2
      }
    }
    return CGRect(x: center.x - tile / 2, y: center.y - tile / 2, width: tile, height: tile)
  }

  /// The panel frame while auto-hidden: slid past the screen edge, with a
  /// 1 pt sliver left on screen so it stays on the right display.
  var hiddenFrame: CGRect {
    switch edge {
    case .bottom: return frame.offsetBy(dx: 0, dy: -(frame.height - 1))
    case .left: return frame.offsetBy(dx: -(frame.width - 1), dy: 0)
    case .right: return frame.offsetBy(dx: frame.width - 1, dy: 0)
    }
  }
}

/// Always-visible badges on the Dock clones: each running app's icon on
/// a card with its number beside it (below it on a side clone), and on a
/// bottom clone its name (or window title) too when `titles` is set.
struct CardStyle: Equatable {
  var titles: Bool

  /// Running apps and window icons: the items with shortcut numbers.
  static func isCard(_ item: DockItem, _ style: CardStyle?) -> Bool {
    style != nil && item.kind == .app && item.isRunning
  }

  static func numberSize(tile: CGFloat) -> CGFloat { (tile * 0.46).rounded() }
  static func gap(tile: CGFloat) -> CGFloat { tile * 0.16 }
  /// Names are cut to fit, so cards keep their length as titles change.
  static func titleWidth(tile: CGFloat) -> CGFloat { (tile * 2.6).rounded() }
}

/// AX and CoreGraphics use a top-left origin at the primary screen's top-left
/// corner; Cocoa uses bottom-left. Same flip both ways.
enum Coords {
  static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

  static func flip(_ r: CGRect) -> CGRect {
    CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
  }
}
