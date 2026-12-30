import AppKit
import EventKit
import NotchCore

/// Events and reminders from the Mac's own Calendar and Reminders.
@MainActor
final class DayService: ObservableObject {
    struct Event: Identifiable, Equatable {
        var id: String, title: String, start: Date, end: Date, allDay: Bool, color: NSColor, place: String?, link: URL?
    }
    struct Reminder: Identifiable, Equatable {
        var id: String, title: String, due: Date?, hasTime: Bool, overdue: Bool
    }
    struct CalendarInfo: Identifiable, Equatable { var id: String, title: String, account: String, color: NSColor }

    @Published private(set) var events: [Event] = []
    @Published private(set) var reminders: [Reminder] = []
    @Published private(set) var next: Event?
    @Published private(set) var calendars: [CalendarInfo] = []
    @Published private(set) var eventAccess = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var reminderAccess = EKEventStore.authorizationStatus(for: .reminder)
    @Published var day = Calendar.current.startOfDay(for: .now) { didSet { reload() } }

    private let store = EKEventStore()
    private let prefs: Prefs
    private var showingSamples = false
    private var today = Calendar.current.startOfDay(for: .now)

    init(prefs: Prefs) {
        self.prefs = prefs
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    var isToday: Bool { Calendar.current.isDateInToday(day) }

    func connect() {
        Task {
            if eventAccess == .notDetermined { _ = try? await store.requestFullAccessToEvents() }
            if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined { _ = try? await store.requestFullAccessToReminders() }
            store.reset()
            reload()
        }
    }

    /// Moves back to today after midnight, then reloads.
    func tick() {
        let start = Calendar.current.startOfDay(for: .now)
        if start != today { today = start; day = start } else { reload() }
    }

    func reload() {
        if showingSamples { return }
        eventAccess = EKEventStore.authorizationStatus(for: .event)
        reminderAccess = EKEventStore.authorizationStatus(for: .reminder)
        let cal = Calendar.current
        let dayEnd = cal.date(byAdding: .day, value: 1, to: day)!

        if eventAccess == .fullAccess {
            let all = store.calendars(for: .event)
            calendars = all.map { .init(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title, color: $0.color) }
                .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
            let shown = all.filter { !prefs.hiddenCalendars.contains($0.calendarIdentifier) }
            events = fetch(from: day, to: dayEnd, in: shown)
            next = fetch(from: .now, to: Date.now.addingTimeInterval(86_400), in: shown).first { !$0.allDay && $0.end > .now }
        } else {
            events = []; next = nil; calendars = []
        }

        guard reminderAccess == .fullAccess else { reminders = []; return }
        let from = isToday ? nil : day
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: from, ending: dayEnd, calendars: nil)
        let wanted = day
        store.fetchReminders(matching: predicate) { [weak self] found in
            let list = (found ?? []).map { r -> Reminder in
                let due = r.dueDateComponents.flatMap { cal.date(from: $0) }
                let hasTime = r.dueDateComponents?.hour != nil
                let late = due.map { hasTime ? $0 < .now : $0 < cal.startOfDay(for: .now) } ?? false
                return Reminder(id: r.calendarItemIdentifier, title: r.title ?? "Untitled", due: due, hasTime: hasTime, overdue: late)
            }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            Task { @MainActor in
                guard let self, self.day == wanted, self.reminders != list else { return }
                self.reminders = list
            }
        }
    }

    private func fetch(from: Date, to: Date, in calendars: [EKCalendar]) -> [Event] {
        guard !calendars.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: calendars))
            .filter { e in e.status != .canceled && e.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .map { e in
                Event(id: "\(e.eventIdentifier ?? e.calendarItemIdentifier)-\(e.startDate.timeIntervalSince1970)", title: e.title ?? "Untitled",
                      start: e.startDate, end: e.endDate, allDay: e.isAllDay, color: e.calendar.color,
                      place: e.location, link: MeetingLink.find(in: [e.url?.absoluteString, e.location, e.notes]))
            }
    }

    /// Test runs only: made-up events, so the layout can be checked without calendar access.
    func showSamples() {
        showingSamples = true
        func e(_ t: String, _ from: Double, _ to: Double, _ c: NSColor, allDay: Bool = false, place: String? = nil, link: String? = nil) -> Event {
            Event(id: t, title: t, start: .now.addingTimeInterval(from * 60), end: .now.addingTimeInterval(to * 60), allDay: allDay, color: c, place: place, link: link.flatMap(URL.init))
        }
        eventAccess = .fullAccess; reminderAccess = .fullAccess
        events = [e("Christmas Day", 0, 1440, .systemGreen, allDay: true), e("Breakfast", -90, -30, .systemOrange, place: "Home"),
                  e("Weekly planning with the whole design team", 12, 42, .systemBlue, link: "https://meet.google.com/abc-defg-hij"), e("Gym", 300, 360, .systemPurple, place: "Riverside Gym")]
        reminders = [Reminder(id: "a", title: "Pay electricity bill", due: .now.addingTimeInterval(-90_000), hasTime: false, overdue: true),
                     Reminder(id: "b", title: "Call the bank", due: .now.addingTimeInterval(7200), hasTime: true, overdue: false)]
        next = events[2]
    }

    /// Adds a reminder from a line like "Call the bank tomorrow at 5pm". Returns when it is due, or nil if it wasn't saved.
    func add(_ text: String) -> String? {
        guard let q = QuickReminder(text, day: day) else { return nil }
        if showingSamples { reminders.append(.init(id: UUID().uuidString, title: q.title, due: q.due, hasTime: q.hasTime, overdue: false)) }
        else {
            let r = EKReminder(eventStore: store)
            r.title = q.title
            r.calendar = store.defaultCalendarForNewReminders()
            r.dueDateComponents = Calendar.current.dateComponents(q.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: q.due)
            if q.hasTime { r.addAlarm(EKAlarm(absoluteDate: q.due)) }
            do { try store.save(r, commit: true) } catch { return nil }
            reload()
        }
        let date = Calendar.current.isDateInToday(q.due) ? "today" : q.due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return q.hasTime ? "\(date), \(q.due.formatted(date: .omitted, time: .shortened))" : date
    }

    func complete(_ reminder: Reminder) {
        guard let r = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else { return }
        r.isCompleted = true
        do {
            try store.save(r, commit: true)
            reminders.removeAll { $0.id == reminder.id }
        } catch { NSSound.beep() }
    }
}
