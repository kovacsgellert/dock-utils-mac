import Cocoa
import ApplicationServices

/// Global Control+Option-hold detection + number-key interception via CGEventTap.
/// "Held" means Control+Option alone; adding Cmd/Shift counts as a release.
/// (The `option` names below predate the Control requirement.)
/// Requires Accessibility permission. The tap runs on the main run loop.
@MainActor
final class HotkeyManager {
  var onOptionDown: (() -> Void)?
  var onOptionUp: (() -> Void)?
  var onNumber: ((Int) -> Void)? // 0-9 as pressed (0 = 10th)
  /// Whether a number has an app to switch to. Others reach the frontmost
  /// app, so its own Control+Option+digit shortcuts keep working.
  /// Called from the tap, on the main thread.
  var handlesNumber: ((Int) -> Bool)?

  private var tap: CFMachPort?
  private var src: CFRunLoopSource?
  private var optionHeld = false

  var isRunning: Bool { tap != nil }
  var isOptionHeld: Bool { optionHeld }

  // ANSI keycodes for 1..0
  private static let numberKeycodes: [Int64: Int] = [
    18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9, 29: 0
  ]

  /// Control+Option with no Cmd/Shift, so combos like Control+Option+Cmd+4
  /// reach other apps. Fn is ignored: some keyboards set it spuriously.
  private static func isOptionOnly(_ flags: CGEventFlags) -> Bool {
    flags.isSuperset(of: [.maskAlternate, .maskControl]) &&
      flags.intersection([.maskCommand, .maskShift]).isEmpty
  }

  func start() -> Bool {
    guard tap == nil else { return true }
    let mask: CGEventMask =
      (1 << CGEventType.keyDown.rawValue) |
      (1 << CGEventType.flagsChanged.rawValue)
    guard let t = CGEvent.tapCreate(
      tap: .cgSessionEventTap,
      place: .headInsertEventTap,
      options: .defaultTap,
      eventsOfInterest: mask,
      callback: tapCallback,
      userInfo: Unmanaged.passUnretained(self).toOpaque()
    ) else { return false }
    tap = t
    src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    CGEvent.tapEnable(tap: t, enable: true)
    return true
  }

  /// The tap misses a release while Secure Event Input is on (password
  /// fields) or while macOS has it switched off for being slow: compare
  /// with the keyboard's real state, and catch up.
  func recheckModifiers() {
    let down = Self.isOptionOnly(CGEventSource.flagsState(.combinedSessionState))
    guard down != optionHeld else { return }
    optionHeld = down
    down ? onOptionDown?() : onOptionUp?()
  }

  fileprivate func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
    let pass = Unmanaged.passUnretained(event)
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
      return pass
    case .flagsChanged:
      let down = Self.isOptionOnly(event.flags)
      if down != optionHeld {
        optionHeld = down
        DispatchQueue.main.async { [weak self] in
          down ? self?.onOptionDown?() : self?.onOptionUp?()
        }
      }
      return pass
    case .keyDown:
      guard optionHeld, Self.isOptionOnly(event.flags) else { return pass }
      let code = event.getIntegerValueField(.keyboardEventKeycode)
      guard let number = Self.numberKeycodes[code], handlesNumber?(number) ?? true else { return pass }
      // Swallow the press so the digit doesn't reach the frontmost app; swallow
      // auto-repeat too, without acting on it, so holding the key doesn't
      // cycle windows or flip the app between hidden and shown.
      if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
        DispatchQueue.main.async { [weak self] in self?.onNumber?(number) }
      }
      return nil
    default:
      return pass
    }
  }
}

private func tapCallback(
  proxy: CGEventTapProxy,
  type: CGEventType,
  event: CGEvent,
  refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  guard let refcon else { return Unmanaged.passUnretained(event) }
  // The tap's run loop source is on the main run loop (see start()).
  return MainActor.assumeIsolated {
    Unmanaged<HotkeyManager>.fromOpaque(refcon).takeUnretainedValue()
      .handle(proxy: proxy, type: type, event: event)
  }
}
