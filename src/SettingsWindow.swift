import Cocoa
import ApplicationServices
import ServiceManagement

/// Settings window, macOS System Settings style: toolbar tabs (General,
/// Shortcuts, Dock Clones, Icons & Widgets) with grouped boxes. The window
/// is as tall as the tallest tab. Always used from the main thread.
final class SettingsWindowController: NSWindowController, NSMenuDelegate, NSWindowDelegate {
  private var loginSwitch: NSSwitch!
  private var loginErrorLabel: NSTextField!
  /// One per tab, shown while Accessibility is missing.
  private var permissionBanners: [NSView] = []
  private var menubarSwitch: NSSwitch!
  private var alwaysSwitch: NSSwitch!
  private var titlesSwitch: NSSwitch!
  private var clonesSwitch: NSSwitch!
  private var keepClearSwitch: NSSwitch!
  private var replaceSwitch: NSSwitch!
  private var replaceNote: NSTextField!
  private let arrangement = DisplayArrangementView()
  private var themePopup: NSPopUpButton!
  private var delaySlider: NSSlider!
  private var delayLabel: NSTextField!
  private let tabs = SettingsTabViewController()
  private let windowAppsList = NSStackView()
  private var addAppPopup: NSPopUpButton!
  private var shownWindowApps: [String] = []
  private let widgetList = WidgetListView(width: SettingsWindowController.width - 40 - 28)
  private var widgetDisplayPopup: NSPopUpButton!
  private var widgetOwnSwitch: NSSwitch!
  private var weatherField: NSTextField!
  /// Focus, short break, long break.
  private var pomodoroPopups: [NSPopUpButton] = []
  /// The displays in the popup after All Displays, as listed.
  private var widgetDisplays: [(uuid: String, name: String)] = []
  /// The display whose widgets are shown; nil: every display's.
  private var widgetDisplay: String?

  static let itemsTab = "Icons & Widgets"

  /// Content width of every tab.
  private static let width: CGFloat = 460

  init() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.toolbarStyle = .preference
    super.init(window: window)
    window.delegate = self
    buildUI()
    window.contentViewController = tabs
    // Names the window in the clones' and the Dock's menus.
    window.title = "DockUtils Settings"
    tabs.fitWindow()
    window.center()
    // Opens where it was last left, like other apps' settings.
    window.setFrameAutosaveName("Settings")
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { fatalError() }

  static let shared = SettingsWindowController()

  // MARK: - Layout

