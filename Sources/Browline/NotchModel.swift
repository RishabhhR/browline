import AppKit
import Combine
import NotchCore

/// What the notch is showing. The views draw it; NotchController changes it.
@MainActor
final class NotchModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case today, clipboard, weather, shelf, focus, updates
        var id: Self { self }
        var title: String { rawValue.capitalized }
        var symbol: String {
            switch self {
            case .today: "calendar.day.timeline.left"
            case .clipboard: "doc.on.clipboard"
            case .weather: "cloud.sun"
            case .shelf: "tray"
            case .focus: "timer"
            case .updates: "bell"
            }
        }
    }
    /// What sits either side of the closed notch.
    enum Activity: Equatable { case none, copied, music, event, queue, focus, agentWaiting, agentWorking }
    enum ClipMode { case history, snippets }

    static let openContent = CGSize(width: 680, height: 222)

    @Published var geometry: NotchGeometry
    @Published var isOpen = false
    @Published var tab: Tab = .today {
        // The history may have changed since the last look, so start again from the latest copy.
        didSet {
            if tab != oldValue { typing = false }
            if tab == .clipboard, oldValue != .clipboard { query = ""; clipMode = .history; selection = defaultSelection }
        }
    }
    @Published var activity: Activity = .none
    @Published var query = "" { didSet { if query != oldValue { selection = defaultSelection } } }
    @Published var selection: UUID?
    @Published var clipMode = ClipMode.history { didSet { if clipMode != oldValue { query = ""; typing = false; selection = defaultSelection } } }
    /// Clips waiting to be pasted in order.
    @Published var queue: [UUID] = []
    /// While on, everything copied joins the queue.
    @Published var collecting = false
    /// A text field other than the search box has the keyboard, so the notch stays open and leaves the keys alone.
    @Published var typing = false
    /// The snippet whose delete button was pressed once.
    @Published var confirmingDelete: UUID?
    @Published var alert: NotchAlert?
    @Published var focusSearch = false
    @Published var dropTargeted = false

    let prefs: Prefs, store: ClipboardStore, clipboard: ClipboardMonitor
    let media: MediaService, weather: WeatherService, day: DayService, battery = Battery()
    let audio = AudioDevices(), focus = FocusTimer(), agents = AgentService(), notifications: NotificationReader

    var openSettings: () -> Void = {}
    var close: () -> Void = {}
    /// Does what the alert on screen is for.
    var act: () -> Void = {}
    var lastTestResult = ""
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
        notifications = NotificationReader(prefs: prefs)
    }

    var clips: [ClipItem] { clipMode == .history ? store.search(query) : store.searchSnippets(query) }

    /// The latest copy, not a pin, so the shortcut followed by Return gives what was copied last.
    var defaultSelection: UUID? {
        let list = clips
        return (list.first { !$0.pinned } ?? list.first)?.id
    }

    static func wing(_ a: Activity) -> CGFloat {
        switch a { case .none: 0; case .copied, .music, .queue, .agentWaiting, .agentWorking: 38; case .event, .focus: 62 }
    }

    /// The closed notch with an alert dropped down from it.
    private var alertSize: CGSize { CGSize(width: max(geometry.notch.width + 150, 340), height: geometry.notch.height + 54) }

    var size: CGSize {
        isOpen ? CGSize(width: Self.openContent.width, height: geometry.notch.height + Self.openContent.height)
            : alert != nil ? alertSize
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

    /// Puts the next queued clip on the clipboard, and pastes it if Browline is allowed to.
    func pasteNext() {
        collecting = false
        while let id = queue.first {
            queue.removeFirst()
            guard let item = store.item(id), clipboard.copy(item, moveToTop: false) else { continue }
            ClipboardMonitor.pressPaste()
            return
        }
        NSSound.beep()
    }

    func toggleQueued(_ item: ClipItem) {
        if queue.contains(item.id) { queue.removeAll { $0 == item.id } } else { queue.append(item.id) }
    }

    /// Opens the new snippet for editing. Starts from a clip, or empty.
    func newSnippet(from item: ClipItem? = nil) {
        let s = ClipItem.snippet(name: item.map { String($0.title.prefix(30)) } ?? "New snippet", text: item?.text ?? "")
        store.saveSnippet(s)
        clipMode = .snippets
        selection = s.id
    }

    func delete(_ item: ClipItem) {
        // A snippet was written by hand, so it takes a second press.
        if item.name != nil, confirmingDelete != item.id { confirmingDelete = item.id; return }
        confirmingDelete = nil
        queue.removeAll { $0 == item.id }
        let list = clips
        if selection == item.id, let i = list.firstIndex(where: { $0.id == item.id }) {
            selection = (list[safe: i + 1] ?? list[safe: i - 1])?.id
        }
        if item.name != nil { store.deleteSnippet(item.id) } else { store.delete(item.id) }
    }

    func addToShelf(_ urls: [URL]) {
        let new = urls.map(\.path).filter { !prefs.shelf.contains($0) }
        prefs.shelf.insert(contentsOf: new, at: 0)
        tab = .shelf
    }
}
