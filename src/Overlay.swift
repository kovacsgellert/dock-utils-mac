import Cocoa

private final class GlassBadgeView: NSVisualEffectView {
  init(diameter: CGFloat, text: String, dark: Bool, weight: NSFont.Weight = .semibold) {
    super.init(frame: CGRect(origin: .zero, size: CGSize(width: diameter, height: diameter)))
    // Dark: translucent-dark glass; light: frosted-light glass.
    material = dark ? .hudWindow : .popover
    blendingMode = .behindWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = diameter / 2
    layer?.masksToBounds = true
    layer?.borderColor = NSColor.white.withAlphaComponent(dark ? 0.5 : 0.7).cgColor
    layer?.borderWidth = 1

    // Top-down specular gloss: the "liquid" cue.
    let gloss = CAGradientLayer()
    gloss.colors = [
      NSColor.white.withAlphaComponent(dark ? 0.28 : 0.5).cgColor,
      NSColor.white.withAlphaComponent(0.0).cgColor,
    ]
    gloss.startPoint = CGPoint(x: 0.5, y: 0.0)
    gloss.endPoint = CGPoint(x: 0.5, y: 1.0)
    gloss.frame = bounds
    gloss.cornerRadius = diameter / 2
    layer?.addSublayer(gloss)

    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: (diameter * 0.53).rounded(), weight: weight)
    label.textColor = dark ? .white : .black
    label.alignment = .center
    // Vertically true-center: NSTextField doesn't center text within an
    // oversized frame, so center the field itself (intrinsic height) instead.
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: centerXAnchor),
      label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 0.5),
    ])
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { fatalError() }
}

private extension NSShadow {
  func withConfigured(color: NSColor, blur: CGFloat, offset: CGSize) -> NSShadow {
    let s = NSShadow()
    s.shadowColor = color
    s.shadowBlurRadius = blur
    s.shadowOffset = offset
    return s
  }
}

/// Badge presentation style.
enum BadgeStyle {
  /// Option-hold: large badges beside icons, toward the screen center.
  case hold
  /// Always-visible: small badges inset in the icon's top-left corner,
  /// fully inside the Dock perimeter.
  case persistent
}

/// Floating number badges beside Dock icons, on the real Dock and on the
/// Dock clones.
@MainActor
final class OverlayManager {
  /// Reused from one show to the next; the first `shownCount` are on screen.
  private var panels: [NSPanel] = []
  private var shownCount = 0
  /// What the panels currently show (nil = hidden). Lets the watcher tell
  /// a hold overlay apart from persistent mini-badges.
  private(set) var styleShown: BadgeStyle?
  private static let holdSize: CGFloat = 28
  private static let persistentSize: CGFloat = 23
  /// Inset of persistent badges from the icon corner (keeps them on the icon).
  private static let cornerInset: CGFloat = 2
  private static let gap: CGFloat = 8

