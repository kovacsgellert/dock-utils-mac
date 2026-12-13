import CoreGraphics
import Foundation
import Testing
@testable import dock_utils

struct WidgetSlotsTests {
  private func item(_ kind: DockItemKind, _ title: String) -> DockItem {
    DockItem(kind: kind, title: title, url: nil, isRunning: kind == .app, badge: nil, frame: .zero, element: nil)
  }

  private var dock: DockSnapshot {
    DockSnapshot(items: [item(.app, "Safari"), item(.separator, ""), item(.folder, "Downloads"), item(.trash, "Trash")])
  }

  @Test func defaultsAreTheDocksOwnRightSide() {
    #expect(dock.withWidgets(WidgetSlot.defaults).items.map(\.title) == dock.items.map(\.title))
  }

  @Test func chosenOrderAfterTheSeparator() {
    let out = dock.withWidgets([.clock, .trash, .calendar, .folders])
    #expect(out.items.map(\.title) == ["Safari", "", "Clock", "Trash", "Calendar", "Downloads"])
    #expect(out.items[2].kind == .widget(.clock))
    // Widgets aren't apps: no shortcut numbers.
    #expect(out.runningApps.map(\.title) == ["Safari"])
  }

  @Test func nothingChosenLeavesNoSeparator() {
    #expect(dock.withWidgets([]).items.map(\.title) == ["Safari"])
  }

  @Test func recentAppsSectionStays() {
    let snapshot = DockSnapshot(items: [item(.app, "Safari"), item(.separator, ""), item(.app, "Recent"), item(.separator, ""), item(.trash, "Trash")])
    #expect(snapshot.withWidgets([.calendar]).items.map(\.title) == ["Safari", "", "Recent", "", "Calendar"])
  }

  @Test func widgetsAreLongerThanAnIconAlongTheClone() {
    let icon = DockCloneLayout.slot(tile: 48)
    for widget in [DockWidget.clock, .calendar] {
      // Wider on a bottom clone, taller on a side one.
      #expect(WidgetText.slotLength(widget, tile: 48, horizontal: true) > icon * 1.3)
      #expect(WidgetText.slotLength(widget, tile: 48, horizontal: false) > icon)
      // Side clones fit the text across their width.
      #expect(WidgetText.maxSize(widget, tile: 48, horizontal: false).width < 48 + 2 * DockCloneLayout.padding(tile: 48))
    }
  }

  @Test func layoutGivesWidgetsTheirLength() {
    let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    let items = [item(.app, "Safari"), DockItem.separator, DockItem.widget(.clock)]
    for edge in [DockEdge.bottom, .left] {
      let layout = DockCloneLayout(items: items, prefs: DockPrefs(edge: edge, tileSize: 48), screen: screen)
      let along: (CGRect) -> CGFloat = { edge == .bottom ? $0.width : $0.height }
      #expect(along(layout.itemRects[2]) == WidgetText.slotLength(.clock, tile: 48, horizontal: edge == .bottom))
      #expect(along(layout.itemRects[2]) > along(layout.itemRects[0]))
    }
  }

  @Test func unknownWidgetsInConfigAreSkipped() {
    let (config, _) = AppConfig.decode("dock_clones_widgets: clock, weather, trash\n")
    #expect(config.dockClonesWidgets == [.clock, .trash])
    let (empty, _) = AppConfig.decode("dock_clones_widgets:\n")
    #expect(empty.dockClonesWidgets.isEmpty)
  }
}
