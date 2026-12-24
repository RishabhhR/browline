import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Prefs()
    private var notch: NotchController!
    private var hotKey: HotKey?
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

        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.tick() }.store(in: &bag)
        tick()
    }

    private func tick() {
        let model = notch.model
        model.day.tick()
        model.weather.refresh()
        model.battery.refresh()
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

    /// notchdeck://today, /clipboard, /weather, /shelf, /settings, /close. For Shortcuts and scripts.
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
            w.title = "NotchDeck Settings"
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

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