  /// Show badges for `apps`, replacing whatever is shown. Panels already
  /// on screen move in place; only newly shown ones fade in.
  func show(apps: [DockApp], style: BadgeStyle = .hold) {
    // Only 1–9 and 0 have keys: an 11th app would repeat the 1st's number.
    let apps = apps.filter { $0.index <= 10 }
    let dark = AppAppearance.isDark
    let diameter = style == .hold ? Self.holdSize : Self.persistentSize
    // Window icons are only on the clones.
    let icons = apps.filter { $0.window == nil }.map { (app: $0, icon: Coords.flip($0.frame)) }
    // The real Dock's display, which needn't be the main one. Badges go on
    // the side of its edge facing the screen center.
    let dockRect = icons.map(\.icon).reduce(CGRect.null) { $0.union($1) }
    guard let screen = NSScreen.containing(dockRect) else { hide(); return }
    let edge = DockPrefs.read().edge
    // The real Dock's inner (screen-center-facing) edge on a side Dock:
    // where visibleFrame begins or ends (nil when auto-hidden, as it then
    // reserves nothing). Not needed at the bottom: its item frames already
    // reach the bar's top.
    let visible = screen.visibleFrame
    let dockInner: CGFloat? = switch edge {
    case .left: visible.minX > screen.frame.minX ? visible.minX : nil
    case .right: visible.maxX < screen.frame.maxX ? visible.maxX : nil
    case .bottom: nil
    }
    // None on a Dock the clones replace (it's hidden), nor over a
    // full-screen app, where the real Dock hides.
    let fullscreen = NSScreen.screens.filter(FullscreenSpaces.shared.contains)
    var targets = DockReplacement.shared.isReplacing ? []
      : icons.map { (app: $0.app, icon: $0.icon, edge: edge, dockInner: dockInner) }
    targets.removeAll { target in
      fullscreen.contains { $0.frame.contains(CGPoint(x: target.icon.midX, y: target.icon.midY)) }
    }
    // Same numbers on the Dock clones that are showing (over a full-screen
    // app too, once revealed). Always-visible ones are the clones' own:
    // on cards beside the icons.
    for app in apps where style == .hold {
      for clone in DockClones.shared.icons(of: app) {
        let inner = switch clone.edge {
        case .bottom: clone.dock.maxY
        case .left: clone.dock.maxX
        case .right: clone.dock.minX
        }
        targets.append((app, clone.frame, clone.edge, inner))
      }
    }

    for (i, (app, icon, edge, dockInner)) in targets.enumerated() {
      let origin = Self.badgeOrigin(for: icon, edge: edge, dockInner: dockInner, diameter: diameter, style: style)
      if i == panels.count { panels.append(Self.makePanel()) }
      let panel = panels[i]
      panel.setFrame(CGRect(origin: origin, size: CGSize(width: diameter, height: diameter)), display: false)
      panel.hasShadow = style == .hold
      // Always-visible ones are small: bolder, to read at a glance.
      panel.contentView = GlassBadgeView(diameter: diameter, text: "\(app.index % 10)", dark: dark,
                                         weight: style == .persistent ? .bold : .semibold)
      guard i >= shownCount else { continue }
      panel.alphaValue = 0
      panel.orderFrontRegardless()
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.12
        panel.animator().alphaValue = 1
      }
    }
    for panel in panels[targets.count..<max(shownCount, targets.count)] { panel.orderOut(nil) }
    shownCount = targets.count
    styleShown = style
  }

  func hide() {
    for p in panels[..<shownCount] { p.orderOut(nil) }
    shownCount = 0
    styleShown = nil
  }

  private static func makePanel() -> NSPanel {
    let panel = NSPanel(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    // Above the Dock, its clones and the menu bar; below menus, so a Dock
    // or clone menu isn't drawn under the badges.
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
    panel.canHide = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    return panel
  }

  /// Where a badge goes for an icon (Cocoa coordinates): beside it toward
  /// the screen center while holding Option, on its corner when persistent.
  /// `dockInner` is the Dock's screen-center-facing edge (x on a side Dock,
  /// y at the bottom), when known.
  static func badgeOrigin(for icon: CGRect, edge: DockEdge, dockInner: CGFloat?, diameter: CGFloat, style: BadgeStyle) -> CGPoint {
    switch style {
    case .persistent:
      // A corner of the icon, inset so the badge sits on the icon, inside
      // the Dock perimeter: top-left with the Dock at the bottom, clear of
      // the app's own count badge on the top right; on a side Dock the
      // bottom corner facing the screen center. Either way pushed toward
      // the Dock's inner edge as far as still fits inside the Dock.
      guard edge != .bottom else {
        // 1 pt inside the Dock's top; without it, the icon frame's top
        // (the real Dock's item frames already reach the bar's top).
        let top = dockInner.map { $0 - 1 } ?? icon.maxY - cornerInset
        return CGPoint(x: icon.minX + cornerInset, y: top - diameter)
      }
      // The Dock's item frames are wider than the icon: use the square
      // in their middle so the badge lands on the icon's corner.
      let s = min(icon.width, icon.height)
      let square = CGRect(x: icon.midX - s / 2, y: icon.midY - s / 2, width: s, height: s)
      // 1 pt inside the Dock's border; without a known edge, slightly over
      // the icon's.
      if edge == .left {
        let right = dockInner.map { $0 - 1 } ?? square.maxX + 2
        return CGPoint(x: right - diameter, y: square.minY + cornerInset)
      }
      let left = dockInner.map { $0 + 1 } ?? square.minX - 2
      return CGPoint(x: left, y: square.minY + cornerInset)
    case .hold:
      switch edge {
      case .right: // Dock on right -> badges to the left, vertically centered
        return CGPoint(x: icon.minX - gap - diameter, y: icon.midY - diameter / 2)
      case .left: // Dock on left -> badges to the right
        return CGPoint(x: icon.maxX + gap, y: icon.midY - diameter / 2)
      case .bottom: // Dock on bottom -> badges above
        return CGPoint(x: icon.midX - diameter / 2, y: icon.maxY + gap)
      }
    }
  }
}