  private func buildUI() {
    tabs.tabStyle = .toolbar
    tabs.addTabViewItem(tab("General", symbol: "gearshape", page: [permissionBanner()] + generalPage() + aboutPage()))
    tabs.addTabViewItem(tab("Shortcuts", symbol: "keyboard", page: [permissionBanner()] + shortcutsPage()))
    tabs.addTabViewItem(tab("Dock Clones", symbol: "rectangle.on.rectangle", page: [permissionBanner()] + clonesPage()))
    // What the clones show besides the Dock's own items.
    tabs.addTabViewItem(tab(Self.itemsTab, symbol: "square.grid.2x2", page: [permissionBanner()] + widgetsPage() + windowIconsPage()))

    refreshAll()
    NotificationCenter.default.addObserver(
      self, selector: #selector(refreshAccessibility),
      name: NSApplication.didBecomeActiveNotification, object: nil
    )
    // Live-update the permission row: the grant happens in System Settings.
    NotificationCenter.default.addObserver(
      self, selector: #selector(refreshAccessibility),
      name: .accessibilityChanged, object: nil
    )
    // The display map follows displays coming and going, the Dock moving
    // and hand edits of config.yml while the window is open.
    for name in [NSApplication.didChangeScreenParametersNotification, .dockSnapshotUpdated, .appConfigChanged, .dockReplacementChanged] {
      NotificationCenter.default.addObserver(self, selector: #selector(refreshArrangement), name: name, object: nil)
    }
    arrangement.onChange = { [weak self] uuid, name, placement in
      self?.placementChosen(uuid: uuid, name: name, placement: placement)
    }
  }

  private func generalPage() -> [NSView] {
    loginSwitch = NSSwitch()
    loginSwitch.target = self
    loginSwitch.action = #selector(loginToggled(_:))
    menubarSwitch = NSSwitch()
    menubarSwitch.target = self
    menubarSwitch.action = #selector(menubarToggled(_:))
    themePopup = NSPopUpButton()
    // Item i is AppAppearance.allCases[i].
    themePopup.addItems(withTitles: AppAppearance.allCases.map(\.label))
    themePopup.target = self
    themePopup.action = #selector(appearanceChanged(_:))
    let configButton = NSButton(title: "Open config.yml", target: self, action: #selector(openConfigFile(_:)))
    configButton.bezelStyle = .rounded
    configButton.toolTip = AppConfig.fileURL.path
    let general = section(title: "General", rows: [
      ("Start automatically when you log in", loginSwitch),
      ("Show menu bar icon", menubarSwitch),
      ("Appearance", themePopup),
      ("Settings file", configButton),
    ])

    loginErrorLabel = NSTextField(wrappingLabelWithString: "")
    loginErrorLabel.font = .systemFont(ofSize: 12)
    loginErrorLabel.textColor = .systemRed
    loginErrorLabel.preferredMaxLayoutWidth = Self.width - 40
    loginErrorLabel.isHidden = true

    // Quit: the only way out when the menu bar icon is hidden.
    let quitButton = NSButton(title: "Quit DockUtils", target: NSApp, action: #selector(NSApplication.terminate(_:)))
    quitButton.bezelStyle = .rounded
    return [general, loginErrorLabel, quitButton]
  }

  private func shortcutsPage() -> [NSView] {
    alwaysSwitch = NSSwitch()
    alwaysSwitch.target = self
    alwaysSwitch.action = #selector(alwaysToggled(_:))
    titlesSwitch = NSSwitch()
    titlesSwitch.target = self
    titlesSwitch.action = #selector(titlesToggled(_:))

    let delayRow = NSStackView()
    delayRow.orientation = .horizontal
    delayRow.alignment = .centerY
    delayRow.spacing = 8
    // Same row height as the switch/popup rows so the rhythm stays even.
    delayRow.heightAnchor.constraint(greaterThanOrEqualToConstant: 26).isActive = true
    delaySlider = NSSlider(value: 100, minValue: 0, maxValue: 500, target: self, action: #selector(delayChanged(_:)))
    // 25 ms steps; the label follows the knob while dragging.
    delaySlider.numberOfTickMarks = 21
    delaySlider.allowsTickMarkValuesOnly = true
    delaySlider.isContinuous = true
    delaySlider.translatesAutoresizingMaskIntoConstraints = false
    delaySlider.widthAnchor.constraint(equalToConstant: 130).isActive = true
    delayRow.addArrangedSubview(delaySlider)
    delayLabel = NSTextField(labelWithString: "")
    delayLabel.font = .systemFont(ofSize: 13)
    delayLabel.alignment = .right
    delayLabel.translatesAutoresizingMaskIntoConstraints = false
    delayLabel.widthAnchor.constraint(equalToConstant: 52).isActive = true
    delayRow.addArrangedSubview(delayLabel)

    return [
      hint("Hold Control+Option for numbered badges on your Dock icons, then press 1–9 or 0 to switch apps. Press again to cycle an app's windows."),
      section(title: "Badges", rows: [
        ("Badges always visible", alwaysSwitch),
        ("Show app names and window titles", titlesSwitch),
        ("Badge delay", delayRow),
      ]),
      hint("Always visible, they sit on the Dock's icons, and beside them on the Dock clones: each running app on a card with its number, and on bottom clones its name or window title if you choose."),
    ]
  }

  private func clonesPage() -> [NSView] {
    clonesSwitch = NSSwitch()
    clonesSwitch.target = self
    clonesSwitch.action = #selector(clonesToggled(_:))
    keepClearSwitch = NSSwitch()
    keepClearSwitch.target = self
    keepClearSwitch.action = #selector(keepClearToggled(_:))
    replaceSwitch = NSSwitch()
    replaceSwitch.target = self
    replaceSwitch.action = #selector(replaceToggled(_:))
    replaceNote = hint("", width: Self.width - 40 - 28)
    return [
      hint("A clone of the Dock on every display the real Dock isn't on, with the same apps, running indicators and badges. Zoomed and tiled windows stop at a clone's edge."),
      section(title: "Dock Clones", rows: [
        ("Show Dock clones on other displays", clonesSwitch),
        ("Keep windows clear of the clones", keepClearSwitch),
        ("Replace the macOS Dock", replaceSwitch),
        (nil, replaceNote),
      ]),
      section(title: "Position", rows: [
        (nil, arrangement),
        (nil, hint("Click near a display's bottom, left or right edge to put its clone there: toward either end, or centered. Click the middle of a display to make it follow the Dock or turn its clone off. Drag a clone's separator to resize it. Each display remembers its choices.", width: DisplayArrangementView.size.width)),
      ]),
    ]
  }

  private func windowIconsPage() -> [NSView] {
    windowAppsList.orientation = .vertical
    windowAppsList.alignment = .leading
    windowAppsList.spacing = 8
    addAppPopup = NSPopUpButton(frame: .zero, pullsDown: true)
    addAppPopup.menu?.delegate = self
    addAppPopup.addItem(withTitle: "Add App…")
    return [
      section(title: "Window Icons", rows: [
        (nil, windowAppsList),
        (nil, addAppPopup),
      ]),
      hint("Every window of these apps gets its own icon, right after the app's, with its own shortcut number. The app's icon stands for one window. Right-click a window's icon to close the window, or to take its icon away until it closes."),
    ]
  }

  private func widgetsPage() -> [NSView] {
    widgetDisplayPopup = NSPopUpButton()
    widgetDisplayPopup.target = self
    widgetDisplayPopup.action = #selector(widgetDisplayChosen(_:))
    widgetOwnSwitch = NSSwitch()
    widgetOwnSwitch.target = self
    widgetOwnSwitch.action = #selector(widgetOwnToggled(_:))
    widgetList.onChange = { [weak self] slots in self?.widgetsChosen(slots) }
    weatherField = NSTextField()
    weatherField.placeholderString = "Current location"
    weatherField.toolTip = "A city, such as Paris or Portland, Maine. Empty: where this Mac is"
    weatherField.target = self
    weatherField.action = #selector(weatherLocationChanged(_:))
    weatherField.cell?.sendsActionOnEndEditing = true
    weatherField.widthAnchor.constraint(equalToConstant: 200).isActive = true
    pomodoroPopups = ["Focus", "Short break", "Long break"].map { name in
      let popup = NSPopUpButton()
      popup.toolTip = "\(name), in minutes"
      popup.setAccessibilityLabel(name)
      popup.target = self
      popup.action = #selector(pomodoroChanged(_:))
      return popup
    }
    let pomodoroRow = NSStackView(views: pomodoroPopups)
    pomodoroRow.spacing = 6
    return [
      hint("What the Dock clones show besides the Dock's apps. Needs Dock clones."),
      section(title: "Widgets", rows: [
        ("Widgets for", widgetDisplayPopup),
        ("Different widgets on this display", widgetOwnSwitch),
        (nil, widgetList),
        ("Weather for", weatherField),
        ("Timer", pomodoroRow),
      ]),
      hint("After the clones' separator, top row first: the Dock's folders and Trash, the time and date, battery, CPU and memory use, the weather (by Open-Meteo.com) and a timer. Drag rows to change the order."),
    ]
  }

  /// The display popup, switch and list, for the chosen display.
  @MainActor
  private func updateWidgetsPane() {
    let config = AppConfig.shared
    let fresh = NSScreen.screens.compactMap { screen in screen.displayUUID.map { ($0, screen.localizedName) } }
    // Rebuilt only when displays come or go: this runs every second.
    if fresh.map(\.0) != widgetDisplays.map(\.uuid) || fresh.map(\.1) != widgetDisplays.map(\.name) {
      widgetDisplays = fresh.map { (uuid: $0.0, name: $0.1) }
      widgetDisplayPopup.removeAllItems()
      widgetDisplayPopup.addItem(withTitle: "All Displays")
      widgetDisplayPopup.menu?.addItem(.separator())
      for display in widgetDisplays {
        // Titles must differ: twin monitors get a number.
        var title = display.name
        var n = 2
        while widgetDisplayPopup.item(withTitle: title) != nil { title = "\(display.name) (\(n))"; n += 1 }
        widgetDisplayPopup.addItem(withTitle: title)
      }
    }
    if let uuid = widgetDisplay, !widgetDisplays.contains(where: { $0.uuid == uuid }) { widgetDisplay = nil }
    let index = widgetDisplay.flatMap { uuid in widgetDisplays.firstIndex { $0.uuid == uuid } }
    widgetDisplayPopup.selectItem(at: index.map { $0 + 2 } ?? 0)
    widgetDisplayPopup.isEnabled = config.dockClones
    let own = widgetDisplay.flatMap { config.cloneDisplays[$0]?.widgets } != nil
    // The switch's row: only for one display.
    if let row = widgetOwnSwitch.superview, row.isHidden != (widgetDisplay == nil) {
      row.isHidden = widgetDisplay == nil
      tabs.fitWindow()
    }
    widgetOwnSwitch.state = own ? .on : .off
    widgetOwnSwitch.isEnabled = config.dockClones
    let editable = config.dockClones && (widgetDisplay == nil || own)
    if widgetList.isEnabled != editable { widgetList.isEnabled = editable }
    widgetList.show(config.widgets(forDisplay: widgetDisplay))
    reloadWidgetOptions()
  }

  private func reloadWidgetOptions() {
    // Not under the user's typing.
    if weatherField.currentEditor() == nil { weatherField.stringValue = AppConfig.shared.weatherLocation }
    let lengths = AppConfig.shared.pomodoro
    let choices = [
      ("Focus", [15, 20, 25, 30, 45, 50, 60], lengths.focus),
      ("Break", [3, 5, 10, 15], lengths.shortBreak),
      ("Long", [10, 15, 20, 30], lengths.longBreak),
    ]
    for (popup, (name, offered, minutes)) in zip(pomodoroPopups, choices) {
      // A length set in config.yml is listed too.
      let all = Set(offered + [minutes]).sorted()
      if popup.itemArray.map(\.tag) != all {
        popup.removeAllItems()
        for m in all {
          popup.addItem(withTitle: "\(name) \(m)")
          popup.lastItem?.tag = m
        }
      }
      popup.selectItem(withTag: minutes)
    }
  }

  @objc private func weatherLocationChanged(_ sender: NSTextField) {
    // "#" would start a comment in config.yml.
    let place = sender.stringValue.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard place != AppConfig.shared.weatherLocation else { return }
    AppConfig.shared.weatherLocation = place
    AppConfig.shared.save()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  @objc private func pomodoroChanged(_: NSPopUpButton) {
    let minutes = pomodoroPopups.map { $0.selectedTag() }
    AppConfig.shared.pomodoro = .init(focus: minutes[0], shortBreak: minutes[1], longBreak: minutes[2])
    AppConfig.shared.save()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  @objc private func widgetDisplayChosen(_ sender: NSPopUpButton) {
    let i = sender.indexOfSelectedItem - 2
    widgetDisplay = widgetDisplays.indices.contains(i) ? widgetDisplays[i].uuid : nil
    MainActor.assumeIsolated { updateWidgetsPane() }
  }

  /// Its own list starts as every display's.
  @objc private func widgetOwnToggled(_ sender: NSSwitch) {
    guard let display = widgetDisplays.first(where: { $0.uuid == widgetDisplay }) else { return }
    let own = sender.state == .on
    MainActor.assumeIsolated {
      AppConfig.updateDisplay(display.uuid, name: display.name) { $0.widgets = own ? AppConfig.shared.dockClonesWidgets : nil }
      updateWidgetsPane()
    }
  }

  private func widgetsChosen(_ slots: [WidgetSlot]) {
    MainActor.assumeIsolated {
      if let display = widgetDisplays.first(where: { $0.uuid == widgetDisplay }) {
        AppConfig.updateDisplay(display.uuid, name: display.name) { $0.widgets = slots }
      } else {
        AppConfig.shared.dockClonesWidgets = slots
        AppConfig.shared.save()
        NotificationCenter.default.post(name: .appConfigChanged, object: nil)
      }
    }
  }

  /// One row per chosen app: icon, name and a remove button.
  private func reloadWindowApps() {
    for view in windowAppsList.arrangedSubviews { view.removeFromSuperview() }
    let ids = AppConfig.shared.windowIconApps
    shownWindowApps = ids
    if ids.isEmpty {
      let empty = NSTextField(labelWithString: "No apps yet")
      empty.font = .systemFont(ofSize: 13)
      empty.textColor = .secondaryLabelColor
      windowAppsList.addArrangedSubview(empty)
    }
    for id in ids {
      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
      let icon = NSImageView(image: url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        ?? NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil) ?? NSImage())
      icon.translatesAutoresizingMaskIntoConstraints = false
      icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
      icon.heightAnchor.constraint(equalToConstant: 20).isActive = true
      let name = NSTextField(labelWithString: url.map { Self.appName($0) } ?? id)
      name.font = .systemFont(ofSize: 13)
      name.toolTip = id
      let remove = NSButton(image: NSImage(systemSymbolName: "minus.circle", accessibilityDescription: "Remove") ?? NSImage(),
                            target: self, action: #selector(removeWindowApp(_:)))
      remove.isBordered = false
      remove.identifier = NSUserInterfaceItemIdentifier(id)
      remove.toolTip = "Remove"
      let row = NSStackView(views: [icon, name, NSView(), remove])
      row.orientation = .horizontal
      row.alignment = .centerY
      row.spacing = 8
      windowAppsList.addArrangedSubview(row)
      row.widthAnchor.constraint(equalToConstant: Self.width - 40 - 28).isActive = true
    }
  }

  private static func appName(_ url: URL) -> String {
    FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
  }

  /// The Add App menu: running apps not chosen yet, then Choose….
  func menuNeedsUpdate(_ menu: NSMenu) {
    guard menu == addAppPopup.menu else { return }
    while menu.items.count > 1 { menu.removeItem(at: 1) }
    let chosen = Set(AppConfig.shared.windowIconApps)
    let apps = NSWorkspace.shared.runningApplications.filter { app in
      guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return false }
      return !chosen.contains(id) && id != Bundle.main.bundleIdentifier
    }.sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
    for app in apps {
      guard let id = app.bundleIdentifier else { continue }
      let item = ActionMenuItem(app.localizedName ?? id) { [weak self] in self?.addWindowApp(id) }
      if let icon = app.icon?.copy() as? NSImage {
        icon.size = CGSize(width: 16, height: 16)
        item.image = icon
      }
      menu.addItem(item)
    }
    if !apps.isEmpty { menu.addItem(.separator()) }
    menu.addItem(ActionMenuItem("Choose…") { [weak self] in self?.chooseWindowApp() })
  }

  private func chooseWindowApp() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.prompt = "Add"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard let id = Bundle(url: url)?.bundleIdentifier else { return }
    addWindowApp(id)
  }

  private func addWindowApp(_ id: String) {
    guard !AppConfig.shared.windowIconApps.contains(id) else { return }
    AppConfig.shared.windowIconApps.append(id)
    AppConfig.shared.save()
    windowAppsChanged()
  }

  @objc private func removeWindowApp(_ sender: NSButton) {
    guard let id = sender.identifier?.rawValue else { return }
    AppConfig.shared.windowIconApps.removeAll { $0 == id }
    AppConfig.shared.save()
    windowAppsChanged()
  }

  private func windowAppsChanged() {
    reloadWindowApps()
    tabs.fitWindow()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  private func aboutPage() -> [NSView] {
    let header = NSStackView()
    header.orientation = .horizontal
    header.alignment = .centerY
    header.spacing = 12
    let iconView = NSImageView(image: NSApp.applicationIconImage)
    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      iconView.widthAnchor.constraint(equalToConstant: 64),
      iconView.heightAnchor.constraint(equalToConstant: 64),
    ])
    header.addArrangedSubview(iconView)
    let titleStack = NSStackView()
    titleStack.orientation = .vertical
    titleStack.alignment = .leading
    titleStack.spacing = 4
    let nameRow = NSStackView()
    nameRow.orientation = .horizontal
    nameRow.alignment = .lastBaseline
    nameRow.spacing = 8
    let title = NSTextField(labelWithString: "DockUtils")
    title.font = .systemFont(ofSize: 16, weight: .semibold)
    nameRow.addArrangedSubview(title)
    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
      let versionLabel = NSTextField(labelWithString: version)
      versionLabel.font = .systemFont(ofSize: 12)
      versionLabel.textColor = .secondaryLabelColor
      nameRow.addArrangedSubview(versionLabel)
    }
    titleStack.addArrangedSubview(nameRow)
    let aboutName = NSTextField(labelWithString: "Made by Gellért Kovács")
    aboutName.font = .systemFont(ofSize: 12)
    aboutName.textColor = .secondaryLabelColor
    titleStack.addArrangedSubview(aboutName)
    let repoURL = URL(string: "https://github.com/kovacsgellert/dock-utils-mac")!
    let repoLink = NSTextField(wrappingLabelWithString: "")
    repoLink.isEditable = false
    repoLink.isSelectable = true
    repoLink.attributedStringValue = NSAttributedString(
      string: "github.com/kovacsgellert/dock-utils-mac",
      attributes: [.link: repoURL, .font: NSFont.systemFont(ofSize: 12)]
    )
    // Selectable fields don't always fire links on single click — belt and braces.
    repoLink.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(openRepo(_:))))
    titleStack.addArrangedSubview(repoLink)
    header.addArrangedSubview(titleStack)
    return [section(title: "About", rows: [(nil, header)])]
  }

