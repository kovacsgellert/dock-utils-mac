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
    for widget in [DockWidget.clock, .calendar, .battery, .cpu, .memory, .weather, .timer] {
      // Wider on a bottom clone, taller on a side one.
      #expect(WidgetText.slotLength(widget, tile: 48, horizontal: true) > icon * 1.3)
      #expect(WidgetText.slotLength(widget, tile: 48, horizontal: false) > icon)
      // The widest face fits on its card, with room around it.
      for horizontal in [true, false] {
        let length = WidgetText.slotLength(widget, tile: 48, horizontal: horizontal)
        let thick = 48 + 2 * DockCloneLayout.padding(tile: 48)
        let slot = CGRect(x: 0, y: 0, width: horizontal ? length : thick, height: horizontal ? thick : length)
        let card = CardStyle.rect(in: slot, tile: 48, horizontal: horizontal)
        let face = WidgetText.maxSize(widget, tile: 48, horizontal: horizontal)
        #expect(face.width <= card.width - 48 * 0.1)
        #expect(face.height <= card.height)
      }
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

  @Test func batteryOnlyWithABattery() {
    #expect(dock.withWidgets([.battery, .cpu], hasBattery: true).items.map(\.title) == ["Safari", "", "Battery", "CPU"])
    #expect(dock.withWidgets([.battery, .cpu], hasBattery: false).items.map(\.title) == ["Safari", "", "CPU"])
  }

  @Test func calendarIsOneLineAlongABottomClone() {
    let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 13))!
    let lines = WidgetText.lines(.calendar, WidgetReadings(date: date), tile: 48, horizontal: true)
    #expect(lines.count == 1)
    #expect(lines[0].count == 2)
    #expect(WidgetText.lines(.calendar, WidgetReadings(date: date), tile: 48, horizontal: false).count == 3)
  }

  @Test func readingsShowAsPercentages() {
    let r = WidgetReadings(cpu: 0.123, memoryBytes: (75, 100))
    for (widget, expected) in [(DockWidget.cpu, WidgetText.percent(0.123)), (.memory, WidgetText.percent(0.75))] {
      guard case let .text(text, _, _) = WidgetText.lines(widget, r, tile: 48, horizontal: true)[0].last! else {
        Issue.record("no value"); continue
      }
      #expect(text == expected)
    }
    #expect(WidgetText.percent(nil) == "–")
  }

  @Test func unknownWidgetsInConfigAreSkipped() {
    let (config, _) = AppConfig.decode("dock_clones_widgets: clock, stocks, trash\n")
    #expect(config.dockClonesWidgets == [.clock, .trash])
    let (empty, _) = AppConfig.decode("dock_clones_widgets:\n")
    #expect(empty.dockClonesWidgets.isEmpty)
  }

  @Test func displaysCanHaveTheirOwnWidgets() {
    let (config, _) = AppConfig.decode("""
      dock_clones_widgets: folders, trash
      dock_clones_display_aaaa: bottom, widgets clock calendar trash  # LG
      dock_clones_display_bbbb: left-end, size 40, widgets none
      dock_clones_display_cccc: right, widgets cpu, memory, stocks
      dock_clones_display_dddd: right
      """)
    #expect(config.widgets(forDisplay: "aaaa") == [.clock, .calendar, .trash])
    #expect(config.widgets(forDisplay: "bbbb") == [])
    #expect(config.cloneDisplays["bbbb"]?.tileSize == 40)
    // A list that went on after commas; unknown names skipped.
    #expect(config.widgets(forDisplay: "cccc") == [.cpu, .memory])
    #expect(config.widgets(forDisplay: "dddd") == [.folders, .trash])
    #expect(config.widgets(forDisplay: nil) == [.folders, .trash])
  }

  @Test func ownWidgetsRoundTrip() {
    var config = AppConfig()
    config.cloneDisplays = [
      "aaaa": CloneDisplay(placement: .followDock, name: "LG", widgets: [.battery, .clock]),
      "bbbb": CloneDisplay(placement: .edge(.left, .start), tileSize: 36, widgets: []),
    ]
    let text = config.encode(updating: nil)
    #expect(text.contains("\ndock_clones_display_aaaa: follow, widgets battery clock  # LG\n"))
    #expect(text.contains("\ndock_clones_display_bbbb: left-start, size 36, widgets none\n"))
    #expect(AppConfig.decode(text).config.cloneDisplays == config.cloneDisplays)
    #expect(!CloneDisplay(placement: .followDock, widgets: []).isDefault)
  }
}
