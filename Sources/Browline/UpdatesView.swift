import NotchCore
import SwiftUI

struct UpdatesView: View {
    let model: NotchModel
    @ObservedObject var agents: AgentService
    @ObservedObject var notifications: NotificationReader
    @ObservedObject var prefs: Prefs

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Coding agents").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                if !agents.sessions.isEmpty {
                    ScrollView {
                        VStack(spacing: 2) { ForEach(agents.sessions) { s in AgentRow(session: s, open: { open(s.host) }, dismiss: { agents.dismiss(s) }) } }
                    }
                    .scrollIndicators(.never)
                } else if agents.connected.isEmpty {
                    setUp("See when Claude Code or Codex is working, done or waiting for you")
                } else { quiet("No agents running") }
            }
            .frame(width: 270, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Notifications").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    if !notifications.items.isEmpty {
                        Button("Clear") { notifications.clear() }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                    }
                }
                if !notifications.items.isEmpty {
                    ScrollView { VStack(spacing: 2) { ForEach(notifications.items) { row($0) } } }.scrollIndicators(.never)
                } else if !prefs.mirrorNotifications || !NotificationReader.allowed {
                    setUp("Show notifications from your other apps here")
                } else { quiet("Nothing new") }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear { notifications.unread = 0 }
        .onDisappear { notifications.unread = 0 }
    }

    private func row(_ n: NotificationReader.Item) -> some View {
        Button { notifications.remove(n.id); open(n.bundleID) } label: {
            HStack(spacing: 9) {
                AppIcon(bundleID: n.bundleID ?? "").frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(n.text.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    if !n.text.body.isEmpty { Text(n.text.body).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }
                }
                Spacer(minLength: 4)
                Text(n.date, format: .dateTime.hour().minute()).font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.55))
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Dismiss") { notifications.remove(n.id) }
            if let key = n.bundleID ?? (n.text.app.isEmpty ? nil : n.text.app) {
                Button("Never show \(n.text.app.isEmpty ? "this app" : n.text.app)") { prefs.mutedApps.append(key); notifications.remove(n.id) }
            }
        }
    }

    private func open(_ bundleID: String?) {
        guard let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
        model.close()
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func setUp(_ text: String) -> some View {
        VStack(spacing: 9) {
            Text(text).font(.system(size: 12)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.8)).frame(maxWidth: 220)
            PillButton("Set up in Settings") { model.close(); model.openSettings() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct AgentRow: View {
    let session: AgentSession, open: () -> Void, dismiss: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.folder.isEmpty ? session.agent.name : session.folder).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text("\(session.agent.name) · \(label)").font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer(minLength: 4)
            if hovering { IconButton("Dismiss", "xmark", size: 10, action: dismiss) }
        }
        .padding(.horizontal, 8).frame(height: 38)
        .background(.white.opacity(hovering ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Dismiss", dismiss)
    }

    private var symbol: String {
        switch session.state { case .working: "ellipsis"; case .waiting: "hand.raised.fill"; case .finished: "checkmark.circle.fill"; case .failed: "exclamationmark.triangle.fill" }
    }
    private var color: Color {
        switch session.state { case .working: .white; case .waiting: .orange; case .finished: .green; case .failed: .red }
    }
    private var label: String {
        switch session.state { case .working: "Working"; case .waiting: "Needs you"; case .finished: "Finished"; case .failed: "Stopped with an error" }
    }
}
