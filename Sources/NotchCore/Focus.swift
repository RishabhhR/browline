import Foundation

/// A countdown that survives sleep, because it remembers when it ends and not how long it has run.
public struct FocusClock: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case idle, running(ends: Date), paused(left: TimeInterval) }

    public private(set) var phase: Phase = .idle
    public private(set) var length: TimeInterval = 0

    public init() {}

    public func left(at now: Date = .now) -> TimeInterval {
        switch phase {
        case .idle: 0
        case .running(let ends): max(0, ends.timeIntervalSince(now))
        case .paused(let left): left
        }
    }

    public var isRunning: Bool { if case .running = phase { true } else { false } }

    public mutating func start(minutes: Int, now: Date = .now) {
        length = TimeInterval(minutes * 60)
        phase = .running(ends: now.addingTimeInterval(length))
    }

    public mutating func toggle(now: Date = .now) {
        switch phase {
        case .idle: break
        case .running: phase = .paused(left: left(at: now))
        case .paused(let left): phase = .running(ends: now.addingTimeInterval(left))
        }
    }

    public mutating func add(minutes: Int, now: Date = .now) {
        let extra = TimeInterval(minutes * 60)
        switch phase {
        case .idle: return
        case .running(let ends): phase = .running(ends: max(ends, now).addingTimeInterval(extra))
        case .paused(let left): phase = .paused(left: left + extra)
        }
        length += extra
    }

    public mutating func stop() { phase = .idle; length = 0 }

    /// Seconds rounded up, so a new 25 minute timer starts at 25:00 and ends on 0:00.
    public static func text(_ left: TimeInterval) -> String { Clock.text(left.rounded(.up)) }
}

/// Turns "Call the bank tomorrow at 5pm" into a title and a due date.
public struct QuickReminder: Equatable, Sendable {
    public var title: String
    public var due: Date
    public var hasTime: Bool

    /// Without a date in the text, the reminder is due on `day`.
    public init?(_ text: String, day: Date, now: Date = .now) {
        let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !whole.isEmpty else { return nil }
        title = whole; due = day; hasTime = false

        let range = NSRange(whole.startIndex..., in: whole)
        guard let found = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue).firstMatch(in: whole, range: range),
              var date = found.date, let r = Range(found.range, in: whole) else { return }
        let words = String(whole[r])
        var rest = whole
        rest.removeSubrange(r)
        rest = rest.replacing(/\s+(?:at|on|by|for|due)\s*$/.ignoresCase(), with: "").replacing(/\s{2,}/, with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,-"))
        guard !rest.isEmpty else { return }
        let timed = words.contains(/\d\s*(?:am|pm)\b|\d:\d\d|\bat \d|noon|midnight|morning|afternoon|evening|tonight/.ignoresCase())
        let cal = Calendar.current
        if timed, date < now, cal.isDate(date, inSameDayAs: now), !words.localizedCaseInsensitiveContains("today") {
            date = cal.date(byAdding: .day, value: 1, to: date) ?? date
        }
        title = rest; hasTime = timed; due = timed ? date : cal.startOfDay(for: date)
    }
}

public enum PowerAlert: Equatable, Sendable {
    case pluggedIn, full, low(Int)

    public static func between(_ old: (percent: Int, plugged: Bool), _ new: (percent: Int, plugged: Bool)) -> PowerAlert? {
        if new.plugged {
            if !old.plugged { return .pluggedIn }
            return new.percent >= 100 && old.percent < 100 ? .full : nil
        }
        for limit in [10, 20] where new.percent <= limit && old.percent > limit { return .low(new.percent) }
        return nil
    }
}

/// The words in one notification banner, as macOS exposes them to assistive apps.
public struct BannerText: Equatable, Hashable, Sendable {
    public var app: String, title: String, body: String

    /// `texts` are the banner's labels in reading order, with macOS's identifier for each when it has one.
    public init?(summary: String?, texts: [(id: String?, text: String)]) {
        func named(_ id: String) -> String? { texts.first { $0.id == id }?.text }
        let plain = texts.map(\.text).filter { !$0.isEmpty }
        let title = named("title") ?? plain.first ?? ""
        let body = [named("subtitle"), named("body")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        guard !title.isEmpty else { return nil }
        self.title = title
        self.body = body.isEmpty ? plain.dropFirst().joined(separator: " · ") : body
        // The summary reads "App, title, body".
        if let summary, let cut = summary.range(of: ", " + title) { app = String(summary[..<cut.lowerBound]) }
        else { app = summary?.split(separator: ",").first.map(String.init) ?? "" }
        if app == title { app = "" }
    }
}
