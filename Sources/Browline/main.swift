import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Prefs()
    private var notch: NotchController!
    private var hotKey: HotKey?
    private var pasteKey: HotKey?
    private var settings: NSWindow?
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        notch = NotchController(prefs: prefs)
        let model = notch.model
        model.openSettings = { [weak self] in self?.showSettings() }
        model.clipboard.start()
        model.media.start()

        prefs.$hotKeyEnabled.sink { [weak self] on in self?.setHotKey(on) }.store(in: &bag)
        prefs.$maxClips.dropFirst().sink { model.store.maxItems = $0 }.store(in: &bag)
        prefs.$keepDays.dropFirst().sink { model.store.keepDays = $0 }.store(in: &bag)
        prefs.$hiddenCalendars.dropFirst().receive(on: RunLoop.main).sink { _ in model.day.reload() }.store(in: &bag)

        // The paste shortcut is only taken while there is something to paste.
        model.$queue.map(\.isEmpty).removeDuplicates().sink { [weak self] empty in
            self?.pasteKey?.stop()
            self?.pasteKey = empty ? nil : HotKey(keyCode: kVK_ANSI_B, modifiers: controlKey | cmdKey, id: 2) { model.pasteNext() }
        }.store(in: &bag)
        prefs.$mirrorNotifications.sink { model.notifications.set($0) }.store(in: &bag)
        connectAlerts(model)
        NSApp.mainMenu = Self.editMenu()

        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.tick() }.store(in: &bag)
        tick()
    }

    private func connectAlerts(_ model: NotchModel) {
        let prefs = prefs, notch = notch!
        model.battery.onAlert = { alert in
            guard prefs.powerAlerts else { return }
            let level = model.battery.percent.map { "\($0)%" } ?? ""
            switch alert {
            case .pluggedIn: notch.post(.init(icon: .symbol("battery.100percent.bolt", .systemGreen), title: "Charging", detail: level, seconds: 2.5, tab: .today))
            case .full: notch.post(.init(icon: .symbol("battery.100percent", .systemGreen), title: "Fully charged", detail: "You can unplug your Mac", tab: .today))
            case .low(let p): notch.post(.init(icon: .symbol("battery.25percent", .systemRed), title: "Battery low", detail: "\(p)% left", seconds: 6, tab: .today))
            }
        }
        model.audio.onConnect = { name, battery in
            guard prefs.deviceAlerts else { return }
            notch.post(.init(icon: .symbol("headphones", .white), title: name, detail: battery.map { "Connected · \($0)% battery" } ?? "Connected", seconds: 3, tab: .today))
        }
        model.focus.onEnd = { minutes in
            NSSound(named: "Glass")?.play()
            notch.post(.init(icon: .symbol("timer", .systemOrange), title: "Time's up", detail: "\(minutes) minutes done", seconds: 8, tab: .focus))
        }
        model.agents.onChange = { s in
            guard prefs.agentAlerts else { return }
            // No need to announce what is already in front of you.
            let inFront = s.host != nil && s.host == NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            switch s.state {
            case .working: break
            case .waiting: notch.post(.init(icon: .symbol("hand.raised.fill", .systemOrange), title: "\(s.agent.name) needs you", detail: s.folder, seconds: 8, app: s.host))
            case .finished: if !inFront { notch.post(.init(icon: .symbol("checkmark.circle.fill", .systemGreen), title: "\(s.agent.name) finished", detail: s.folder, app: s.host)) }
            case .failed: notch.post(.init(icon: .symbol("exclamationmark.triangle.fill", .systemRed), title: "\(s.agent.name) stopped with an error", detail: s.folder, app: s.host))
            }
        }
        model.notifications.onNew = { n in
            notch.post(.init(icon: .app(n.bundleID ?? ""), title: n.text.title, detail: n.text.body.isEmpty ? n.text.app : n.text.body, app: n.bundleID))
        }
        model.battery.start()
        model.audio.start()
        model.agents.start()
    }

    /// Never seen, because the app has no menu bar, but text fields need it for ⌘C, ⌘V, ⌘A and ⌘Z.
    private static func editMenu() -> NSMenu {
        let menu = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        item.submenu = edit
        menu.addItem(item)
        return menu
    }

    private func tick() {
        let model = notch.model
        model.day.tick()
        model.weather.refresh()
        model.battery.refresh()
        model.agents.reload()
        model.store.pruneExpired()
        notch.updateActivity()
    }

    private func setHotKey(_ on: Bool) {
        hotKey?.stop()
        hotKey = on ? HotKey(keyCode: kVK_ANSI_V, modifiers: controlKey | cmdKey) { [weak self] in self?.notch.toggleClipboard() } : nil
    }

    func applicationWillTerminate(_ notification: Notification) { notch.model.media.stop() }

    /// Opening the app again is the way back to Settings, since there is no Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// browline://today, /clipboard, /weather, /shelf, /focus, /updates, /settings, /close. For Shortcuts and scripts.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let host = urls.first?.host() else { return }
        if host == "test", Prefs.profile != nil, let url = urls.first { notch.runTest(url) ; return }
        if host == "settings" { showSettings() }
        else if host == "close" { notch.close() }
        else if let tab = NotchModel.Tab(rawValue: host) { notch.open(tab, keyboard: true) }
    }

    private func showSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: notch.model, prefs: prefs)))
            w.title = "Browline Settings"
            w.styleMask = [.titled, .closable]
            w.setContentSize(NSSize(width: 480, height: 620))
            w.isReleasedWhenClosed = false
            w.center()
            settings = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }
}

// Started by a coding agent's hook: note what it is doing and leave.
if let i = CommandLine.arguments.firstIndex(of: "--agent-event"), let name = CommandLine.arguments[safe: i + 1] {
    MainActor.assumeIsolated { AgentService.record(name) }
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
