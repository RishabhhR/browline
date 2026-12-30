import AppKit
import NotchCore

/// Shows what coding agents are doing. Their own hooks run `Browline --agent-event`, which leaves one small file per session here.
@MainActor
final class AgentService: ObservableObject {
    static let folder = Prefs.supportFolder.appending(path: "Agents", directoryHint: .isDirectory)
    private static let script = Prefs.supportFolder.appending(path: "agent-event")

    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var connected: Set<AgentSession.Agent> = []
    @Published private(set) var problem: String?
    /// Codex ignores hooks until they are approved and says nothing to Browline about it, so silence is the only sign.
    @Published private(set) var heardFromCodex = Prefs.shared.bool(forKey: "heardFromCodex") { didSet { Prefs.shared.set(heardFromCodex, forKey: "heardFromCodex") } }
    var onChange: (AgentSession) -> Void = { _ in }

    private var watcher: DispatchSourceFileSystemObject?

    var waiting: Int { sessions.count { $0.state == .waiting } }
    var working: Int { sessions.count { $0.state == .working } }

    func start() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        checkConnections()
        if !connected.isEmpty { try? writeScript() } // the app may have moved since
        sessions = load()
        let fd = Darwin.open(Self.folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let w = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        w.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.reload() } }
        w.setCancelHandler { Darwin.close(fd) }
        w.resume()
        watcher = w
    }

    func reload() {
        let new = load()
        guard new != sessions else { return }
        let old = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.state) })
        sessions = new
        if !heardFromCodex, new.contains(where: { $0.agent == .codex }) { heardFromCodex = true }
        for s in new where old[s.id] != s.state { onChange(s) }
    }

    func dismiss(_ s: AgentSession) {
        try? FileManager.default.removeItem(at: Self.folder.appending(path: "\(s.id).json"))
    }

    private func load() -> [AgentSession] {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(AgentSession.self, from: data) else { return nil }
            if s.isStale() { try? FileManager.default.removeItem(at: url); return nil }
            return s
        }.sorted { $0.date > $1.date }
    }

    // MARK: Connecting

    /// Test profiles use a file of their own, never the agent's real settings.
    static func hookFile(_ agent: AgentSession.Agent) -> URL {
        if Prefs.profile != nil { return Prefs.supportFolder.appending(path: "\(agent.rawValue)-hooks.json") }
        return URL.homeDirectory.appending(path: agent == .claude ? ".claude/settings.json" : ".codex/hooks.json").resolvingSymlinksInPath()
    }

    static func isInstalled(_ agent: AgentSession.Agent) -> Bool {
        FileManager.default.fileExists(atPath: hookFile(agent).deletingLastPathComponent().path)
    }

    func checkConnections() {
        let now = Set(AgentSession.Agent.allCases.filter {
            HookFile.isConnected((try? String(contentsOf: Self.hookFile($0), encoding: .utf8)) ?? "", script: Self.script.path)
        })
        if connected != now { connected = now }
    }

    func setConnected(_ agent: AgentSession.Agent, _ on: Bool) {
        let url = Self.hookFile(agent), fm = FileManager.default
        do {
            if on { try writeScript() }
            let exists = fm.fileExists(atPath: url.path)
            let text = exists ? try String(contentsOf: url, encoding: .utf8) : ""
            let mode = exists ? try fm.attributesOfItem(atPath: url.path)[.posixPermissions] : 0o600
            let new = on ? try HookFile.connect(text, agent: agent, script: Self.script.path) : try HookFile.disconnect(text, script: Self.script.path)
            if exists {
                let backup = url.deletingLastPathComponent().appending(path: url.lastPathComponent + ".before-browline")
                try? fm.removeItem(at: backup)
                try fm.copyItem(at: url, to: backup)
            }
            try Data(new.utf8).write(to: url, options: .atomic)
            try fm.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: url.path)
            problem = nil
            if agent == .codex { heardFromCodex = false }
        } catch {
            problem = "Couldn't change \(url.path(percentEncoded: false)). Nothing was changed. The file may have an error in it."
        }
        checkConnections()
    }

    private func writeScript() throws {
        let app = Bundle.main.executablePath ?? ""
        let profile = Prefs.profile.map { "export BROWLINE_PROFILE='\($0)'\n" } ?? ""
        // Prints nothing: some agents read a hook's output.
        let text = "#!/bin/sh\n\(profile)app='\(app.replacing("'", with: "'\\''"))'\n[ -x \"$app\" ] && \"$app\" --agent-event \"$1\" >/dev/null 2>&1\nexit 0\n"
        try Data(text.utf8).write(to: Self.script, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.script.path)
    }

    /// Runs inside the agent's hook, as a separate short-lived process.
    static func record(_ name: String) {
        guard let agent = AgentSession.Agent(rawValue: name) else { return }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        // ChatGPT doesn't pass this on to Codex.
        let host = ProcessInfo.processInfo.environment["__CFBundleIdentifier"] ?? HostApp.bundleID()
        switch AgentSession.change(agent: agent, input: input, host: host) {
        case .ignore: break
        case .remove(let id): try? FileManager.default.removeItem(at: folder.appending(path: "\(id).json"))
        case .set(let s):
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let url = folder.appending(path: "\(s.id).json")
            let old = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AgentSession.self, from: $0) }
            try? JSONEncoder().encode(s.following(old)).write(to: url, options: .atomic)
        }
    }
}
