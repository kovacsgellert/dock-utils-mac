import Foundation
import IOKit.ps

/// What the battery, CPU and memory widgets show. Read when they redraw
/// (every few seconds, only while one is on a clone): nothing runs in the
/// background.
enum SystemStats {
  struct Battery: Equatable {
    /// 0...1.
    var level: Double
    var isCharging: Bool
    var isPluggedIn: Bool
    /// Until empty, while on battery and once macOS has estimated it.
    var minutesLeft: Int?
  }

  /// The internal battery, or nil on Macs without one.
  static func battery() -> Battery? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    else { return nil }
    for source in sources {
      guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
            d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
            let current = d[kIOPSCurrentCapacityKey] as? Int,
            let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
      else { continue }
      let minutes = d[kIOPSTimeToEmptyKey] as? Int
      return Battery(
        level: min(1, Double(current) / Double(max)),
        isCharging: d[kIOPSIsChargingKey] as? Bool ?? false,
        isPluggedIn: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
        minutesLeft: minutes.flatMap { $0 > 0 ? $0 : nil }
      )
    }
    return nil
  }

  /// Desktop Macs don't offer the battery widget.
  static let hasBattery = battery() != nil

  /// The previous CPU tick counts, and the usage they gave, shared by
  /// every clone's CPU widget: they redraw together, and each one
  /// sampling would leave the next a few milliseconds to measure.
  @MainActor private static var lastTicks: [UInt32]?
  @MainActor private static var lastCPU: (at: Date, usage: Double?)?

  /// All cores' combined use since the last call (since startup for the
  /// first), 0...1.
  @MainActor static func cpu() -> Double? {
    if let last = lastCPU, -last.at.timeIntervalSinceNow < 1 { return last.usage }
    var info = host_cpu_load_info()
    var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
      }
    }
    guard result == KERN_SUCCESS else { return nil }
    // User, system, idle, nice.
    let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
    let previous = lastTicks ?? [0, 0, 0, 0]
    let delta = zip(ticks, previous).map { Double($0 &- $1) }
    lastTicks = ticks
    let total = delta.reduce(0, +)
    let usage = total > 0 ? (total - delta[2]) / total : nil
    lastCPU = (Date(), usage)
    return usage
  }

  /// Memory in use as Activity Monitor counts it ("Memory Used": app
  /// memory, wired and compressed), and the Mac's total.
  static func memory() -> (used: UInt64, total: UInt64)? {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let result = withUnsafeMutablePointer(to: &stats) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
      }
    }
    var pageSize: vm_size_t = 0
    guard result == KERN_SUCCESS, host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else { return nil }
    let app = UInt64(stats.internal_page_count) - min(UInt64(stats.internal_page_count), UInt64(stats.purgeable_count))
    let pages = app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
    let total = ProcessInfo.processInfo.physicalMemory
    return (min(pages * UInt64(pageSize), total), total)
  }
}
