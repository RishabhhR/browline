import Foundation
import Testing
@testable import NotchCore

struct FocusTests {
    let t0 = Date(timeIntervalSince1970: 1000)

    @Test func timerPausesAndExtends() {
        var c = FocusClock()
        c.start(minutes: 25, now: t0)
        #expect(FocusClock.text(c.left(at: t0.addingTimeInterval(0.4))) == "25:00")
        c.toggle(now: t0.addingTimeInterval(60)); #expect(c.left(at: t0.addingTimeInterval(9999)) == 1440); #expect(!c.isRunning)
        c.toggle(now: t0.addingTimeInterval(100)); c.add(minutes: 5, now: t0.addingTimeInterval(100))
        #expect(c.left(at: t0.addingTimeInterval(100)) == 1740); #expect(c.length == 1800)
        #expect(c.left(at: t0.addingTimeInterval(9999)) == 0)
        c.stop(); #expect(c.phase == .idle)
    }

    @Test func quickReminders() throws {
        let cal = Calendar.current, now = Date.now, day = cal.startOfDay(for: now)
        let plain = try #require(QuickReminder("  Buy 12 eggs ", day: day)); #expect(plain == QuickReminder("Buy 12 eggs", day: day)); #expect(plain.due == day && !plain.hasTime)
        let timed = try #require(QuickReminder("Call the bank tomorrow at 5pm", day: day))
        #expect(timed.title == "Call the bank"); #expect(timed.hasTime)
        #expect(cal.component(.hour, from: timed.due) == 17); #expect(cal.isDateInTomorrow(timed.due))
        let dated = try #require(QuickReminder("Pay rent tomorrow", day: day))
        #expect(dated.title == "Pay rent"); #expect(!dated.hasTime); #expect(cal.isDateInTomorrow(dated.due))
        #expect(QuickReminder("tomorrow", day: day)?.title == "tomorrow"); #expect(QuickReminder("   ", day: day) == nil)
        #expect(QuickReminder("Stretch at 3:00 pm", day: day)!.due > now)
    }

    @Test func powerAlerts() {
        #expect(PowerAlert.between((50, false), (50, true)) == .pluggedIn); #expect(PowerAlert.between((99, true), (100, true)) == .full)
        #expect(PowerAlert.between((21, false), (20, false)) == .low(20)); #expect(PowerAlert.between((20, false), (19, false)) == nil)
        #expect(PowerAlert.between((25, false), (9, false)) == .low(9)); #expect(PowerAlert.between((50, true), (50, false)) == nil)
    }

    @Test func banners() throws {
        let b = try #require(BannerText(summary: "Messages, Asha, See you, at 5", texts: [("title", "Asha"), ("body", "See you, at 5")]))
        #expect(b.app == "Messages"); #expect(b.title == "Asha"); #expect(b.body == "See you, at 5")
        let bare = try #require(BannerText(summary: nil, texts: [(nil, "Build done"), (nil, "All good")]))
        #expect(bare.title == "Build done"); #expect(bare.body == "All good"); #expect(bare.app.isEmpty)
        #expect(BannerText(summary: "x", texts: []) == nil)
    }
}

struct AgentTests {
    let script = "/Users/me/Library/Application Support/Browline/agent-event"

    func change(_ json: String) -> AgentSession.Change { AgentSession.change(agent: .claude, input: Data(json.utf8), now: .distantPast) }

