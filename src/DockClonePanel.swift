import Cocoa

/// One Dock clone: a borderless panel at the Dock's window level on one screen.
@MainActor
final class DockClonePanel {
  private(set) var layout: DockCloneLayout
  private(set) var isRevealed = true
  /// What it shows, index-aligned with `layout.itemRects`.
  private(set) var items: [DockItem] = []
  private let panel: NSPanel
  private let bubble = TitleBubble()
  /// Index-aligned with the items (separators included).
  private var itemViews: [NSView] = []
  private let onClick: (DockItem) -> Void
  /// Pointer entered (true) or left (false) the clone.
  var onPointer: ((Bool) -> Void)?
  /// The right-click menu for an item.
  var menuFor: ((DockItem) -> NSMenu?)?
  /// Files dropped on an app or the Trash.
  var onDrop: (([URL], DockItem) -> Void)?
  /// The separator being dragged to resize the clone.
  var onResize: ((CloneResize) -> Void)?

  init(layout: DockCloneLayout, items: [DockItem], onClick: @escaping (DockItem) -> Void) {
    self.layout = layout
    self.onClick = onClick
    panel = NSPanel(
      contentRect: layout.frame,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    // Same level as the real Dock: above normal and floating windows,
    // below menus and the menu bar.
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.becomesKeyOnlyIfNeeded = true
    // Every Space, full-screen ones included (auto-hidden there, like the
    // real Dock; see DockClones), and left in place by Mission Control.
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    updateAppearance()
    update(layout: layout, items: items)
    panel.orderFrontRegardless()
  }

  /// Same items in the same places (only running state, badges, titles
  /// or Dock elements changed, as with every launch, quit and unread
  /// count): the views are updated in place, so hover, presses and an open
  /// menu carry on. Anything else builds the clone anew.
  func update(layout: DockCloneLayout, items: [DockItem]) {
    let sameSlots = layout == self.layout && itemViews.count == items.count
      && zip(itemViews, items).allSatisfy { view, item in
        if let view = view as? DockItemView { return view.item.sameSlot(as: item) }
        return item.kind == .separator
      }
    self.layout = layout
    self.items = items
    let numbers = Self.numbers(items)
    if sameSlots, panel.contentView != nil {
      for (i, (view, item)) in zip(itemViews, items).enumerated() {
        guard let view = view as? DockItemView else { continue }
        view.item = item
        view.number = numbers[i]
      }
      return
    }
    // Its item view is about to go, and with it the pointer-left event.
    bubble.hide()
    let root = PointerView(frame: CGRect(origin: .zero, size: layout.frame.size))
    root.onPointer = { [weak self] inside in self?.onPointer?(inside) }
    root.addSubview(Self.background(size: layout.frame.size, tile: layout.tile))
    itemViews = zip(items, layout.itemRects).enumerated().map { i, pair in
      let (item, rect) = pair
      guard item.kind != .separator else { return separatorView(item, frame: rect) }
      let view = itemView(item, frame: rect)
      view.number = numbers[i]
      return view
    }
    // Separators under the items, whose badges may overlap them.
    for view in itemViews.sorted(by: { ($0 is SeparatorView ? 0 : 1) < ($1 is SeparatorView ? 0 : 1) }) {
      root.addSubview(view)
    }
    panel.contentView = root
    panel.setFrame(isRevealed ? layout.frame : layout.hiddenFrame, display: true)
  }

  /// Each running app's shortcut number (1–9, then 0 for the 10th), as
  /// `DockSnapshot.runningApps` counts them; nil for the rest.
  static func numbers(_ items: [DockItem]) -> [Int?] {
    var next = 1
    return items.map { item in
      guard item.kind == .app, item.isRunning else { return nil }
      defer { next += 1 }
      return next <= 10 ? next % 10 : nil
    }
  }

  /// The view's handlers read its current item: it changes in place.
  private func itemView(_ item: DockItem, frame: CGRect) -> DockItemView {
    let view = DockItemView(frame: frame, item: item, layout: layout)
    view.onClick = { [weak self, unowned view] in
      self?.bubble.hide()
      self?.onClick(view.item)
    }
    view.onHover = { [weak self, unowned view] inside in
      guard let self else { return }
      guard inside else { return self.bubble.hide() }
      // A widget's label says what it shows now.
      var title = view.item.title
      if case let .widget(widget) = view.item.kind { title = widget.hoverTitle(.now(for: widget)) }
      self.bubble.show(title, over: self.screenRect(of: view), edge: self.layout.edge)
    }
    view.menuProvider = { [weak self, unowned view] in
      self?.bubble.hide()
      return self?.menuFor?(view.item)
    }
    if item.kind == .app || item.kind == .trash {
      view.onDrop = { [weak self, unowned view] urls in self?.onDrop?(urls, view.item) }
    }
    return view
  }

  private func separatorView(_ item: DockItem, frame: CGRect) -> SeparatorView {
    let view = SeparatorView(frame: frame, edge: layout.edge, tile: layout.tile)
    view.onResize = { [weak self] phase in self?.onResize?(phase) }
    view.menuProvider = { [weak self] in
      self?.bubble.hide()
      return self?.menuFor?(item)
    }
    return view
  }

  func setRevealed(_ revealed: Bool, animated: Bool = true) {
    guard revealed != isRevealed else { return }
    isRevealed = revealed
    if !revealed { bubble.hide() }
    let target = revealed ? layout.frame : layout.hiddenFrame
    guard animated else { panel.setFrame(target, display: true); return }
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.18
      panel.animator().setFrame(target, display: true)
    }
  }

