import CoreGraphics
import Testing
@testable import dock_utils

struct FullscreenCoverTests {
  private typealias Window = FullscreenSpaces.ScreenWindow
  private let main = CGRect(x: 0, y: 0, width: 1800, height: 1169)
  private let second = CGRect(x: -41, y: -1080, width: 1920, height: 1080)

  private func covered(_ windows: [Window]) -> [CGDirectDisplayID] {
    FullscreenSpaces.covering(windows: windows, screens: [(1, main), (2, second)]).keys.sorted()
  }

  @Test func aWindowOverTheWholeDisplayCoversIt() {
    #expect(covered([Window(pid: 7, frame: main)]) == [1])
    #expect(covered([Window(pid: 7, frame: second), Window(pid: 8, frame: main)]) == [1, 2])
  }

  @Test func aWindowBelowTheMenuBarDoesNot() {
    #expect(covered([Window(pid: 7, frame: CGRect(x: 0, y: 39, width: 1800, height: 1130))]).isEmpty)
  }

  @Test func anotherAppsWindowInFrontUncoversOnlyItsDisplay() {
    let front = Window(pid: 9, frame: CGRect(x: 300, y: 200, width: 800, height: 600))
    #expect(covered([front, Window(pid: 7, frame: main), Window(pid: 7, frame: second)]) == [2])
    #expect(covered([Window(pid: 7, frame: main), front]) == [1])
  }

  @Test func controlsPanelsAndInvisibleWindowsInFrontDoNotCount() {
    let own = Window(pid: 7, frame: CGRect(x: 658, y: 936, width: 483, height: 184))
    let floating = Window(pid: 9, frame: CGRect(x: 100, y: 100, width: 400, height: 300), layer: 3)
    let invisible = Window(pid: 9, frame: CGRect(x: 0, y: 0, width: 900, height: 900), alpha: 0)
    #expect(covered([own, floating, invisible, Window(pid: 7, frame: main)]) == [1])
  }

  @Test func invisibleAndDockLevelWindowsCoverNothing() {
    #expect(covered([Window(pid: 7, frame: main, alpha: 0), Window(pid: 8, frame: main, layer: 25)]).isEmpty)
  }
}
