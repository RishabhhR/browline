import Foundation
import Testing
@testable import NotchCore

@MainActor
struct ClipboardStoreTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "notchdeck-test-\(UUID().uuidString)")

    @Test func repeatMovesToTopAndKeepsPin() {
        let s = ClipboardStore(folder: folder)
        s.add(.text("one")); s.togglePin(s.items[0].id)
        s.add(.text("two")); s.add(.text("one"))
        #expect(s.items.map(\.text) == ["one", "two"])
        #expect(s.items[0].pinned)
    }

    @Test func limitDropsOldestButNotPinned() {
        let s = ClipboardStore(folder: folder, maxItems: 2)
        s.add(.text("keep")); s.togglePin(s.items[0].id)
        for t in ["a", "b", "c"] { s.add(.text(t)) }
        #expect(s.items.map(\.text) == ["c", "b", "keep"])
    }

    @Test func survivesRelaunchWithPrivatePermissions() throws {
        let a = ClipboardStore(folder: folder)
        a.add(.text("saved"))
        #expect(ClipboardStore(folder: folder).items == a.items)
        let mode = try FileManager.default.attributesOfItem(atPath: folder.appending(path: "history.json").path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func unreadableHistoryIsSetAside() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appending(path: "history.json"))
        let s = ClipboardStore(folder: folder)
        s.add(.text("new"))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains { $0.hasPrefix("history.unreadable") })
    }

    @Test func deletingAnImageRemovesItsFile() throws {
        let s = ClipboardStore(folder: folder)
        let item = ClipItem.image(Data([1, 2, 3]), width: 1, height: 1)
        s.add(item, imageData: Data([1, 2, 3]))
        let url = try #require(s.imageURL(for: item))
        #expect(FileManager.default.fileExists(atPath: url.path))
        s.delete(item.id)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func expiryAndClearSparePinned() {
        let s = ClipboardStore(folder: folder, keepDays: 7)
        let old = Date.now.addingTimeInterval(-8 * 86_400)
        s.add(.text("pinned", date: old)); s.togglePin(s.items[0].id)
        s.add(.text("old", date: old)); s.add(.text("fresh"))
        s.pruneExpired()
        #expect(s.items.map(\.text) == ["fresh", "pinned"])
        s.clearUnpinned()
        #expect(s.items.map(\.text) == ["pinned"])
    }

    @Test func searchMatchesEveryWordAndSource() {
        let s = ClipboardStore(folder: folder)
        s.add(.text("Quarterly report draft", sourceName: "Notes")); s.add(.text("report"))
        #expect(s.search("REPORT quarterly").count == 1)
        #expect(s.search("notes").count == 1)
        #expect(s.search("").count == 2)
    }
}

struct LogicTests {
    @Test(arguments: [("#ff8800", ClipItem.Kind.color), ("#fff", .color), ("#ffff", .text), ("https://a.com/x", .link),
                      ("see https://a.com", .text), ("http://", .text), ("hello", .text)])
    func classifies(_ s: String, _ kind: ClipItem.Kind) { #expect(ClipItem.text(s).kind == kind) }

    @Test func secretsAreIgnored() {
        #expect(ClipPrivacy.shouldIgnore(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], sourceBundleID: nil, excludedApps: []))
        #expect(ClipPrivacy.shouldIgnore(types: [], sourceBundleID: "com.apple.passwords", excludedApps: ClipPrivacy.defaultExcludedApps))
        #expect(!ClipPrivacy.shouldIgnore(types: ["public.utf8-plain-text"], sourceBundleID: "com.apple.Notes", excludedApps: ClipPrivacy.defaultExcludedApps))
    }

    @Test func findsMeetingLinks() {
        #expect(MeetingLink.find(in: [nil, "Join: https://meet.google.com/abc-defg-hij."])?.absoluteString == "https://meet.google.com/abc-defg-hij")
        #expect(MeetingLink.find(in: ["<https://acme.zoom.us/j/123?pwd=x>"])?.absoluteString == "https://acme.zoom.us/j/123?pwd=x")
        #expect(MeetingLink.find(in: ["https://example.com/zoom.us/j/1", "Room 4"]) == nil)
    }

    @Test func countdowns() {
        let now = Date(timeIntervalSince1970: 0)
        func t(_ s: Double) -> String { Countdown.text(to: now.addingTimeInterval(s), end: now.addingTimeInterval(s + 1800), now: now) }
        #expect(t(61) == "2m"); #expect(t(3600) == "1h"); #expect(t(5400) == "1h 30m"); #expect(t(-60) == "now"); #expect(t(-3600) == "ended")
        #expect(Clock.text(65) == "1:05"); #expect(Clock.text(3700) == "1:01:40"); #expect(Clock.text(.nan) == "0:00")
    }

    @Test func notchGeometry() {
        let g = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956), safeTop: 32,
                              left: CGRect(x: 0, y: 924, width: 645.5, height: 32), right: CGRect(x: 824.5, y: 924, width: 645.5, height: 32), menuBarHeight: 32)
        #expect(g.hasNotch); #expect(g.notch == CGSize(width: 179, height: 32)); #expect(g.rect(g.notch).minX == 645.5)
        let flat = NotchGeometry(screen: CGRect(x: -677, y: 956, width: 2560, height: 1440), safeTop: 0, left: nil, right: nil, menuBarHeight: 0)
        #expect(!flat.hasNotch); #expect(flat.rect(flat.notch).maxY == 2396)
    }

    @Test func forecastSkipsPastAndMissingHours() throws {
        let json = """
        {"utc_offset_seconds":19800,"current":{"temperature_2m":17,"apparent_temperature":16,"relative_humidity_2m":50,"wind_speed_10m":4,"weather_code":0,"is_day":0},
        "hourly":{"time":[0,3600,7200,10800],"temperature_2m":[1,2,null,4],"weather_code":[0,1,2,3],"is_day":[0,0,1,1],"precipitation_probability":[0,10,20,null]},
        "daily":{"time":[0],"weather_code":[61],"temperature_2m_max":[24],"temperature_2m_min":[14],"precipitation_probability_max":[80]}}
        """
        let f = try JSONDecoder().decode(Forecast.self, from: Data(json.utf8))
        #expect(f.hours(from: Date(timeIntervalSince1970: 5000), count: 5).map(\.temperature) == [2, 4])
        #expect(f.days.first?.sky.label == "Rain"); #expect(f.sky.symbol == "moon.stars.fill")
    }
}