  /// Match the system's light/dark setting, like the real Dock.
  func updateAppearance() {
    panel.appearance = AppAppearance.systemAppearance
  }

  func close() {
    bubble.hide()
    panel.orderOut(nil)
  }

  private func screenRect(of view: NSView) -> CGRect {
    panel.convertToScreen(view.convert(view.bounds, to: nil))
  }

  private static func background(size: CGSize, tile: CGFloat) -> NSView {
    let radius = (tile * 0.45).rounded()
    let view: NSView
    if #available(macOS 26, *) {
      let glass = NSGlassEffectView(frame: CGRect(origin: .zero, size: size))
      glass.cornerRadius = radius
      view = glass
    } else {
      let blur = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
      blur.material = .hudWindow
      blur.blendingMode = .behindWindow
      blur.state = .active
      blur.wantsLayer = true
      blur.layer?.cornerRadius = radius
      blur.layer?.masksToBounds = true
      blur.layer?.borderWidth = 0.5
      blur.layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
      view = blur
    }
    view.autoresizingMask = [.width, .height]
    return view
  }
}

/// Reports the pointer entering and leaving the whole clone.
private final class PointerView: NSView {
  var onPointer: ((Bool) -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    addTrackingArea(NSTrackingArea(
      rect: .zero,
      options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self
    ))
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { fatalError() }

  override func mouseEntered(with _: NSEvent) { onPointer?(true) }
  override func mouseExited(with _: NSEvent) { onPointer?(false) }
}

private final class DockItemView: NSView {
  var onClick: (() -> Void)?
  var onHover: ((Bool) -> Void)?
  var menuProvider: (() -> NSMenu?)?
  /// Accepts dropped files when set.
  var onDrop: (([URL]) -> Void)? {
    didSet { onDrop == nil ? unregisterDraggedTypes() : registerForDraggedTypes([.fileURL]) }
  }
  var item: DockItem {
    didSet { if !item.sameLook(as: oldValue) || item.title != oldValue.title { needsDisplay = true } }
  }
  /// Its shortcut number, drawn on its card.
  var number: Int? {
    didSet { if number != oldValue { needsDisplay = true } }
  }
  private let layout: DockCloneLayout
  private let edge: DockEdge
  private let tile: CGFloat
  private var pressed = false { didSet { needsDisplay = true } }

  init(frame: CGRect, item: DockItem, layout: DockCloneLayout) {
    self.item = item
    self.layout = layout
    edge = layout.edge
    tile = layout.tile
    super.init(frame: frame)
    addTrackingArea(NSTrackingArea(
      rect: .zero,
      options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self
    ))
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { fatalError() }

  override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

  /// Redraws a widget as what it shows changes.
  private var ticker: Timer?
  private var clockObservers: [NSObjectProtocol] = []

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    restartTicker()
    for observer in clockObservers {
      NotificationCenter.default.removeObserver(observer)
      NSWorkspace.shared.notificationCenter.removeObserver(observer)
    }
    clockObservers = []
    guard window != nil, case .widget = item.kind else { return }
    // The clock jumps on wake, on a time or time zone change, at midnight.
    let jump: @MainActor (Notification) -> Void = { [weak self] _ in self?.restartTicker() }
    for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged] {
      clockObservers.append(NotificationCenter.default.observeOnMain(name, jump))
    }
    clockObservers.append(NSWorkspace.shared.notificationCenter.observeOnMain(NSWorkspace.didWakeNotification, jump))
  }