    @Test func eventsBecomeStates() {
        func state(_ event: String, _ extra: String = "") -> AgentSession.State? {
            if case .set(let s) = change(#"{"session_id":"ab-1","cwd":"/x/My App","hook_event_name":"\#(event)"\#(extra)}"#) { #expect(s.folder == "My App"); return s.state }
            return nil
        }
        #expect(state("UserPromptSubmit") == .working); #expect(state("PermissionRequest") == .waiting); #expect(state("Stop") == .finished); #expect(state("StopFailure") == .failed)
        #expect(state("Notification", #","notification_type":"permission_prompt""#) == .waiting); #expect(state("Notification", #","notification_type":"idle_prompt""#) == nil)
        #expect(change(#"{"session_id":"ab-1","hook_event_name":"SessionEnd"}"#) == .remove(id: "claude-ab-1"))
        #expect(change("not json") == .ignore); #expect(change(#"{"session_id":"../..","hook_event_name":"Stop"}"#) == .ignore)
        if case .set(let s) = change(#"{"session_id":"../../etc/x","hook_event_name":"Stop"}"#) { #expect(s.id == "claude-etcx") } else { Issue.record("dropped") }
    }

    @Test func hooksKeepEverythingElse() throws {
        let mine = """
        {
          "zeta": 1.10,
          "model": "opus/x",
          "hooks": {
            "Stop": [
              {
                "hooks": [
                  {
                    "type": "command",
                    "command": "say \\"done\\" é"
                  }
                ]
              }
            ]
          },
          "alpha": [
            true,
            null
          ]
        }

        """
        let on = try HookFile.connect(mine, agent: .claude, script: script)
        #expect(HookFile.isConnected(on, script: script)); #expect(!HookFile.isConnected(mine, script: script))
        #expect(try HookFile.connect(on, agent: .claude, script: script) == on)
        #expect(try HookFile.disconnect(on, script: script) == mine)
        let stop = ((try JSONSerialization.jsonObject(with: Data(on.utf8)) as! [String: Any])["hooks"] as! [String: Any])["Stop"] as! [Any]
        #expect(stop.count == 2)
        #expect(try HookFile.disconnect(HookFile.connect("", agent: .codex, script: script), script: script) == "{}\n")
        #expect(throws: (any Error).self) { try HookFile.connect("{ // comment\n}", agent: .claude, script: script) }
        #expect(throws: (any Error).self) { try HookFile.connect("[]", agent: .claude, script: script) }
    }
}

@MainActor
struct ClipboardPackTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "browline-test-\(UUID().uuidString)")

    @Test func imagesAreFoundByTheirWords() {
        let s = ClipboardStore(folder: folder)
        s.add(.image(Data([1]), width: 2, height: 2), imageData: Data([1])); s.add(.text("other"))
        s.setImageText(s.items[1].id, "Invoice 4471 total due")
        #expect(s.search("invoice due").map(\.kind) == [.image]); #expect(ClipboardStore(folder: folder).search("4471").count == 1)
    }

    @Test func snippetsStaySeparate() {
        let s = ClipboardStore(folder: folder, maxItems: 1)
        var a = ClipItem.snippet(name: "Address", text: "1 Main St"); s.saveSnippet(a)
        s.add(.text("1 Main St")); s.add(.text("next")); s.clearUnpinned()
        #expect(s.items.isEmpty); #expect(s.searchSnippets("address").count == 1); #expect(s.search("Main").isEmpty)
        a.text = "2 Main St"; s.saveSnippet(a)
        #expect(ClipboardStore(folder: folder).snippets.map(\.text) == ["2 Main St"])
        s.deleteSnippet(a.id); #expect(ClipboardStore(folder: folder).snippets.isEmpty)
    }

    @Test func readsHistoryFromOlderVersions() throws {
        let s = ClipboardStore(folder: folder); s.add(.text("old"))
        let url = folder.appending(path: "history.json")
        #expect(!(try String(contentsOf: url, encoding: .utf8)).contains("imageText"))
        #expect(ClipboardStore(folder: folder).items.count == 1)
    }

    @Test func sessionKeepsItsFirstFolderAndApp() {
        func s(_ folder: String, _ host: String?, id: String = "1") -> AgentSession { .init(agent: .codex, session: id, folder: folder, state: .working, date: .distantPast, host: host) }
        #expect(s("api", nil).following(nil) == s("api", nil))
        #expect(s("api", nil).following(s("site", "a.b")) == s("site", "a.b"))
        #expect(s("api", "c.d").following(s("", "a.b")) == s("api", "c.d"))
        #expect(s("api", nil).following(s("site", "a.b", id: "2")) == s("api", nil))
    }

    @Test func helperBelongsToItsOutermostApp() {
        #expect(HostApp.appPath("/Applications/A.app/Contents/Resources/B.app/Contents/MacOS/b") == "/Applications/A.app")
        #expect(HostApp.appPath("/bin/zsh") == nil); #expect(HostApp.appPath("") == nil)
    }
}
