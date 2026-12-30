import Foundation
import NotchCore

/// Everything the user can change, saved as it changes.
@MainActor
final class Prefs: ObservableObject {
    /// BROWLINE_PROFILE keeps a test run away from the real settings and clipboard history.
    static let profile = ProcessInfo.processInfo.environment["BROWLINE_PROFILE"]
    static let supportFolder = URL.applicationSupportDirectory
        .appending(path: profile.map { "Browline-\($0)" } ?? "Browline", directoryHint: .isDirectory)

    struct Place: Codable, Equatable { var name: String; var latitude: Double; var longitude: Double }

    static let shared = profile.flatMap { UserDefaults(suiteName: "com.rishabhraj.browline.\($0)") } ?? .standard
    private let d = shared

    @Published var openOnHover: Bool { didSet { d.set(openOnHover, forKey: "openOnHover") } }
    @Published var liveActivities: Bool { didSet { d.set(liveActivities, forKey: "liveActivities") } }
    @Published var hotKeyEnabled: Bool { didSet { d.set(hotKeyEnabled, forKey: "hotKeyEnabled") } }
    @Published var recordClipboard: Bool { didSet { d.set(recordClipboard, forKey: "recordClipboard") } }
    @Published var maxClips: Int { didSet { d.set(maxClips, forKey: "maxClips") } }
    @Published var keepDays: Int { didSet { d.set(keepDays, forKey: "keepDays") } }
    @Published var pasteDirectly: Bool { didSet { d.set(pasteDirectly, forKey: "pasteDirectly") } }
    @Published var excludedApps: [String] { didSet { d.set(excludedApps, forKey: "excludedApps") } }
    @Published var hideInFullScreen: Bool { didSet { d.set(hideInFullScreen, forKey: "hideInFullScreen") } }
    @Published var focusMinutes: Int { didSet { d.set(focusMinutes, forKey: "focusMinutes") } }
    @Published var powerAlerts: Bool { didSet { d.set(powerAlerts, forKey: "powerAlerts") } }
    @Published var deviceAlerts: Bool { didSet { d.set(deviceAlerts, forKey: "deviceAlerts") } }
    @Published var agentAlerts: Bool { didSet { d.set(agentAlerts, forKey: "agentAlerts") } }
    @Published var mirrorNotifications: Bool { didSet { d.set(mirrorNotifications, forKey: "mirrorNotifications") } }
    /// Bundle identifiers, or names for apps that have none.
    @Published var mutedApps: [String] { didSet { d.set(mutedApps, forKey: "mutedApps") } }
    @Published var fahrenheit: Bool { didSet { d.set(fahrenheit, forKey: "fahrenheit") } }
    @Published var useCurrentLocation: Bool { didSet { d.set(useCurrentLocation, forKey: "useCurrentLocation") } }
    @Published var place: Place? { didSet { d.set(try? JSONEncoder().encode(place), forKey: "place") } }
    @Published var hiddenCalendars: Set<String> { didSet { d.set(Array(hiddenCalendars), forKey: "hiddenCalendars") } }
    @Published var shelf: [String] { didSet { d.set(shelf, forKey: "shelf") } }

    /// Version 0.1.0 was called NotchDeck. Brings its clipboard history and settings along, once.
    private static func adoptOldName(into d: UserDefaults) {
        guard profile == nil, !d.bool(forKey: "adoptedOldName") else { return }
        let old = URL.applicationSupportDirectory.appending(path: "NotchDeck", directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: supportFolder.path) { try? FileManager.default.moveItem(at: old, to: supportFolder) }
        for (key, value) in d.persistentDomain(forName: "com.rishabhraj.notchdeck") ?? [:] where d.persistentDomain(forName: "com.rishabhraj.browline")?[key] == nil {
            d.set(value, forKey: key)
        }
        d.set(true, forKey: "adoptedOldName")
    }

    init() {
        Self.adoptOldName(into: d)
        d.register(defaults: ["openOnHover": true, "liveActivities": true, "hotKeyEnabled": true, "recordClipboard": true,
                              "hideInFullScreen": true, "focusMinutes": 25, "powerAlerts": true, "deviceAlerts": true, "agentAlerts": true,
                              "maxClips": 200, "keepDays": 30, "excludedApps": ClipPrivacy.defaultExcludedApps])
        openOnHover = d.bool(forKey: "openOnHover")
        liveActivities = d.bool(forKey: "liveActivities")
        hotKeyEnabled = d.bool(forKey: "hotKeyEnabled")
        recordClipboard = d.bool(forKey: "recordClipboard")
        maxClips = d.integer(forKey: "maxClips")
        keepDays = d.integer(forKey: "keepDays")
        pasteDirectly = d.bool(forKey: "pasteDirectly")
        excludedApps = d.stringArray(forKey: "excludedApps") ?? []
        hideInFullScreen = d.bool(forKey: "hideInFullScreen")
        focusMinutes = d.integer(forKey: "focusMinutes")
        powerAlerts = d.bool(forKey: "powerAlerts")
        deviceAlerts = d.bool(forKey: "deviceAlerts")
        agentAlerts = d.bool(forKey: "agentAlerts")
        mirrorNotifications = d.bool(forKey: "mirrorNotifications")
        mutedApps = d.stringArray(forKey: "mutedApps") ?? []
        fahrenheit = d.bool(forKey: "fahrenheit")
        useCurrentLocation = d.bool(forKey: "useCurrentLocation")
        place = d.data(forKey: "place").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        hiddenCalendars = Set(d.stringArray(forKey: "hiddenCalendars") ?? [])
        shelf = d.stringArray(forKey: "shelf") ?? []
    }
}
