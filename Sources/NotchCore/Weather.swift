import Foundation

public struct Forecast: Codable, Equatable, Sendable {
    public struct Current: Codable, Equatable, Sendable {
        public var temperature_2m, apparent_temperature, relative_humidity_2m, wind_speed_10m: Double
        public var weather_code, is_day: Int
    }
    public struct Hourly: Codable, Equatable, Sendable {
        public var time: [Double]
        public var temperature_2m: [Double?]
        public var weather_code, is_day: [Int?]
        public var precipitation_probability: [Double?]
    }
    public struct Daily: Codable, Equatable, Sendable {
        public var time: [Double]
        public var weather_code: [Int?]
        public var temperature_2m_max, temperature_2m_min, precipitation_probability_max: [Double?]
    }
    public struct Hour: Identifiable, Equatable, Sendable {
        public var id: Date { date }
        public var date: Date, temperature: Double, sky: Sky, rainChance: Int
    }
    public struct Day: Identifiable, Equatable, Sendable {
        public var id: Date { date }
        public var date: Date, high: Double, low: Double, sky: Sky, rainChance: Int
    }

    public var utc_offset_seconds: Int
    public var current: Current
    public var hourly: Hourly
    public var daily: Daily

    public var timeZone: TimeZone { TimeZone(secondsFromGMT: utc_offset_seconds) ?? .current }
    public var sky: Sky { Sky(code: current.weather_code, isDay: current.is_day == 1) }

    /// The hour in progress and those after it.
    public func hours(from now: Date = .now, count: Int) -> [Hour] {
        let start = now.timeIntervalSince1970 - 3600
        return hourly.time.indices.filter { hourly.time[$0] > start }.prefix(count).compactMap { i in
            guard let t = hourly.temperature_2m[safe: i] ?? nil, let c = hourly.weather_code[safe: i] ?? nil else { return nil }
            return Hour(date: Date(timeIntervalSince1970: hourly.time[i]), temperature: t,
                        sky: Sky(code: c, isDay: (hourly.is_day[safe: i] ?? nil) != 0),
                        rainChance: Int((hourly.precipitation_probability[safe: i] ?? nil) ?? 0))
        }
    }

    public var days: [Day] {
        daily.time.indices.compactMap { i in
            guard let hi = daily.temperature_2m_max[safe: i] ?? nil, let lo = daily.temperature_2m_min[safe: i] ?? nil,
                  let c = daily.weather_code[safe: i] ?? nil else { return nil }
            return Day(date: Date(timeIntervalSince1970: daily.time[i]), high: hi, low: lo, sky: Sky(code: c, isDay: true),
                       rainChance: Int((daily.precipitation_probability_max[safe: i] ?? nil) ?? 0))
        }
    }
}

/// A WMO weather code as words and an SF Symbol.
public struct Sky: Equatable, Sendable {
    public var label: String, symbol: String

    public init(code: Int, isDay: Bool) {
        switch code {
        case 0: (label, symbol) = ("Clear", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 1: (label, symbol) = ("Mostly clear", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 2: (label, symbol) = ("Partly cloudy", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: (label, symbol) = ("Overcast", "cloud.fill")
        case 45, 48: (label, symbol) = ("Fog", "cloud.fog.fill")
        case 51, 53, 55, 56, 57: (label, symbol) = ("Drizzle", "cloud.drizzle.fill")
        case 61, 63, 66, 80, 81: (label, symbol) = ("Rain", "cloud.rain.fill")
        case 65, 67, 82: (label, symbol) = ("Heavy rain", "cloud.heavyrain.fill")
        case 71, 73, 75, 77, 85, 86: (label, symbol) = ("Snow", "cloud.snow.fill")
        case 95, 96, 99: (label, symbol) = ("Thunderstorm", "cloud.bolt.rain.fill")
        default: (label, symbol) = ("Unknown", "cloud.fill")
        }
    }
}

public enum AirQuality {
    /// US AQI bands.
    public static func label(_ aqi: Int) -> String {
        switch aqi {
        case ...50: "Good"
        case ...100: "Moderate"
        case ...150: "Poor for some"
        case ...200: "Unhealthy"
        case ...300: "Very unhealthy"
        default: "Hazardous"
        }
    }
}

public extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