  /// A redraw now, then on every minute.
  private func restartTicker() {
    ticker?.invalidate()
    ticker = nil
    guard window != nil, case let .widget(widget) = item.kind else { return }
    needsDisplay = true
    let interval = widget.redrawInterval
    let next = Date(timeIntervalSinceReferenceDate: (Date().timeIntervalSinceReferenceDate / interval).rounded(.up) * interval)
    let timer = Timer(fire: next, interval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.needsDisplay = true }
    }
    timer.tolerance = 0.2
    RunLoop.main.add(timer, forMode: .common)
    ticker = timer
  }

  override func draw(_: NSRect) {
    if case let .widget(widget) = item.kind {
      WidgetText.draw(widget, in: bounds, tile: tile, horizontal: edge == .bottom, pressed: pressed)
      return
    }
    let icon = layout.iconRect(in: bounds, item: item)
    if let cards = layout.cards, CardStyle.isCard(item, cards) { drawCard(cards, icon: icon) }
    IconCache.icon(for: item).draw(in: icon, from: .zero, operation: .sourceOver, fraction: pressed ? 0.6 : 1)
    if let badge = item.badge { drawBadge(badge, icon: icon) }
    guard item.isRunning else { return }
    // Running indicator: a small dot between the icon and the screen edge.
    let d: CGFloat = max(3, (tile * 0.1).rounded())
    let gap = (DockCloneLayout.padding(tile: tile) - d) / 2
    let center: CGPoint
    switch edge {
    case .bottom: center = CGPoint(x: icon.midX, y: gap + d / 2)
    case .left: center = CGPoint(x: gap + d / 2, y: icon.midY)
    case .right: center = CGPoint(x: bounds.maxX - gap - d / 2, y: icon.midY)
    }
    NSColor.labelColor.withAlphaComponent(0.8).setFill()
    NSBezierPath(ovalIn: CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)).fill()
  }

  /// Always-visible badges: a card behind the icon, with the shortcut
  /// number beside it (below it on a side clone), then on a bottom clone
  /// the app's name or the window's title.
  private func drawCard(_ style: CardStyle, icon: CGRect) {
    let inset = CardStyle.inset(tile: tile)
    let half = CardStyle.spacing(tile: tile) / 2
    let horizontal = edge == .bottom
    let card = horizontal
      ? CGRect(x: bounds.minX + half, y: icon.minY - inset, width: bounds.width - 2 * half, height: tile + 2 * inset)
      : CGRect(x: icon.minX - inset, y: bounds.minY + half, width: tile + 2 * inset, height: bounds.height - 2 * half)
    // Clearly set off from the clone's glass, with a hairline edge.
    let shape = NSBezierPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), xRadius: tile * 0.24, yRadius: tile * 0.24)
    NSColor.labelColor.withAlphaComponent(pressed ? 0.26 : 0.16).setFill()
    shape.fill()
    NSColor.labelColor.withAlphaComponent(0.18).setStroke()
    shape.lineWidth = 1
    shape.stroke()

    let inner = CardStyle.inner(tile: tile)
    let d = CardStyle.numberSize(tile: tile)
    let circle = horizontal
      ? CGRect(x: icon.maxX + inner, y: icon.midY - d / 2, width: d, height: d)
      : CGRect(x: icon.midX - d / 2, y: icon.minY - inner - d, width: d, height: d)
    if let number {
      NSColor.labelColor.withAlphaComponent(0.85).setFill()
      NSBezierPath(ovalIn: circle).fill()
      let text = NSAttributedString(string: "\(number)", attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: (d * 0.62).rounded(), weight: .semibold),
        .foregroundColor: NSColor.windowBackgroundColor,
      ])
      let size = text.size()
      text.draw(at: CGPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2))
    }
    guard horizontal, style.titles, !item.title.isEmpty else { return }
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingTail
    let title = NSAttributedString(string: item.title, attributes: [
      .font: NSFont.systemFont(ofSize: CardStyle.titleSize(tile: tile), weight: .medium),
      .foregroundColor: NSColor.labelColor.withAlphaComponent(pressed ? 0.6 : 1),
      .paragraphStyle: paragraph,
    ])
    let height = title.size().height
    title.draw(with: CGRect(x: circle.maxX + inner * 1.5, y: icon.midY - height / 2, width: CardStyle.titleWidth(tile: tile), height: height),
               options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
  }

  /// Red count pill on the icon's top-right corner, like the Dock's.
  private func drawBadge(_ text: String, icon: CGRect) {
    let height = (tile * 0.42).rounded()
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: height * 0.68, weight: .medium),
      .foregroundColor: NSColor.white,
    ]
    let label = NSAttributedString(string: text, attributes: attrs)
    let size = label.size()
    let width = max(height, size.width + height * 0.5)
    let pill = CGRect(x: min(icon.maxX - width * 0.8, bounds.maxX - width), y: icon.maxY - height * 0.8, width: width, height: height)
    NSColor.systemRed.setFill()
    NSBezierPath(roundedRect: pill, xRadius: height / 2, yRadius: height / 2).fill()
    label.draw(at: CGPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2))
  }

  override func mouseDown(with event: NSEvent) {
    if event.modifierFlags.contains(.control) { return showMenu() }
    pressed = true
  }

  override func mouseUp(with event: NSEvent) {
    pressed = false
    if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
  }

  override func mouseEntered(with _: NSEvent) { onHover?(true) }
  override func mouseExited(with _: NSEvent) { onHover?(false) }

  override func rightMouseDown(with _: NSEvent) { showMenu() }

  private func showMenu() {
    if let menu = menuProvider?() { popUpBesideBar(menu, from: self, edge: edge) }
  }

  // MARK: Dropping files

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard onDrop != nil, !Self.fileURLs(sender).isEmpty else { return [] }
    pressed = true
    return item.kind == .trash ? .move : .copy
  }

  override func draggingExited(_: NSDraggingInfo?) { pressed = false }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    pressed = false
    let urls = Self.fileURLs(sender)
    guard let onDrop, !urls.isEmpty else { return false }
    onDrop(urls)
    return true
  }

  private static func fileURLs(_ info: NSDraggingInfo) -> [URL] {
    info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
  }
}

