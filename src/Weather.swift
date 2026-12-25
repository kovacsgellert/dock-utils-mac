import Cocoa
import CoreLocation

/// The weather now, from Open-Meteo (free, no account or key), for the
/// place set in config.yml (`weather_location`) or, without one, where
/// this Mac is. Asked for only while a weather widget draws: every 15
/// minutes, or every minute after a failure.
@MainActor
final class Weather: NSObject {
  static let shared = Weather()

  /// Temperatures in Celsius.
  struct Report: Equatable {
    var temperature: Double
    var feelsLike: Double
    var high: Double?
    var low: Double?
    /// WMO weather code.
    var code: Int
    var isDay: Bool
    /// As Open-Meteo spells it; nil for where this Mac is.
    var place: String?
  }

  enum Problem: Error, Equatable {
    /// Location Services are off, or off for DockUtils.
    case locationDenied
    case placeNotFound(String)
    /// No connection, or no answer that makes sense.
    case unavailable
  }

  /// What the widget shows. A report stays through failures until it's
  /// too old to call the weather now.
  struct State: Equatable {
    var report: Report?
    var problem: Problem?
  }

  private(set) var state = State()

  private static let refreshInterval: TimeInterval = 15 * 60
  private static let retryInterval: TimeInterval = 60
  private static let staleAfter: TimeInterval = 2 * 60 * 60

  /// The `weather_location` the state is for.
  private var location = AppConfig.shared.weatherLocation
  /// Where that is, once looked up.
  private var found: Place?
  private var task: Task<Void, Never>?
  private var attemptedAt: Date?
  private var reportedAt: Date?
  private var manager: CLLocationManager?
  private var waiting: CheckedContinuation<CLLocationCoordinate2D, Error>?

  override private init() {
    super.init()
    NotificationCenter.default.observeOnMain(.appConfigChanged) { [weak self] _ in
      guard let self, AppConfig.shared.weatherLocation != self.location else { return }
      self.refresh()
    }
  }

  /// The state, asking for a newer one when it's due.
  func current() -> State {
    let due = attemptedAt.map { -$0.timeIntervalSinceNow >= (state.problem == nil ? Self.refreshInterval : Self.retryInterval) } ?? true
    if due, task == nil {
      attemptedAt = Date()
      let place = location
      task = Task { [weak self] in await self?.update(for: place) }
    }
    return state
  }

  /// Forget everything; the widgets on screen redraw and ask again.
  func refresh() {
    task?.cancel()
    task = nil
    finishLocating(.failure(CancellationError()))
    location = AppConfig.shared.weatherLocation
    (state, found, attemptedAt, reportedAt) = (State(), nil, nil, nil)
    NotificationCenter.default.post(name: .widgetReadingsChanged, object: nil)
  }

  private func update(for location: String) async {
    var fresh = state
    do {
      let place: Place
      if location.isEmpty {
        let here = try await locate()
        place = Place(name: nil, latitude: here.latitude, longitude: here.longitude)
      } else if let found {
        place = found
      } else {
        place = try await Self.find(location)
      }
      let report = try await Self.report(for: place)
      guard !Task.isCancelled else { return }
      if !location.isEmpty { found = place }
      reportedAt = Date()
      fresh = State(report: report)
    } catch {
      guard !Task.isCancelled else { return }
      fresh.problem = error as? Problem ?? .unavailable
      if reportedAt.map({ -$0.timeIntervalSinceNow > Self.staleAfter }) ?? true { fresh.report = nil }
    }
    task = nil
    guard fresh != state else { return }
    state = fresh
    NotificationCenter.default.post(name: .widgetReadingsChanged, object: nil)
  }

  // MARK: - Open-Meteo

  struct Place: Equatable {
    var name: String?
    var latitude: Double
    var longitude: Double
  }

  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 20
    return URLSession(configuration: config)
  }()

  private static func get(_ host: String, _ path: String, _ query: [String: String]) async throws -> Data {
    var url = URLComponents()
    (url.scheme, url.host, url.path) = ("https", host, path)
    url.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    guard let url = url.url else { throw Problem.unavailable }
    let (data, response) = try await session.data(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem.unavailable }
    return data
  }

  /// "Paris" or "Portland, Maine".
  static func find(_ name: String) async throws -> Place {
    let data = try await get("geocoding-api.open-meteo.com", "/v1/search", ["name": name, "count": "1", "language": "en"])
    guard let place = try decodePlace(data) else { throw Problem.placeNotFound(name) }
    return place
  }

  static func report(for place: Place) async throws -> Report {
    // Two decimals: about a kilometer, no closer than the weather needs.
    let data = try await get("api.open-meteo.com", "/v1/forecast", [
      "latitude": String(format: "%.2f", place.latitude),
      "longitude": String(format: "%.2f", place.longitude),
      "current": "temperature_2m,apparent_temperature,weather_code,is_day",
      "daily": "temperature_2m_max,temperature_2m_min",
      "forecast_days": "1",
      "timezone": "auto",
    ])
    var report = try decodeReport(data)
    report.place = place.name
    return report
  }

  /// Nil when nowhere has that name.
  nonisolated static func decodePlace(_ data: Data) throws -> Place? {
    struct Answer: Decodable {
      struct Result: Decodable { let name: String, latitude: Double, longitude: Double }
      let results: [Result]?
    }
    return try JSONDecoder().decode(Answer.self, from: data).results?.first
      .map { Place(name: $0.name, latitude: $0.latitude, longitude: $0.longitude) }
  }

  nonisolated static func decodeReport(_ data: Data) throws -> Report {
    struct Answer: Decodable {
      struct Current: Decodable {
        let temperature_2m: Double, apparent_temperature: Double, weather_code: Int, is_day: Int
      }
      struct Daily: Decodable { let temperature_2m_max: [Double?], temperature_2m_min: [Double?] }
      let current: Current
      let daily: Daily?
    }
    let answer = try JSONDecoder().decode(Answer.self, from: data)
    let now = answer.current
    return Report(temperature: now.temperature_2m, feelsLike: now.apparent_temperature,
                  high: answer.daily?.temperature_2m_max.first ?? nil, low: answer.daily?.temperature_2m_min.first ?? nil,
                  code: now.weather_code, isDay: now.is_day == 1)
  }

  // MARK: - Where this Mac is

  /// Asks for permission the first time; waits for the answer.
  private func locate() async throws -> CLLocationCoordinate2D {
    // A bare binary has no usage description, so macOS never asks.
    guard DockUtils.isAppBundle else { throw Problem.locationDenied }
    let manager = self.manager ?? CLLocationManager()
    self.manager = manager
    manager.desiredAccuracy = kCLLocationAccuracyKilometer
    return try await withCheckedThrowingContinuation { continuation in
      waiting = continuation
      manager.delegate = self
      // The delegate only hears the status when it changes.
      authorizationKnown()
    }
  }

  private func authorizationKnown() {
    guard waiting != nil, let manager else { return }
    switch manager.authorizationStatus {
    case .notDetermined: manager.requestWhenInUseAuthorization()
    case .denied, .restricted: finishLocating(.failure(Problem.locationDenied))
    default: manager.requestLocation()
    }
  }

  private func finishLocating(_ result: Result<CLLocationCoordinate2D, Error>) {
    waiting?.resume(with: result)
    waiting = nil
  }
}