  /// One tab: its views stacked top to bottom at the window's width.
  private func tab(_ label: String, symbol: String, page views: [NSView]) -> NSTabViewItem {
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 14
    stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
    stack.translatesAutoresizingMaskIntoConstraints = false
    let page = NSViewController()
    page.view = NSView()
    page.view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: page.view.topAnchor),
      stack.leadingAnchor.constraint(equalTo: page.view.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: page.view.trailingAnchor),
      // Pinned to the top; shorter tabs leave room below.
      stack.bottomAnchor.constraint(lessThanOrEqualTo: page.view.bottomAnchor),
      stack.widthAnchor.constraint(equalToConstant: Self.width),
    ])
    // Groups span the full width, so every box in a tab lines up.
    for view in views where view.identifier == Self.sectionID {
      view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
    }
    page.title = label
    let item = NSTabViewItem(viewController: page)
    item.label = label
    item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    return item
  }

  /// Shown at the top of every tab while Accessibility is missing: badges
  /// and clones do nothing without it, and nothing else would say so.
  private func permissionBanner() -> NSView {
    let icon = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Warning") ?? NSImage())
    icon.contentTintColor = .systemOrange
    icon.setContentHuggingPriority(.required, for: .horizontal)
    let text = NSTextField(wrappingLabelWithString: "DockUtils needs Accessibility access. Until it's allowed, badges, shortcuts and Dock clones don't work.")
    text.font = .systemFont(ofSize: 12)
    text.preferredMaxLayoutWidth = Self.width - 40 - 28 - 30
    let button = NSButton(title: "Open System Settings…", target: self, action: #selector(openAccessibilitySettings(_:)))
    button.bezelStyle = .rounded
    let column = NSStackView(views: [text, button])
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 8
    let row = NSStackView(views: [icon, column])
    row.orientation = .horizontal
    row.alignment = .top
    row.spacing = 10
    row.translatesAutoresizingMaskIntoConstraints = false
    let box = GroupBoxView(fill: NSColor.systemOrange.withAlphaComponent(0.15))
    box.translatesAutoresizingMaskIntoConstraints = false
    box.addSubview(row)
    NSLayoutConstraint.activate([
      row.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
      row.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
      row.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -14),
      row.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
    ])
    // Full width, like the sections (see tab()).
    box.identifier = Self.sectionID
    permissionBanners.append(box)
    return box
  }

  /// Secondary explanatory text at the top of a tab.
  private func hint(_ text: String, width: CGFloat = SettingsWindowController.width - 40) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .systemFont(ofSize: 12)
    field.textColor = .secondaryLabelColor
    // Bound the unwrapped intrinsic width, otherwise the stack overflows.
    field.preferredMaxLayoutWidth = width
    return field
  }

  private static let sectionID = NSUserInterfaceItemIdentifier("section")

  /// Caption + rounded group with label/control rows (nil label = full-width row).
  private func section(title: String, rows: [(String?, NSView)]) -> NSView {
    let wrap = NSStackView()
    wrap.orientation = .vertical
    wrap.alignment = .leading
    wrap.spacing = 6
    wrap.translatesAutoresizingMaskIntoConstraints = false
    let caption = NSTextField(labelWithString: title)
    caption.font = .systemFont(ofSize: 13, weight: .semibold)
    caption.textColor = .secondaryLabelColor
    wrap.addArrangedSubview(caption)

    let boxView = GroupBoxView(fill: .controlBackgroundColor)
    boxView.translatesAutoresizingMaskIntoConstraints = false
    let inner = NSStackView()
    inner.orientation = .vertical
    inner.spacing = 12
    inner.translatesAutoresizingMaskIntoConstraints = false
    for (label, control) in rows {
      if let label {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        let l = NSTextField(labelWithString: label)
        l.font = .systemFont(ofSize: 13)
        l.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        row.addArrangedSubview(l)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)
        row.addArrangedSubview(control)
        inner.addArrangedSubview(row)
      } else {
        // Leading-aligned like the labels (the stack centers by default).
        let row = NSStackView(views: [control, NSView()])
        row.orientation = .horizontal
        inner.addArrangedSubview(row)
      }
    }
    boxView.addSubview(inner)
    NSLayoutConstraint.activate([
      inner.topAnchor.constraint(equalTo: boxView.topAnchor, constant: 12),
      inner.leadingAnchor.constraint(equalTo: boxView.leadingAnchor, constant: 14),
      inner.trailingAnchor.constraint(equalTo: boxView.trailingAnchor, constant: -14),
      inner.bottomAnchor.constraint(equalTo: boxView.bottomAnchor, constant: -12),
    ])
    wrap.addArrangedSubview(boxView)
    boxView.widthAnchor.constraint(equalTo: wrap.widthAnchor).isActive = true
    wrap.identifier = Self.sectionID
    return wrap
  }

  // MARK: - Behavior

  func show() {
    refreshAll()
    // The app is a menu-bar agent (LSUIElement), without a Dock icon. While
    // Settings is open it's a regular app: in the Dock, on the clones and in
    // Command+Tab, so the window can be found again behind others.
    NSApp.setActivationPolicy(.regular)
    // Ordering the window front while the app is inactive parks it *behind*
    // the frontmost app's windows: activate first.
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }

  /// Closed: a menu-bar agent again.
  func windowWillClose(_: Notification) {
    NSApp.setActivationPolicy(.accessory)
  }

  @objc func showFromMenu(_: Any?) {
    show()
  }

  /// Open on the Widgets tab, showing a display's widgets (nil: every
  /// display's).
  func showWidgets(display uuid: String?) {
    widgetDisplay = uuid
    show(tab: Self.itemsTab)
  }

  /// Open on one tab, by its label.
  func show(tab label: String) {
    if let index = tabs.tabViewItems.firstIndex(where: { $0.label == label }) {
      tabs.selectedTabViewItemIndex = index
    }
    show()
  }

  private func refreshAll() {
    // Re-read config.yml: hand/script edits show up on next open.
    AppConfig.shared.reload()
    // Dev builds can't own the login item (see loginToggled): show the
    // switch disabled rather than a meaningless state.
    loginSwitch.isEnabled = DockUtils.isAppBundle
    loginSwitch.toolTip = DockUtils.isAppBundle ? nil : "Start-at-login is managed by the installed DockUtils.app, not dev builds."
    loginSwitch.state = LaunchAtLogin.isEnabled ? .on : .off
    menubarSwitch.state = AppConfig.shared.showMenuBarIcon ? .on : .off
    alwaysSwitch.state = AppConfig.shared.badgesAlwaysVisible ? .on : .off
    titlesSwitch.state = AppConfig.shared.badgesShowTitles ? .on : .off
    clonesSwitch.state = AppConfig.shared.dockClones ? .on : .off
    keepClearSwitch.state = AppConfig.shared.dockClonesKeepWindowsClear ? .on : .off
    replaceSwitch.state = AppConfig.shared.dockClonesReplaceDock ? .on : .off
    updateClonesEnabled()
    MainActor.assumeIsolated { arrangement.reload() }
    reloadWindowApps()
    themePopup.selectItem(at: AppAppearance.allCases.firstIndex(of: AppAppearance.current) ?? 0)
    delaySlider.doubleValue = Double(AppConfig.shared.badgeDelayMs)
    delayLabel.stringValue = "\(AppConfig.shared.badgeDelayMs) ms"
    updateDelayEnabled()
    loginErrorLabel.isHidden = true
    if DockUtils.isAppBundle, LaunchAtLogin.needsApproval { showLoginNeedsApproval() }
    refreshAccessibility()
  }

  /// Switched off under Login Items in System Settings: only the user can
  /// allow it again there.
  private func showLoginNeedsApproval() {
    loginErrorLabel.stringValue = "DockUtils is turned off in System Settings → General → Login Items. Turn it on there to start at login."
    loginErrorLabel.isHidden = false
    tabs.fitWindow()
  }

  @objc private func loginToggled(_ sender: NSSwitch) {
    // Dev builds run as a bare binary: toggling here would register that
    // throwaway binary (or unregister the installed app) at login.
    guard DockUtils.isAppBundle else {
      sender.state = .off
      loginErrorLabel.stringValue = "Start-at-login is managed by the installed DockUtils.app, not dev builds."
      loginErrorLabel.isHidden = false
      tabs.fitWindow()
      return
    }
    loginErrorLabel.isHidden = true
    do {
      try LaunchAtLogin.setEnabled(sender.state == .on)
      AppConfig.shared.startAtLogin = sender.state == .on
      AppConfig.shared.save()
      NotificationCenter.default.post(name: .appConfigChanged, object: nil)
      if sender.state == .on, LaunchAtLogin.needsApproval {
        sender.state = .off
        showLoginNeedsApproval()
        SMAppService.openSystemSettingsLoginItems()
      }
    } catch {
      loginErrorLabel.stringValue = "Couldn't change login item: \(error.localizedDescription)"
      loginErrorLabel.isHidden = false
      tabs.fitWindow()
      sender.state = LaunchAtLogin.isEnabled ? .on : .off
    }
  }

  @objc private func menubarToggled(_ sender: NSSwitch) {
    AppConfig.shared.showMenuBarIcon = sender.state == .on
    AppConfig.shared.save()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  @objc private func refreshAccessibility() {
    let granted = AXIsProcessTrusted()
    for banner in permissionBanners { banner.isHidden = granted }
    tabs.fitWindow()
  }

  @objc private func openAccessibilitySettings(_: NSButton) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
  }

  @objc private func openConfigFile(_: NSButton) {
    let url = AppConfig.fileURL
    // A fresh Mac has no app for .yml files: fall back to TextEdit.
    if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
      NSWorkspace.shared.open(url)
    } else if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
      NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
    }
  }

  @objc private func openRepo(_: NSGestureRecognizer) {
    NSWorkspace.shared.open(URL(string: "https://github.com/kovacsgellert/dock-utils-mac")!)
  }

  @objc private func appearanceChanged(_ sender: NSPopUpButton) {
    guard AppAppearance.allCases.indices.contains(sender.indexOfSelectedItem) else { return }
    AppAppearance.current = AppAppearance.allCases[sender.indexOfSelectedItem]
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  @objc private func alwaysToggled(_ sender: NSSwitch) {
    AppConfig.shared.badgesAlwaysVisible = sender.state == .on
    AppConfig.shared.save()
    updateDelayEnabled()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  @objc private func titlesToggled(_ sender: NSSwitch) {
    AppConfig.shared.badgesShowTitles = sender.state == .on
    AppConfig.shared.save()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  @objc private func clonesToggled(_ sender: NSSwitch) {
    AppConfig.shared.dockClones = sender.state == .on
    AppConfig.shared.save()
    updateClonesEnabled()
    updateDelayEnabled()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  /// Clone options only matter while clones are on.
  private func updateClonesEnabled() {
    keepClearSwitch.isEnabled = AppConfig.shared.dockClones
    replaceSwitch.isEnabled = AppConfig.shared.dockClones
    arrangement.isEnabled = AppConfig.shared.dockClones
    MainActor.assumeIsolated { updateWidgetsPane() }
    updateReplaceNote()
  }

  /// How to get the Dock back, or why it came back by itself.
  private func updateReplaceNote() {
    let old = replaceNote.stringValue
    let reason = MainActor.assumeIsolated { DockReplacement.shared.interruption }
    if let reason, AppConfig.shared.dockClones, AppConfig.shared.dockClonesReplaceDock {
      replaceNote.stringValue = reason + " Turn this off and on again to replace it."
      replaceNote.textColor = .systemOrange
    } else {
      replaceNote.stringValue = "Hides the macOS Dock and puts a clone on its display too. It comes back when you turn this off or quit DockUtils, and if DockUtils crashes. Press Command+Option+D to bring it back anytime."
      replaceNote.textColor = .secondaryLabelColor
    }
    if replaceNote.stringValue != old { tabs.fitWindow() }
  }

  @objc private func refreshArrangement() {
    guard window?.isVisible == true else { return }
    // Hand edits of config.yml are already reloaded into AppConfig.shared.
    // (The menu bar's Bring Back the macOS Dock turns replacing off.)
    replaceSwitch.state = AppConfig.shared.dockClonesReplaceDock ? .on : .off
    updateClonesEnabled()
    if shownWindowApps != AppConfig.shared.windowIconApps {
      reloadWindowApps()
      tabs.fitWindow()
    }
    MainActor.assumeIsolated { arrangement.reload() }
  }

  /// Following the Dock is what unknown displays get, so it's stored as
  /// forgetting the display.
  private func placementChosen(uuid: String, name: String, placement: ClonePlacement) {
    // A resized clone keeps its size and widgets wherever it goes.
    MainActor.assumeIsolated { AppConfig.updateDisplay(uuid, name: name) { $0.placement = placement } }
  }


  @objc private func replaceToggled(_ sender: NSSwitch) {
    AppConfig.shared.dockClonesReplaceDock = sender.state == .on
    AppConfig.shared.save()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  @objc private func keepClearToggled(_ sender: NSSwitch) {
    AppConfig.shared.dockClonesKeepWindowsClear = sender.state == .on
    AppConfig.shared.save()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }

  /// The hold-to-show delay is meaningless with persistent minis on
  /// screen; names only show on their cards.
  private func updateDelayEnabled() {
    titlesSwitch.isEnabled = AppConfig.shared.badgesAlwaysVisible && AppConfig.shared.dockClones
    let enabled = !AppConfig.shared.badgesAlwaysVisible
    delaySlider.isEnabled = enabled
    delayLabel.textColor = enabled ? .labelColor : .disabledControlTextColor
  }

  @objc private func delayChanged(_ sender: NSSlider) {
    let ms = Int(sender.doubleValue.rounded()).clamped(0, 500)
    delayLabel.stringValue = "\(ms) ms"
    // Save once the knob is let go, not at every step of a drag.
    guard NSApp.currentEvent?.type != .leftMouseDragged else { return }
    AppConfig.shared.badgeDelayMs = ms
    AppConfig.shared.save()
    NotificationCenter.default.post(name: .appConfigChanged, object: nil)
  }
}

/// Rounded settings group whose fill tracks light/dark appearance.
/// (Resolving a dynamic NSColor to CGColor once would freeze the
/// creation-time appearance — this re-resolves on every change.)
private final class GroupBoxView: NSView {
  private let fill: NSColor

  init(fill: NSColor) {
    self.fill = fill
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    refresh()
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { fatalError() }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  private func refresh() {
    // cgColor resolves against the current drawing appearance.
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.backgroundColor = fill.cgColor
    }
  }
}

/// Toolbar tabs in a window of constant size: tall enough for the tallest
/// tab, so switching tabs never resizes it (shorter tabs top-aligned).
final class SettingsTabViewController: NSTabViewController {
  /// Size the window for the tallest tab. Called again when a tab's content
  /// changes height (e.g. the permission banner or an error row comes or goes).
  func fitWindow() {
    guard let window = view.window else { return }
    let pages = tabViewItems.compactMap { $0.viewController?.view }
    for page in pages { page.layoutSubtreeIfNeeded() }
    let needed = CGSize(
      width: pages.map(\.fittingSize.width).max() ?? 0,
      height: pages.map(\.fittingSize.height).max() ?? 0
    )
    let current = window.contentRect(forFrameRect: window.frame).size
    guard needed != current else { return }
    for item in tabViewItems { item.viewController?.preferredContentSize = needed }
    let frame = window.frameRect(forContentRect: CGRect(origin: .zero, size: needed))
    let old = window.frame
    // Keep the top edge in place.
    window.setFrame(CGRect(x: old.minX, y: old.maxY - frame.height, width: frame.width, height: frame.height), display: true)
  }
}
