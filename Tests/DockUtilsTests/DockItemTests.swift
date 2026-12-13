import CoreGraphics
import Foundation
import Testing
@testable import dock_utils

struct DockItemTests {
  private func code(running: Bool = true, badge: String? = nil, window: CGWindowID? = nil, title: String = "Code") -> DockItem {
    DockItem(kind: .app, title: title, url: URL(fileURLWithPath: "/Applications/Code.app"),
             isRunning: running, badge: badge, frame: .zero, element: nil, window: window)
  }

  @Test func stateChangesKeepTheSlot() {
    // Launches, quits, unread counts and window titles update a clone's
    // views in place.
    #expect(code().sameSlot(as: code(running: false, badge: "2", title: "other")))
    #expect(!code().sameSlot(as: code(window: 7)))
  }

  @Test func onlyRunningStateAndBadgesChangeTheLook() {
    #expect(code().sameLook(as: code(title: "other")))
    #expect(!code().sameLook(as: code(running: false)))
    #expect(!code().sameLook(as: code(badge: "1")))
  }

  @Test func revealDelayFollowsTheDockWithinReason() {
    #expect(DockPrefs.revealDelay(nil) == DockPrefs.defaultRevealDelay)
    #expect(DockPrefs.revealDelay(0) == 0)
    #expect(DockPrefs.revealDelay(0.7) == 0.7)
    // A Dock hidden by hand (minutes) mustn't make the clones unreachable.
    #expect(DockPrefs.revealDelay(1000) == 2)
  }
}