/// Core Location calls back on the thread its manager was made on: main.
extension Weather: CLLocationManagerDelegate {
  nonisolated func locationManagerDidChangeAuthorization(_: CLLocationManager) {
    MainActor.assumeIsolated { authorizationKnown() }
  }

  nonisolated func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let here = locations.last?.coordinate else { return }
    MainActor.assumeIsolated { finishLocating(.success(here)) }
  }

  nonisolated func locationManager(_: CLLocationManager, didFailWithError error: Error) {
    let denied = (error as? CLError)?.code == .denied
    MainActor.assumeIsolated { finishLocating(.failure(denied ? Problem.locationDenied : Problem.unavailable)) }
  }
}

// MARK: - Words and symbols

extension Weather.Report {
  /// "12°", in the unit chosen in System Settings.
  static func degrees(_ celsius: Double) -> String {
    let text = Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(
      .measurement(width: .narrow, usage: .weather, hidesScaleName: true, numberFormatStyle: .number.precision(.fractionLength(0)))
    )
    // Just below zero rounds to minus zero.
    return ["-0°", "−0°"].contains(text) ? "0°" : text
  }

  /// WMO code groups: what Open-Meteo sends.
  var condition: String {
    switch code {
    case 0: return isDay ? "Sunny" : "Clear"
    case 1: return isDay ? "Mostly sunny" : "Mostly clear"
    case 2: return "Partly cloudy"
    case 3: return "Cloudy"
    case 45, 48: return "Fog"
    case 51, 53, 55: return "Drizzle"
    case 56, 57, 66, 67: return "Freezing rain"
    case 61, 63: return "Rain"
    case 65: return "Heavy rain"
    case 71, 73, 77: return "Snow"
    case 75: return "Heavy snow"
    case 80, 81, 82: return "Rain showers"
    case 85, 86: return "Snow showers"
    case 95, 96, 99: return "Thunderstorm"
    default: return "Weather"
    }
  }

  var symbol: String {
    switch code {
    case 0, 1: return isDay ? "sun.max.fill" : "moon.stars.fill"
    case 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
    case 45, 48: return "cloud.fog.fill"
    case 51, 53, 55: return "cloud.drizzle.fill"
    case 56, 57, 66, 67: return "cloud.sleet.fill"
    case 61, 63, 80, 81: return "cloud.rain.fill"
    case 65, 82: return "cloud.heavyrain.fill"
    case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
    case 95, 96, 99: return "cloud.bolt.rain.fill"
    default: return "cloud.fill"
    }
  }
}

extension Weather.State {
  var symbol: String {
    if let report { return report.symbol }
    switch problem {
    case .locationDenied, .placeNotFound: return "location.slash.fill"
    case .unavailable: return "wifi.slash"
    case nil: return "cloud.fill"
    }
  }

  /// A click then opens Settings, where a city can be typed.
  var needsPlace: Bool {
    guard report == nil else { return false }
    switch problem {
    case .locationDenied, .placeNotFound: return true
    case .unavailable, nil: return false
    }
  }

  var hoverTitle: String {
    guard let r = report else {
      switch problem {
      case .locationDenied: return "Weather: location access is off. Click to choose a city"
      case let .placeNotFound(name): return "Weather: can't find “\(name)”. Click to change it"
      case .unavailable: return "Weather: can't reach Open-Meteo. Trying again every minute"
      case nil: return "Weather: loading…"
      }
    }
    let degrees = Weather.Report.degrees
    var text = (r.place.map { "\($0): " } ?? "") + "\(r.condition), \(degrees(r.temperature)), feels like \(degrees(r.feelsLike))"
    if let high = r.high, let low = r.low { text += ". High \(degrees(high)), low \(degrees(low))" }
    return text
  }
}