/// A menu item that runs a closure.
final class ActionMenuItem: NSMenuItem {
  private let handler: () -> Void

  init(_ title: String, _ handler: @escaping () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(run), keyEquivalent: "")
    target = self
  }

  @available(*, unavailable)
  required init(coder _: NSCoder) { fatalError() }

  @objc private func run() { handler() }
}

/// A drag on a clone's separator, as on the Dock's: the pointer's
/// distance from the screen edge over where it started.
enum CloneResize {
  case began, changed(scale: CGFloat), ended
}

private final class SeparatorView: NSView {
  var menuProvider: (() -> NSMenu?)?
  var onResize: ((CloneResize) -> Void)?
  private let edge: DockEdge
  private let tile: CGFloat

  init(frame: CGRect, edge: DockEdge, tile: CGFloat) {
    self.edge = edge
    self.tile = tile
    super.init(frame: frame)
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self
    ))
  }

  private var resizeCursor: NSCursor { edge == .bottom ? .resizeUpDown : .resizeLeftRight }

  // The app is rarely active: set the cursor on every move, not through
  // cursor rects, which only key windows get.
  override func mouseEntered(with _: NSEvent) { resizeCursor.set() }
  override func mouseMoved(with _: NSEvent) { resizeCursor.set() }
  override func mouseExited(with _: NSEvent) { NSCursor.arrow.set() }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { fatalError() }

  override func draw(_: NSRect) {
    NSColor.labelColor.withAlphaComponent(0.25).setFill()
    let len = tile * 0.85
    let line = edge == .bottom
      ? CGRect(x: bounds.midX - 0.5, y: bounds.midY - len / 2, width: 1, height: len)
      : CGRect(x: bounds.midX - len / 2, y: bounds.midY - 0.5, width: len, height: 1)
    line.fill()
  }

  /// Tracks the drag here rather than in mouseDragged: the clone is rebuilt
  /// at every new size, and this view with it.
  override func mouseDown(with event: NSEvent) {
    if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
    guard let onResize, let window else { return }
    let frame = window.frame
    let outer = switch edge {
    case .bottom: frame.minY
    case .left: frame.minX
    case .right: frame.maxX
    }
    func distance() -> CGFloat {
      let p = NSEvent.mouseLocation
      return switch edge {
      case .bottom: p.y - outer
      case .left: p.x - outer
      case .right: outer - p.x
      }
    }
    // Not from right at the edge: a tiny start would make every move huge.
    let start = max(distance(), (edge == .bottom ? bounds.height : bounds.width) * 0.25)
    var began = false
    while let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true),
          next.type == .leftMouseDragged {
      if !began { began = true; onResize(.began) }
      resizeCursor.set()
      onResize(.changed(scale: max(distance(), 1) / start))
    }
    if began { onResize(.ended) }
  }

  override func rightMouseDown(with _: NSEvent) {
    if let menu = menuProvider?() { popUpBesideBar(menu, from: self, edge: edge) }
  }
}

