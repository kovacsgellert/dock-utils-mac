import Foundation
import Testing
@testable import dock_utils

struct PomodoroTests {
  private let start = Date(timeIntervalSinceReferenceDate: 1000.4)
  private func after(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

  @Test func clickStartsPausesAndContinues() {
    var timer = Pomodoro()
    #expect(Pomodoro.clock(timer.secondsLeft(at: start)) == "25:00")
    timer.toggle(at: start)
    #expect(timer.isRunning)
    // The full length first, even when started mid-second.
    #expect(timer.secondsLeft(at: start) == 1500)
    timer.toggle(at: after(60))
    #expect(timer.label == "PAUSED")
    // Time doesn't pass while paused.
    #expect(timer.secondsLeft(at: after(5000)) == 1440)
    timer.toggle(at: after(5000))
    #expect(timer.secondsLeft(at: after(5060)) == 1380)
  }

  @Test func countsEverySecondOnceDespiteLateTicks() {
    var timer = Pomodoro()
    timer.toggle(at: start)
    let seen = (1...20).map { i in
      timer.secondsLeft(at: Date(timeIntervalSinceReferenceDate: 1000 + Double(i) + (i % 2 == 0 ? 0.001 : 0.15)))
    }
    #expect(seen == (1...20).map { 1500 - $0 })
  }

  @Test func breaksStartThemselvesAndFocusWaits() {
    var timer = Pomodoro()
    timer.toggle(at: start)
    #expect(timer.tick(at: after(1499)) == nil)
    #expect(timer.tick(at: after(1500)) == .focus)
    #expect(timer.phase == .shortBreak && timer.isRunning)
    #expect(timer.tick(at: after(1800)) == .shortBreak)
    #expect(timer.phase == .focus && timer.status == .ready)
    #expect(timer.tick(at: after(9000)) == nil)
  }

  @Test func longBreakAfterFourFocuses() {
    var timer = Pomodoro()
    var now = start
    var breaks: [Pomodoro.Phase] = []
    for _ in 1...5 {
      timer.toggle(at: now)
      now += 1500
      #expect(timer.tick(at: now) == .focus)
      breaks.append(timer.phase)
      now += 900
      _ = timer.tick(at: now)
    }
    #expect(breaks == [.shortBreak, .shortBreak, .shortBreak, .longBreak, .shortBreak])
  }

  @Test func skippedFocusDoesntCount() {
    var timer = Pomodoro()
    timer.skip(at: start)
    #expect(timer.phase == .shortBreak && timer.isRunning && timer.focusesDone == 0)
    timer.skip(at: start)
    #expect(timer.isUntouched)
  }

  @Test func resetKeepsTheLengths() {
    var timer = Pomodoro(lengths: .init(focus: 50))
    timer.toggle(at: start)
    timer.reset()
    #expect(timer.isUntouched && timer.secondsLeft(at: start) == 3000)
  }

  @Test func lengthsInConfig() {
    // Two alike are fine.
    #expect(AppConfig.decode("pomodoro_minutes: 50, 10, 10\n").config.pomodoro == .init(focus: 50, shortBreak: 10, longBreak: 10))
    for bad in ["25", "25, 5", "0, 5, 15", "25, x, 15", "100, 5, 15", "25, 5, 15, 4"] {
      #expect(AppConfig.decode("pomodoro_minutes: \(bad)\n").config.pomodoro == .init())
    }
    var config = AppConfig()
    config.pomodoro = .init(focus: 45, shortBreak: 15, longBreak: 15)
    #expect(AppConfig.decode(config.encode(updating: nil)).config.pomodoro == config.pomodoro)
  }
}
