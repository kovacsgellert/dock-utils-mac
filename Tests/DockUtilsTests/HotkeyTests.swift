import CoreGraphics
import Testing
@testable import dock_utils

@MainActor
struct HotkeyTests {
  /// A modifier key going down or up, as the event tap sees it: the
  /// flags held after the change.
  private func flags(_ held: CGEventFlags, key: CGKeyCode) -> CGEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)!
    event.type = .flagsChanged
    event.flags = held
    return event
  }

  private func press(_ events: [CGEvent], on hotkey: HotkeyManager) -> [Bool] {
    let proxy = OpaquePointer(bitPattern: 1)!
    return events.map { event in
      _ = hotkey.handle(proxy: proxy, type: .flagsChanged, event: event)
      return hotkey.isOptionHeld
    }
  }

  private let control: CGKeyCode = 59
  private let option: CGKeyCode = 58

  @Test func eitherOrderHolds() {
    let controlFirst = press([
      flags(.maskControl, key: control),
      flags([.maskControl, .maskAlternate], key: option),
      flags(.maskControl, key: option),
      flags([], key: control),
    ], on: HotkeyManager())
    #expect(controlFirst == [false, true, false, false])

    let optionFirst = press([
      flags(.maskAlternate, key: option),
      flags([.maskAlternate, .maskControl], key: control),
      flags(.maskAlternate, key: control),
      flags([], key: option),
    ], on: HotkeyManager())
    #expect(optionFirst == [false, true, false, false])
  }

  @Test func commandOrShiftReleases() {
    let held = press([
      flags(.maskAlternate, key: option),
      flags([.maskAlternate, .maskControl], key: control),
      flags([.maskAlternate, .maskControl, .maskCommand], key: 55),
      flags([.maskAlternate, .maskControl], key: 55),
    ], on: HotkeyManager())
    #expect(held == [false, true, false, true])
  }
}
