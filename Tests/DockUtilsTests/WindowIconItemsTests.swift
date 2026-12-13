import Foundation
import Testing
@testable import dock_utils

struct WindowIconItemsTests {
  private func app(_ name: String, running: Bool = true, badge: String? = nil) -> DockItem {
    DockItem(kind: .app, title: name, url: URL(fileURLWithPath: "/Applications/\(name).app"),
             isRunning: running, badge: badge, frame: .zero, element: nil)
  }

  private let code = "/Applications/Code.app"

  @Test func windowIconsFollowTheirApp() {
    let snapshot = DockSnapshot(items: [app("Finder"), app("Code", badge: "3"), app("Safari")])
    let out = WindowIcons.inserting([code: [
      .init(window: 7, slot: 1, title: "project-a"),
      .init(window: 9, slot: 2, title: nil),
    ]], into: snapshot)
    #expect(out.items.map(\.title) == ["Finder", "Code", "project-a", "Code 3", "Safari"])
    #expect(out.items.map(\.window) == [nil, nil, 7, 9, nil])
    // The unread count stays on the app's own icon.
    #expect(out.items[2].badge == nil)
    #expect(out.items[2].url == out.items[1].url)
  }

  @Test func shortcutNumbersCountWindowIcons() {
    let snapshot = DockSnapshot(items: [app("Code"), app("Notes", running: false), app("Safari")])
    let apps = WindowIcons.inserting([code: [.init(window: 7, slot: 1, title: "b")]], into: snapshot).runningApps
    #expect(apps.map(\.title) == ["Code", "b", "Safari"])
    #expect(apps.map(\.index) == [1, 2, 3])
    #expect(apps[1].window == 7)
  }

  @Test func noIconsLeavesTheDockAlone() {
    let snapshot = DockSnapshot(items: [app("Code"), app("Safari")])
    #expect(WindowIcons.inserting([:], into: snapshot) == snapshot)
    #expect(WindowIcons.inserting([code: []], into: snapshot) == snapshot)
  }
}
