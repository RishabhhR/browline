import CoreLocation
import Foundation
import NotchCore

/// Weather and air quality from Open-Meteo, which needs no account or key.
@MainActor
final class WeatherService: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    struct City: Decodable, Identifiable, Equatable {
        var id: Int, name: String, latitude: Double, longitude: Double, admin1: String?, country: String?
        var detail: String { [admin1, country].compactMap { $0 }.joined(separator: ", ") }
    }

    @Published private(set) var forecast: Forecast?
    @Published private(set) var aqi: Int?
    @Published private(set) var problem: String?
    @Published private(set) var loading = false

    private let prefs: Prefs
    private let location = CLLocationManager()
    private var updated: Date?

    init(prefs: Prefs) {
        self.prefs = prefs
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var isSetUp: Bool { prefs.useCurrentLocation || prefs.place != nil }

    func refresh(force: Bool = false) {
        guard isSetUp, !loading else { return }
        if !force, let updated, Date.now.timeIntervalSince(updated) < 15 * 60 { return }
        if prefs.useCurrentLocation {
            switch location.authorizationStatus {
            case .notDetermined: location.requestWhenInUseAuthorization()
            case .denied, .restricted: problem = "Location is off for NotchDeck. Turn it on in System Settings, or choose a city."
            default: location.requestLocation()
            }
        }
        if let place = prefs.place { load(place) }
    }

    func useCurrentLocation() {
        prefs.useCurrentLocation = true
        problem = nil
        refresh(force: true)
    }

    func choose(_ city: City) {
        prefs.useCurrentLocation = false
        prefs.place = .init(name: city.name, latitude: city.latitude, longitude: city.longitude)
        problem = nil
        load(prefs.place!)
    }

    func cities(named query: String) async -> [City] {
        struct Reply: Decodable { var results: [City]? }
        let url = Self.url("https://geocoding-api.open-meteo.com/v1/search", ["name": query, "count": "5"])
        guard query.count > 1, let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.results ?? []
    }

    private func load(_ place: Prefs.Place) {
        loading = true
        // Two decimals is about a kilometre: enough for weather, and no more precise than it has to be.
        let at = ["latitude": String(format: "%.2f", place.latitude), "longitude": String(format: "%.2f", place.longitude)]
        let weather = Self.url("https://api.open-meteo.com/v1/forecast", at.merging([
            "current": "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day",
            "hourly": "temperature_2m,weather_code,is_day,precipitation_probability",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
            "timezone": "auto", "timeformat": "unixtime", "forecast_days": "6",
        ]) { a, _ in a })
        let air = Self.url("https://air-quality-api.open-meteo.com/v1/air-quality", at.merging(["current": "us_aqi"]) { a, _ in a })
        Task {
            defer { loading = false }
            do {
                let (data, response) = try await URLSession.shared.data(from: weather)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                forecast = try JSONDecoder().decode(Forecast.self, from: data)
                updated = .now
                problem = nil
            } catch {
                problem = forecast == nil ? "Couldn't load the weather. Check your connection." : nil
                return
            }
            struct Air: Decodable { struct Current: Decodable { var us_aqi: Double? }; var current: Current }
            aqi = (try? await URLSession.shared.data(from: air)).flatMap { try? JSONDecoder().decode(Air.self, from: $0.0) }?
                .current.us_aqi.map { Int($0) }
        }
    }

    private static func url(_ base: String, _ query: [String: String]) -> URL {
        var c = URLComponents(string: base)!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard prefs.useCurrentLocation, manager.authorizationStatus != .notDetermined else { return }
        refresh(force: true)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard prefs.useCurrentLocation, let here = locations.last else { return }
        let c = here.coordinate
        if let p = prefs.place, abs(p.latitude - c.latitude) < 0.02, abs(p.longitude - c.longitude) < 0.02, updated != nil { return }
        Task {
            let mark = try? await CLGeocoder().reverseGeocodeLocation(here).first
            let place = Prefs.Place(name: mark?.locality ?? mark?.name ?? "Here", latitude: c.latitude, longitude: c.longitude)
            prefs.place = place
            load(place)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if forecast == nil, !loading { problem = "Couldn't find where you are. Choose a city instead." }
    }
}
