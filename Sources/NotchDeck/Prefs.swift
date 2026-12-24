import Foundation
import NotchCore

/// Everything the user can change, saved as it changes.
@MainActor
final class Prefs: ObservableObject {
    /// NOTCHDECK_PROFILE keeps a test run away from the real settings and clipboard history.
    static let profile = ProcessInfo.processInfo.environment["NOTCHDECK_PROFILE"]
    static let supportFolder = URL.applicationSupportDirectory
        .appending(path: profile.map { "NotchDeck-\($0)" } ?? "NotchDeck", directoryHint: .isDirectory)

    struct Place: Codable, Equatable { var name: String; var latitude: Double; var longitude: Double }

    private let d = profile.flatMap { UserDefaults(suiteName: "com.rishabhraj.notchdeck.\($0)") } ?? .standard

    @Published var openOnHover: Bool { didSet { d.set(openOnHover, forKey: "openOnHover") } }
    @Published var liveActivities: Bool { didSet { d.set(liveActivities, forKey: "liveActivities") } }
    @Published var hotKeyEnabled: Bool { didSet { d.set(hotKeyEnabled, forKey: "hotKeyEnabled") } }
    @Published var recordClipboard: Bool { didSet { d.set(recordClipboard, forKey: "recordClipboard") } }
    @Published var maxClips: Int { didSet { d.set(maxClips, forKey: "maxClips") } }
    @Published var keepDays: Int { didSet { d.set(keepDays, forKey: "keepDays") } }
    @Published var pasteDirectly: Bool { didSet { d.set(pasteDirectly, forKey: "pasteDirectly") } }
    @Published var excludedApps: [String] { didSet { d.set(excludedApps, forKey: "excludedApps") } }
    @Published var fahrenheit: Bool { didSet { d.set(fahrenheit, forKey: "fahrenheit") } }
    @Published var useCurrentLocation: Bool { didSet { d.set(useCurrentLocation, forKey: "useCurrentLocation") } }
    @Published var place: Place? { didSet { d.set(try? JSONEncoder().encode(place), forKey: "place") } }
    @Published var hiddenCalendars: Set<String> { didSet { d.set(Array(hiddenCalendars), forKey: "hiddenCalendars") } }
    @Published var shelf: [String] { didSet { d.set(shelf, forKey: "shelf") } }

    init() {
        d.register(defaults: ["openOnHover": true, "liveActivities": true, "hotKeyEnabled": true, "recordClipboard": true,
                              "maxClips": 200, "keepDays": 30, "excludedApps": ClipPrivacy.defaultExcludedApps])
        openOnHover = d.bool(forKey: "openOnHover")
        liveActivities = d.bool(forKey: "liveActivities")
        hotKeyEnabled = d.bool(forKey: "hotKeyEnabled")
        recordClipboard = d.bool(forKey: "recordClipboard")
        maxClips = d.integer(forKey: "maxClips")
        keepDays = d.integer(forKey: "keepDays")
        pasteDirectly = d.bool(forKey: "pasteDirectly")
        excludedApps = d.stringArray(forKey: "excludedApps") ?? []
        fahrenheit = d.bool(forKey: "fahrenheit")
        useCurrentLocation = d.bool(forKey: "useCurrentLocation")
        place = d.data(forKey: "place").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        hiddenCalendars = Set(d.stringArray(forKey: "hiddenCalendars") ?? [])
        shelf = d.stringArray(forKey: "shelf") ?? []
    }
}
