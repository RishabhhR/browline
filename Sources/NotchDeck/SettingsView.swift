import EventKit
import NotchCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: NotchModel
    @ObservedObject var prefs: Prefs
    @ObservedObject private var day: DayService
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @State private var confirmClear = false
    @State private var canPaste = ClipboardMonitor.canPaste

    init(model: NotchModel, prefs: Prefs) {
        self.model = model
        self.prefs = prefs
        day = model.day
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLogin(on) }
                if let loginProblem { Text(loginProblem).font(.caption).foregroundStyle(.red) }
                Toggle("Open when the pointer touches the notch", isOn: $prefs.openOnHover)
                Toggle("Show music, copies and upcoming events beside the notch", isOn: $prefs.liveActivities)
            }
            Section("Clipboard") {
                Toggle("Keep a history of what I copy", isOn: $prefs.recordClipboard)
                Toggle("Open it with ⌃⌘V", isOn: $prefs.hotKeyEnabled)
                Toggle("Paste straight into the app I'm using", isOn: $prefs.pasteDirectly)
                    .onChange(of: prefs.pasteDirectly) { _, on in if on, !ClipboardMonitor.canPaste { ClipboardMonitor.askForPastePermission() } }
                if prefs.pasteDirectly, !canPaste {
                    HStack {
                        Text("Needs Accessibility permission.").font(.caption).foregroundStyle(.secondary)
                        Button("Open System Settings") { SystemSettings.open("Privacy_Accessibility") }.controlSize(.small)
                    }
                }
                Picker("Keep at most", selection: $prefs.maxClips) { ForEach([50, 100, 200, 500, 1000], id: \.self) { Text("\($0) items").tag($0) } }
                Picker("Remove after", selection: $prefs.keepDays) {
                    Text("1 day").tag(1); Text("7 days").tag(7); Text("30 days").tag(30); Text("Never").tag(0)
                }
                Button("Clear history…", role: .destructive) { confirmClear = true }
                    .confirmationDialog("Clear clipboard history?", isPresented: $confirmClear) {
                        Button("Clear history", role: .destructive) { model.store.clearUnpinned() }
                    } message: { Text("Pinned items stay. This can't be undone.") }
                Text("Saved only on this Mac, unencrypted, in a folder only you can read. Passwords marked as secret, and anything copied from a password manager, are never saved.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Weather") {
                LabeledContent("Showing", value: prefs.place.map { $0.name + (prefs.useCurrentLocation ? " (current location)" : "") } ?? "Not set")
                PlacePicker(weather: model.weather)
                Picker("Units", selection: $prefs.fahrenheit) { Text("Celsius").tag(false); Text("Fahrenheit").tag(true) }
                Text("Your approximate location is sent to Open-Meteo to get the forecast.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Calendars") {
                if day.eventAccess == .fullAccess {
                    ForEach(day.calendars) { c in
                        Toggle(isOn: Binding(get: { !prefs.hiddenCalendars.contains(c.id) }, set: { on in
                            if on { prefs.hiddenCalendars.remove(c.id) } else { prefs.hiddenCalendars.insert(c.id) }
                        })) {
                            HStack { Circle().fill(Color(nsColor: c.color)).frame(width: 9); Text(c.title); Text(c.account).foregroundStyle(.secondary) }
                        }
                    }
                } else if day.eventAccess == .notDetermined {
                    Button("Connect Calendar and Reminders") { day.connect() }
                } else {
                    Button("Allow Calendar in System Settings") { SystemSettings.open("Privacy_Calendars") }
                }
                Text("Google and other accounts appear once you add them in System Settings, Internet Accounts.").font(.caption).foregroundStyle(.secondary)
            }
            Section { Button("Quit NotchDeck") { NSApp.terminate(nil) } }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 620)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            canPaste = ClipboardMonitor.canPaste
            launchAtLogin = SMAppService.mainApp.status == .enabled
            day.reload()
        }
    }

    private func setLogin(_ on: Bool) {
        guard on != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginProblem = nil
        } catch {
            loginProblem = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
