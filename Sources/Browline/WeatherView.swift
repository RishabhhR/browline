import NotchCore
import SwiftUI

struct WeatherView: View {
    @ObservedObject var weather: WeatherService
    @ObservedObject var prefs: Prefs

    var body: some View {
        if let f = weather.forecast, let place = prefs.place {
            HStack(alignment: .top, spacing: 24) {
                now(f, place.name).frame(width: 150, alignment: .leading)
                VStack(spacing: 0) {
                    strip(f.hours(count: 8)) { h in
                        cell(top: h.date == f.hours(count: 1).first?.date ? "Now" : hour(h.date, f.timeZone), sky: h.sky, rain: h.rainChance) {
                            Text(prefs.degrees(h.temperature))
                        }
                    }
                    Divider().overlay(.white.opacity(0.12)).padding(.vertical, 8)
                    strip(f.days) { d in
                        cell(top: weekday(d.date, f.timeZone), sky: d.sky, rain: d.rainChance) {
                            HStack(spacing: 5) {
                                Text(prefs.degrees(d.high))
                                Text(prefs.degrees(d.low)).foregroundStyle(.white.opacity(0.55))
                            }
                        }
                    }
                }
            }
        } else if weather.loading {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 10) {
                Text(weather.problem ?? "Where should the weather be for?").font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
                PlacePicker(weather: weather).frame(width: 330)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func now(_ f: Forecast, _ place: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(place).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            HStack(alignment: .center, spacing: 8) {
                Text(prefs.degrees(f.current.temperature_2m)).font(.system(size: 46, weight: .light)).monospacedDigit()
                SkyIcon(sky: f.sky, size: 22)
            }
            Text(f.sky.label).font(.system(size: 13, weight: .medium))
            VStack(alignment: .leading, spacing: 2) {
                Text("Feels like \(prefs.degrees(f.current.apparent_temperature))")
                Text("Humidity \(Int(f.current.relative_humidity_2m))% · Wind \(Int(f.current.wind_speed_10m)) km/h")
                if let aqi = weather.aqi { Text("Air quality \(aqi), \(AirQuality.label(aqi).lowercased())") }
            }
            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).padding(.top, 4)
            .fixedSize()
        }
    }

    private func strip<T: Identifiable, V: View>(_ items: [T], @ViewBuilder _ view: @escaping (T) -> V) -> some View {
        HStack(spacing: 0) { ForEach(items) { view($0).frame(maxWidth: .infinity) } }.frame(maxHeight: .infinity)
    }

    private func cell<V: View>(top: String, sky: Sky, rain: Int, @ViewBuilder value: () -> V) -> some View {
        VStack(spacing: 4) {
            Text(top).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
            SkyIcon(sky: sky, size: 15).frame(height: 18)
            value().font(.system(size: 12, weight: .medium)).monospacedDigit()
            Text(rain >= 20 ? "\(rain)%" : " ").font(.system(size: 10, weight: .medium)).foregroundStyle(.cyan)
        }
        .accessibilityElement(children: .combine).accessibilityHint(sky.label)
    }

    private func hour(_ d: Date, _ zone: TimeZone) -> String {
        var f = Date.FormatStyle.dateTime.hour(); f.timeZone = zone
        return d.formatted(f)
    }

    private func weekday(_ d: Date, _ zone: TimeZone) -> String {
        var f = Date.FormatStyle.dateTime.weekday(.abbreviated); f.timeZone = zone
        return d.formatted(f)
    }
}

struct SkyIcon: View {
    let sky: Sky, size: CGFloat
    var body: some View {
        let icon = Image(systemName: sky.symbol).font(.system(size: size))
        if sky.symbol == "sun.max.fill" {
            icon.foregroundStyle(Color.yellow.gradient)
        } else {
            icon.symbolRenderingMode(.multicolor)
        }
    }
}

/// Current location, or a city by name. Used in the notch and in Settings.
struct PlacePicker: View {
    @ObservedObject var weather: WeatherService
    @State private var query = ""
    @State private var cities: [WeatherService.City] = []
    @State private var searched = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button { weather.useCurrentLocation() } label: { Label("Use my location", systemImage: "location.fill") }
                Text("or").foregroundStyle(.secondary)
                TextField("City", text: $query, prompt: Text("Search for a city")).textFieldStyle(.roundedBorder).labelsHidden()
            }
            .controlSize(.regular).buttonStyle(.bordered)
            ForEach(cities.prefix(4)) { c in
                Button { weather.choose(c); query = ""; cities = [] } label: {
                    HStack { Text(c.name); Text(c.detail).foregroundStyle(.secondary).lineLimit(1); Spacer() }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if searched, cities.isEmpty, query.count > 1 { Text("No city found with that name").foregroundStyle(.secondary) }
        }
        .font(.system(size: 12))
        .task(id: query) {
            searched = false
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let found = await weather.cities(named: query)
            guard !Task.isCancelled else { return }
            cities = found
            searched = true
        }
    }
}
