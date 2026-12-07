import Testing
@testable import dock_utils

struct WindowSlotsTests {
  @Test func appIconKeepsTheFirstWindowOthersGetSlots() {
    var s = WindowSlots()
    s.update([10, 20, 30])
    #expect(s.primary == 10)
    #expect(s.assigned == [20: 1, 30: 2])
  }

  @Test func oneWindowGetsNoIcon() {
    var s = WindowSlots()
    s.update([10])
    #expect(s.primary == 10)
    #expect(s.assigned.isEmpty)
  }

  @Test func slotsStayPutAndFreedOnesAreReused() {
    var s = WindowSlots()
    s.update([10, 20, 30])
    s.update([10, 30])
    #expect(s.assigned == [30: 2])
    s.update([40, 10, 30])
    #expect(s.assigned == [30: 2, 40: 1])
  }

  @Test func whenTheAppIconsWindowClosesAnotherGivesUpItsIcon() {
    var s = WindowSlots()
    s.update([10, 20, 30])
    s.update([20, 30])
    #expect(s.primary == 20)
    #expect(s.assigned == [30: 2])
  }

  @Test func removedIconsStayRemovedUntilTheWindowCloses() {
    var s = WindowSlots()
    s.update([10, 20, 30])
    s.suppress(20)
    s.update([10, 20, 30])
    #expect(s.assigned == [30: 2])
    s.update([10, 30])
    s.update([10, 30, 20])
    #expect(s.assigned[20] != nil)
  }

  @Test func noWindowsNoIcons() {
    var s = WindowSlots()
    s.update([10, 20])
    s.update([])
    #expect(s.primary == nil)
    #expect(s.assigned.isEmpty)
  }
}
