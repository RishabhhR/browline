import AppKit

struct NowPlaying: Equatable {
    var title: String
    var artist: String
    var bundleID: String?
    var playing: Bool
    var duration: Double
    var elapsed: Double
    var timestamp: Date

    func position(at now: Date) -> Double {
        let p = playing ? elapsed + now.timeIntervalSince(timestamp) : elapsed
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }
}

@MainActor
final class MediaService: ObservableObject {
    enum Command: String { case toggle = "2", next = "4", previous = "5" }

    @Published private(set) var now: NowPlaying?
    @Published private(set) var artwork: NSImage?

    private struct Line: Decodable {
        var title, artist, bundle, parent: String?
        var duration, elapsed, timestamp: Double?
        var playing: Bool?
    }

    private let script = Bundle.main.url(forResource: "nowplaying", withExtension: "js")
    private var watcher: Process?
    private var stopped = false
    private var artworkKey = ""

    func start() { stopped = false; launchWatcher() }

    func stop() { stopped = true; watcher?.terminate(); watcher = nil }

    private func launchWatcher() {
        guard !stopped, let script else { return }
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(filePath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", script.path, "watch"]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                self?.launchWatcher()
            }
        }
        do { try p.run() } catch { return }
        watcher = p
        Task { [weak self] in
            do {
                for try await line in pipe.fileHandleForReading.bytes.lines { self?.receive(line) }
            } catch {}
        }
    }

    private func receive(_ line: String) {
        guard let l = try? JSONDecoder().decode(Line.self, from: Data(line.utf8)), let title = l.title, !title.isEmpty else {
            if now != nil { now = nil; artwork = nil; artworkKey = "" }
            return
        }
        let next = NowPlaying(title: title, artist: l.artist ?? "", bundleID: l.parent ?? l.bundle, playing: l.playing ?? false,
                              duration: l.duration ?? 0, elapsed: l.elapsed ?? 0,
                              timestamp: Date(timeIntervalSince1970: l.timestamp ?? Date.now.timeIntervalSince1970))
        // Without a timestamp every line would look new.
        if var old = now {
            if l.timestamp == nil { old.timestamp = next.timestamp }
            if old == next { return }
        }
        now = next
        loadArtwork(for: next)
    }

    func send(_ command: Command) {
        if command == .toggle, var n = now {
            n.elapsed = n.position(at: .now); n.timestamp = .now; n.playing.toggle()
            now = n
        }
        run(["send", command.rawValue])
    }

    func seek(to seconds: Double) {
        now?.elapsed = seconds
        now?.timestamp = .now
        run(["seek", String(seconds)])
    }

    func openPlayer() {
        guard let id = now?.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func run(_ args: [String]) {
        guard let script else { return }
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", script.path] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    /// The player's icon, replaced by the cover when Spotify can give one.
    private func loadArtwork(for n: NowPlaying) {
        let key = "\(n.bundleID ?? "")|\(n.title)|\(n.artist)"
        guard key != artworkKey else { return }
        artworkKey = key
        artwork = n.bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        guard n.bundleID == "com.spotify.client" else { return }
        Task {
            guard let text = await Self.output(of: "tell application id \"com.spotify.client\" to artwork url of current track"),
                  let url = URL(string: text), url.scheme == "https", url.host()?.hasSuffix(".scdn.co") == true,
                  let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data),
                  artworkKey == key else { return }
            artwork = image
        }
    }

    private nonisolated static func output(of appleScript: String) async -> String? {
        await withCheckedContinuation { done in
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(filePath: "/usr/bin/osascript")
            p.arguments = ["-e", appleScript]
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            p.terminationHandler = { _ in
                let s = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                done.resume(returning: s.isEmpty ? nil : s)
            }
            do { try p.run() } catch { done.resume(returning: nil) }
        }
    }
}
