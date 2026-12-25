import Cocoa
import Testing
@testable import dock_utils

struct WeatherTests {
  @Test func readsAReport() throws {
    let json = """
      {"latitude":51.49,"longitude":-0.13,"current":{"time":"2026-12-25T18:30","interval":900,"temperature_2m":12.8,
      "apparent_temperature":11.1,"weather_code":2,"is_day":0},
      "daily":{"time":["2026-12-25"],"temperature_2m_max":[13.5],"temperature_2m_min":[null]}}
      """
    let report = try Weather.decodeReport(Data(json.utf8))
    #expect(report == .init(temperature: 12.8, feelsLike: 11.1, high: 13.5, low: nil, code: 2, isDay: false))
    #expect(report.symbol == "cloud.moon.fill")
    #expect(throws: (any Error).self) { try Weather.decodeReport(Data("{\"error\":true}".utf8)) }
  }

  @Test func readsAPlace() throws {
    let json = "{\"results\":[{\"id\":1,\"name\":\"Portland\",\"latitude\":43.66,\"longitude\":-70.26}]}"
    #expect(try Weather.decodePlace(Data(json.utf8)) == .init(name: "Portland", latitude: 43.66, longitude: -70.26))
    // No such place: no results at all.
    #expect(try Weather.decodePlace(Data("{\"generationtime_ms\":0.03}".utf8)) == nil)
  }

  @Test func everySymbolExists() {
    for code in 0...99 {
      for isDay in [true, false] {
        let symbol = Weather.Report(temperature: 0, feelsLike: 0, code: code, isDay: isDay).symbol
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
      }
    }
    for problem in [Weather.Problem.locationDenied, .placeNotFound("X"), .unavailable] {
      #expect(NSImage(systemSymbolName: Weather.State(problem: problem).symbol, accessibilityDescription: nil) != nil)
    }
  }

  @Test func noMinusZero() {
    #expect(!["-0°", "−0°"].contains(Weather.Report.degrees(-0.2)))
  }

  @Test func locationInConfig() {
    #expect(AppConfig.decode("weather_location: Portland, Maine  # home\n").config.weatherLocation == "Portland, Maine")
    // Added to older files empty, right before its comment.
    let text = AppConfig().encode(updating: "appearance: dark\n")
    #expect(AppConfig.decode(text).config.weatherLocation == "")
    #expect(!AppConfig.decode(text).missingKeys)
  }
}