/// Pops an item's menu up beside the bar, centered on the item, as the
/// Dock does, rather than at the pointer over the bar.
@MainActor
private func popUpBesideBar(_ menu: NSMenu, from view: NSView, edge: DockEdge) {
  let gap: CGFloat = 8
  // `size` counts Option alternates as rows of their own (hidden or not),
  // though they only replace their item: measure without them.
  let alternates = menu.items.enumerated().filter { $0.element.isAlternate }
  for (_, item) in alternates { menu.removeItem(item) }
  let size = menu.size
  for (i, item) in alternates { menu.insertItem(item, at: i) }
  let b = view.bounds
  // Where the menu's top-left corner goes, in the view's coordinates.
  let corner = switch edge {
  case .bottom: CGPoint(x: b.midX - size.width / 2, y: b.maxY + gap + size.height)
  case .left: CGPoint(x: b.maxX + gap, y: b.midY + size.height / 2)
  case .right: CGPoint(x: b.minX - gap - size.width, y: b.midY + size.height / 2)
  }
  menu.popUp(positioning: nil, at: corner, in: view)
}

/// The app-name label the Dock shows while hovering an icon.
@MainActor
private final class TitleBubble {
  private var panel: NSPanel?

  func show(_ text: String, over item: CGRect, edge: DockEdge) {
    hide()
    guard !text.isEmpty else { return }
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: 13)
    label.textColor = .labelColor
    let size = label.fittingSize
    let box = CGSize(width: size.width + 20, height: size.height + 8)
    let gap: CGFloat = 8
    let origin: CGPoint
    switch edge {
    case .bottom: origin = CGPoint(x: item.midX - box.width / 2, y: item.maxY + gap)
    case .left: origin = CGPoint(x: item.maxX + gap, y: item.midY - box.height / 2)
    case .right: origin = CGPoint(x: item.minX - gap - box.width, y: item.midY - box.height / 2)
    }
    let p = NSPanel(contentRect: CGRect(origin: origin, size: box), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.ignoresMouseEvents = true
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    p.appearance = AppAppearance.systemAppearance
    let bg = NSVisualEffectView(frame: CGRect(origin: .zero, size: box))
    bg.material = .toolTip
    bg.state = .active
    bg.wantsLayer = true
    bg.layer?.cornerRadius = box.height / 2
    bg.layer?.masksToBounds = true
    label.frame = CGRect(x: 10, y: 4, width: size.width, height: size.height)
    bg.addSubview(label)
    p.contentView = bg
    p.orderFrontRegardless()
    panel = p
  }

  func hide() {
    panel?.orderOut(nil)
    panel = nil
  }
}

@MainActor
enum IconCache {
  private static var cache: [String: NSImage] = [:]

  static func icon(for item: DockItem) -> NSImage {
    if item.kind == .trash {
      // The Trash item's URL doesn't distinguish empty from full.
      let full = (try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/.Trash"))?.contains { $0 != ".DS_Store" } ?? false
      return NSImage(named: full ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage()
    }
    let key = item.url?.path ?? item.title
    if let hit = cache[key] { return hit }
    let image = item.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
      ?? NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil) ?? NSImage()
    cache[key] = image
    return image
  }
}
