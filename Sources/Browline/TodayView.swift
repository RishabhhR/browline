import EventKit
import NotchCore
import SwiftUI

struct TodayView: View {
    let model: NotchModel

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            MediaCard(media: model.media).frame(width: 186)
            AgendaView(model: model, day: model.day).frame(maxWidth: .infinity)
            WeatherCard(weather: model.weather, prefs: model.prefs) { model.tab = .weather }.frame(width: 112)
        }
    }
}

private struct MediaCard: View {
    @ObservedObject var media: MediaService

    var body: some View {
        if let n = media.now {
            VStack(alignment: .leading, spacing: 9) {
                Button { media.openPlayer() } label: { Artwork(image: media.artwork, size: 64) }
                    .buttonStyle(.plain).help("Open player").accessibilityLabel("Open player")
                VStack(alignment: .leading, spacing: 1) {
                    Text(n.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).help(n.title)
                    if !n.artist.isEmpty { Text(n.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
                }
                if n.duration > 0 { ProgressRow(now: n, seek: media.seek) }
                HStack(spacing: 10) {
                    IconButton("Previous", "backward.fill", size: 14) { media.send(.previous) }
                    IconButton(n.playing ? "Pause" : "Play", n.playing ? "pause.fill" : "play.fill", size: 18) { media.send(.toggle) }
                    IconButton("Next", "forward.fill", size: 14) { media.send(.next) }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            EmptyNote(symbol: "music.note", title: "Nothing playing", detail: "Play something in any app and it shows up here.")
        }
    }
}

private struct ProgressRow: View {
    let now: NowPlaying, seek: (Double) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let p = now.position(at: t.date)
            VStack(spacing: 3) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(.white.opacity(0.9)).frame(width: g.size.width * p / now.duration)
                    }
                    .frame(height: 4).frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { at in seek(now.duration * min(max(at.x / g.size.width, 0), 1)) }
                }
                .frame(height: 10)
                HStack {
                    Text(Clock.text(p)); Spacer(); Text(Clock.text(now.duration))
                }
                .font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

private struct AgendaView: View {
    let model: NotchModel
    @ObservedObject var day: DayService

    private var days: [Date] {
        let today = Calendar.current.startOfDay(for: .now)
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { d in
                    let selected = d == day.day
                    Button { day.day = d } label: {
                        VStack(spacing: 2) {
                            Text(d, format: .dateTime.weekday(.narrow)).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                            Text(d, format: .dateTime.day()).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                                .frame(width: 24, height: 24)
                                .background(.white.opacity(selected ? 1 : 0), in: Circle())
                                .foregroundStyle(selected ? .black : .white)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(d.formatted(date: .complete, time: .omitted))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            content
            if day.reminderAccess == .fullAccess { QuickAdd(model: model, day: day) }
        }
    }

    @ViewBuilder private var content: some View {
        if day.eventAccess == .notDetermined {
            VStack(spacing: 8) {
                Text("See your events and reminders here").font(.system(size: 12, weight: .medium))
                PillButton("Connect Calendar", symbol: "calendar") { day.connect() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if day.eventAccess != .fullAccess, day.reminderAccess != .fullAccess {
            VStack(spacing: 8) {
                Text("Calendar access is off").font(.system(size: 12, weight: .medium))
                PillButton("Open System Settings") { SystemSettings.open("Privacy_Calendars") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if day.events.isEmpty, day.reminders.isEmpty {
            Text(day.isToday ? "Nothing on today" : "Nothing planned").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(day.events) { EventRow(event: $0).id($0.id) }
                        ForEach(day.reminders) { r in ReminderRow(reminder: r) { day.complete(r) }.id(r.id) }
                    }
                }
                .scrollIndicators(.never)
                // Start at what is still to come; finished events are a scroll up.
                .onAppear {
                    guard day.isToday, day.events.contains(where: { !$0.allDay && $0.end < .now }) else { return }
                    if let id = day.events.first(where: { !$0.allDay && $0.end >= .now })?.id ?? day.reminders.first?.id { proxy.scrollTo(id, anchor: .top) }
                }
            }
        }
    }
}

private struct QuickAdd: View {
    let model: NotchModel, day: DayService
    @State private var text = ""
    @State private var note: String?
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Add a reminder", text: $text, prompt: Text(""))
            .textFieldStyle(.plain).font(.system(size: 12)).focused($focused)
            .background(alignment: .leading) {
                if text.isEmpty { Text(note ?? "Add a reminder, like “Call Sam at 5pm”").lineLimit(1).foregroundStyle(note == nil ? .white.opacity(0.55) : .green).accessibilityHidden(true) }
            }
            .padding(.horizontal, 9).frame(height: 24)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            .onChange(of: focused) { _, on in model.typing = on }
            .onChange(of: text) { _, new in if !new.isEmpty { note = nil } }
            .onSubmit {
                guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                guard let due = day.add(text) else { NSSound.beep(); return }
                text = ""; note = "Added for \(due)"
            }
    }
}

private struct EventRow: View {
    let event: DayService.Event

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { t in
            let past = !event.allDay && event.end < t.date
            HStack(spacing: 8) {
                Capsule().fill(Color(nsColor: event.color)).frame(width: 3, height: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text(time).font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let link = event.link, !past { PillButton("Join", symbol: "video.fill") { NSWorkspace.shared.open(link) } }
            }
            .opacity(past ? 0.5 : 1)
        }
        .help(event.title)
    }

    private var time: String {
        let when = event.allDay ? "All day" : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))"
        guard event.link == nil, let place = event.place, !place.isEmpty else { return when }
        return "\(when) · \(place.split(separator: "\n").first ?? "")"
    }
}

private struct ReminderRow: View {
    let reminder: DayService.Reminder, complete: () -> Void
    @State private var done = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                done = true
                complete()
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain).help("Mark as done").accessibilityLabel("Mark \(reminder.title) as done")
            Text(reminder.title).font(.system(size: 12)).lineLimit(1).help(reminder.title)
            Spacer(minLength: 4)
            if let due = reminder.due, reminder.hasTime || reminder.overdue {
                Text(reminder.overdue && !Calendar.current.isDateInToday(due) ? due.formatted(.dateTime.day().month()) : due.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 10)).monospacedDigit().foregroundStyle(reminder.overdue ? Color.orange : .white.opacity(0.6))
            }
        }
    }
}

private struct WeatherCard: View {
    @ObservedObject var weather: WeatherService
    @ObservedObject var prefs: Prefs
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            if let f = weather.forecast, let place = prefs.place {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(place.name).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    Text(prefs.degrees(f.current.temperature_2m)).font(.system(size: 38, weight: .light)).monospacedDigit()
                    SkyIcon(sky: f.sky, size: 16)
                    Text(f.sky.label).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    if let d = f.days.first {
                        Text("H \(prefs.degrees(d.high))  L \(prefs.degrees(d.low))").font(.system(size: 11)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                    }
                    if let aqi = weather.aqi {
                        Text("AQI \(aqi)").font(.system(size: 11)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).contentShape(Rectangle())
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "cloud.sun").font(.system(size: 20)).foregroundStyle(.white.opacity(0.55))
                    Text(weather.isSetUp ? "Weather unavailable" : "Set up weather").font(.system(size: 11, weight: .semibold)).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain).help("Open weather")
    }
}

extension Prefs {
    func degrees(_ celsius: Double) -> String { "\(Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()))°" }
}

enum SystemSettings {
    static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
