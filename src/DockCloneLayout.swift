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
    let thick = tile + 2 * pad

    var rects: [CGRect] = []
    let endPad = Self.endPadding(tile: tile)
    var along = endPad
    for item in items {
      let len = switch item.kind {
      case .separator: Self.separatorSlot(tile: tile)
      // Wider along a bottom clone, taller along a side one.
      case let .widget(widget): WidgetText.slotLength(widget, tile: tile, horizontal: horizontal)
      case .app where CardStyle.isCard(item, cards): cards!.length(tile: tile, horizontal: horizontal)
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
      let lead = CardStyle.spacing(tile: tile) / 2 + CardStyle.inset(tile: tile) + tile / 2
      if edge == .bottom {
        center.x = bounds.minX + lead
      } else {
        center.y = bounds.maxY - lead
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

  static func numberSize(tile: CGFloat) -> CGFloat { (tile * 0.56).rounded() }
  /// Inside a card, around its icon and number.
  static func inset(tile: CGFloat) -> CGFloat { (tile * 0.1).rounded() }
  /// Between the icon and its number, which belong together.
  static func inner(tile: CGFloat) -> CGFloat { (tile * 0.1).rounded() }
  /// Between neighboring cards, so each number clearly goes with one.
  static func spacing(tile: CGFloat) -> CGFloat { (tile * 0.2).rounded() }
  /// Names stay readable on small icons: never under 12 pt.
  static func titleSize(tile: CGFloat) -> CGFloat { max(12, (tile * 0.34).rounded()) }
  /// Names are cut to fit, so cards keep their length as titles change:
  /// about nine characters at least.
  static func titleWidth(tile: CGFloat) -> CGFloat { max(tile * 2.6, titleSize(tile: tile) * 9).rounded() }

  /// The card in an item's slot: centered across the bar, half the spacing
  /// to each neighbor along it.
  static func rect(in bounds: CGRect, tile: CGFloat, horizontal: Bool) -> CGRect {
    let half = spacing(tile: tile) / 2
    let thick = tile + 2 * inset(tile: tile)
    return horizontal
      ? CGRect(x: bounds.minX + half, y: bounds.midY - thick / 2, width: bounds.width - 2 * half, height: thick)
      : CGRect(x: bounds.midX - thick / 2, y: bounds.minY + half, width: thick, height: bounds.height - 2 * half)
  }

  /// Set off from the clone's glass by its fill, with a hairline edge.
  static func draw(_ card: CGRect, tile: CGFloat, fill: CGFloat, edge: CGFloat) {
    let shape = NSBezierPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), xRadius: tile * 0.24, yRadius: tile * 0.24)
    NSColor.labelColor.withAlphaComponent(fill).setFill()
    shape.fill()
    NSColor.labelColor.withAlphaComponent(edge).setStroke()
    shape.lineWidth = 1
    shape.stroke()
  }

  /// A card's slot along the clone: icon and number (then the name, on a
  /// bottom clone), the card's inset around them and half the spacing to
  /// each neighbor.
  func length(tile: CGFloat, horizontal: Bool) -> CGFloat {
    let content = tile + Self.inner(tile: tile) + Self.numberSize(tile: tile)
      + (horizontal && titles ? Self.inner(tile: tile) * 1.5 + Self.titleWidth(tile: tile) : 0)
    return content + 2 * Self.inset(tile: tile) + Self.spacing(tile: tile)
  }
}

/// AX and CoreGraphics use a top-left origin at the primary screen's top-left
/// corner; Cocoa uses bottom-left. Same flip both ways.
enum Coords {
  static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

  static func flip(_ r: CGRect) -> CGRect {
    CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
  }
}
