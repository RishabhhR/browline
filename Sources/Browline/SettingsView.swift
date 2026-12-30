import EventKit
import NotchCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let model: NotchModel
    @ObservedObject var prefs: Prefs
    @ObservedObject private var day: DayService
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @State private var confirmClear = false
    @State private var canPaste = ClipboardMonitor.canPaste
    @ObservedObject private var agents: AgentService

    init(model: NotchModel, prefs: Prefs) {
        self.model = model
        self.prefs = prefs
        day = model.day
        agents = model.agents
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLogin(on) }
                if let loginProblem { Text(loginProblem).font(.caption).foregroundStyle(.red) }
                Toggle("Open when the pointer touches the notch", isOn: $prefs.openOnHover)
                Toggle("Show music, copies, timers and upcoming events beside the notch", isOn: $prefs.liveActivities)
                Toggle("Hide while an app is full screen on this display", isOn: $prefs.hideInFullScreen)
            }
            Section("Alerts") {
                Toggle("Charging and low battery", isOn: $prefs.powerAlerts)
                Toggle("Headphones and speakers connecting", isOn: $prefs.deviceAlerts)
                Toggle("Notifications from other apps", isOn: $prefs.mirrorNotifications)
                    .onChange(of: prefs.mirrorNotifications) { _, on in if on, !NotificationReader.allowed { ClipboardMonitor.askForPastePermission() } }
                if prefs.mirrorNotifications, !canPaste { accessibilityHint }
                Text("Browline reads each banner as macOS shows it. They are kept in memory until you quit, and never saved or sent.").font(.caption).foregroundStyle(.secondary)
                AppList(title: "Never show notifications from", apps: $prefs.mutedApps)
            }
            Section("Coding agents") {
                ForEach(AgentSession.Agent.allCases, id: \.self) { a in
                    if AgentService.isInstalled(a) {
                        Toggle("Show \(a.name)", isOn: Binding(get: { agents.connected.contains(a) }, set: { agents.setConnected(a, $0) }))
                    }
                }
                if agents.connected.contains(.codex), !agents.heardFromCodex {
                    Label("Nothing from Codex yet. It ignores new hooks until you approve them: start codex in Terminal. It may ask about the folder first; the hooks question comes after, where you choose “Trust all and continue”. Then send Codex a message.", systemImage: "exclamationmark.circle")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let p = agents.problem { Text(p).font(.caption).foregroundStyle(.red) }
                Toggle("Tell me when an agent finishes or needs me", isOn: $prefs.agentAlerts)
                Text("Adds hooks to \(AgentSession.Agent.allCases.filter(AgentService.isInstalled).map { AgentService.hookFile($0).path(percentEncoded: false).replacing(URL.homeDirectory.path(percentEncoded: false), with: "~/") }.joined(separator: " and ")), and keeps a backup beside it. Browline stores the project folder's name and the status, never prompts or code.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Clipboard") {
                Toggle("Keep a history of what I copy", isOn: $prefs.recordClipboard)
                Toggle("Open it with ⌃⌘V", isOn: $prefs.hotKeyEnabled)
                Toggle("Paste straight into the app I'm using", isOn: $prefs.pasteDirectly)
                    .onChange(of: prefs.pasteDirectly) { _, on in if on, !ClipboardMonitor.canPaste { ClipboardMonitor.askForPastePermission() } }
                if prefs.pasteDirectly, !canPaste {
                    accessibilityHint
                }
                Picker("Keep at most", selection: $prefs.maxClips) { ForEach([50, 100, 200, 500, 1000], id: \.self) { Text("\($0) items").tag($0) } }
                Picker("Remove after", selection: $prefs.keepDays) {
                    Text("1 day").tag(1); Text("7 days").tag(7); Text("30 days").tag(30); Text("Never").tag(0)
                }
                AppList(title: "Never record copies from", apps: $prefs.excludedApps)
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
            Section { Button("Quit Browline") { NSApp.terminate(nil) } }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 620)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            canPaste = ClipboardMonitor.canPaste
            launchAtLogin = SMAppService.mainApp.status == .enabled
            day.reload()
            agents.checkConnections()
        }
    }

    private var accessibilityHint: some View {
        HStack {
            Text("Needs Accessibility permission.").font(.caption).foregroundStyle(.secondary)
            Button("Open System Settings") { SystemSettings.open("Privacy_Accessibility") }.controlSize(.small)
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

/// Apps by bundle identifier. Ones that aren't on this Mac stay in the list but aren't shown.
private struct AppList: View {
    let title: String
    @Binding var apps: [String]

    var body: some View {
        DisclosureGroup("\(title)…") {
            ForEach(apps, id: \.self) { id in
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    row(FileManager.default.displayName(atPath: url.path), id) { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() }
                } else if !id.contains(".") {
                    row(id, id) { Image(systemName: "app") }
                }
            }
            Button("Add an app…", action: add)
        }
    }

    private func row(_ name: String, _ id: String, @ViewBuilder icon: () -> some View) -> some View {
        HStack {
            icon().frame(width: 18, height: 18)
            Text(name)
            Spacer()
            Button("Remove") { apps.removeAll { $0 == id } }.controlSize(.small).accessibilityLabel("Remove \(name)")
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for id in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !apps.contains(id) { apps.append(id) }
    }
}
