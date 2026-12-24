import AppKit
import Combine
import NotchCore

/// What the notch is showing. The views draw it; NotchController changes it.
@MainActor
final class NotchModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case today, clipboard, weather, shelf
        var id: Self { self }
        var title: String { rawValue.capitalized }
        var symbol: String {
            switch self {
            case .today: "calendar.day.timeline.left"
            case .clipboard: "doc.on.clipboard"
            case .weather: "cloud.sun"
            case .shelf: "tray"
            }
        }
    }
    /// What sits either side of the closed notch.
    enum Activity: Equatable { case none, copied, music, event }

    static let openContent = CGSize(width: 680, height: 222)

    @Published var geometry: NotchGeometry
    @Published var isOpen = false
    @Published var tab: Tab = .today {
        // The history may have changed since the last look, so start again from the latest copy.
        didSet { if tab == .clipboard, oldValue != .clipboard { query = ""; selection = defaultSelection } }
    }
    @Published var activity: Activity = .none
    @Published var query = "" { didSet { if query != oldValue { selection = defaultSelection } } }
    @Published var selection: UUID?
    @Published var focusSearch = false
    @Published var dropTargeted = false

    let prefs: Prefs, store: ClipboardStore, clipboard: ClipboardMonitor
    let media: MediaService, weather: WeatherService, day: DayService, battery = Battery()

    var openSettings: () -> Void = {}
    var close: () -> Void = {}
    /// Set by keyboard moves, so the row that scrolls under a still pointer does not steal the selection.
    var lastKeyMove = Date.distantPast

    init(geometry: NotchGeometry, prefs: Prefs) {
        self.geometry = geometry
        self.prefs = prefs
        store = ClipboardStore(folder: Prefs.supportFolder.appending(path: "Clipboard"), maxItems: prefs.maxClips, keepDays: prefs.keepDays)
        clipboard = ClipboardMonitor(store: store, prefs: prefs)
        media = MediaService()
        weather = WeatherService(prefs: prefs)
        day = DayService(prefs: prefs)
    }

    var clips: [ClipItem] { store.search(query) }

    /// The latest copy, not a pin, so the shortcut followed by Return gives what was copied last.
    var defaultSelection: UUID? {
        let list = clips
        return (list.first { !$0.pinned } ?? list.first)?.id
    }

    static func wing(_ a: Activity) -> CGFloat {
        switch a { case .none: 0; case .copied, .music: 38; case .event: 62 }
    }

    var size: CGSize {
        isOpen ? CGSize(width: Self.openContent.width, height: geometry.notch.height + Self.openContent.height)
            : CGSize(width: geometry.notch.width + 2 * Self.wing(activity), height: geometry.notch.height)
    }

    func moveSelection(_ step: Int) {
        let list = clips
        guard !list.isEmpty else { return }
        lastKeyMove = .now
        let i = list.firstIndex { $0.id == selection } ?? (step > 0 ? -1 : list.count)
        selection = list[min(max(i + step, 0), list.count - 1)].id
    }

    func use(_ item: ClipItem) {
        guard clipboard.copy(item) else { NSSound.beep(); return }
        let paste = prefs.pasteDirectly && ClipboardMonitor.canPaste
        close()
        if paste {
            // Gives the keyboard time to go back to the app behind.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { ClipboardMonitor.pressPaste() }
        }
    }

    func delete(_ item: ClipItem) {
        let list = clips
        if selection == item.id, let i = list.firstIndex(where: { $0.id == item.id }) {
            selection = (list[safe: i + 1] ?? list[safe: i - 1])?.id
        }
        store.delete(item.id)
    }

    func addToShelf(_ urls: [URL]) {
        let new = urls.map(\.path).filter { !prefs.shelf.contains($0) }
        prefs.shelf.insert(contentsOf: new, at: 0)
        tab = .shelf
    }
}
