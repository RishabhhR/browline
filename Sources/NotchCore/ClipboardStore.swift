import Foundation

/// Clipboard history, newest first, saved to one folder that only this user can read.
@MainActor
public final class ClipboardStore: ObservableObject {
    public static let maxTextBytes = 500_000
    public static let maxImageBytes = 20_000_000

    @Published public private(set) var items: [ClipItem] = []
    /// Text kept by name. Never trimmed, expired or cleared with the history.
    @Published public private(set) var snippets: [ClipItem] = []
    @Published public private(set) var saveError: String?

    public let folder: URL
    public var maxItems: Int { didSet { trim(); save() } }
    /// 0 keeps items until they are pushed out by newer ones.
    public var keepDays: Int { didSet { pruneExpired() } }

    private var historyURL: URL { folder.appending(path: "history.json") }
    private var snippetsURL: URL { folder.appending(path: "snippets.json") }
    private var imagesURL: URL { folder.appending(path: "images", directoryHint: .isDirectory) }

    public init(folder: URL, maxItems: Int = 200, keepDays: Int = 0) {
        self.folder = folder
        self.maxItems = maxItems
        self.keepDays = keepDays
        load()
        pruneExpired()
    }

    public func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesURL.appending(path: $0) }
    }

    /// Adds an item. A repeat of something already saved moves to the top and keeps its pin.
    public func add(_ item: ClipItem, imageData: Data? = nil) {
        if let i = items.firstIndex(where: { $0.fingerprint == item.fingerprint }) {
            var existing = items.remove(at: i)
            existing.date = item.date
            existing.sourceBundleID = item.sourceBundleID ?? existing.sourceBundleID
            existing.sourceName = item.sourceName ?? existing.sourceName
            items.insert(existing, at: 0)
        } else {
            if let imageData, let url = imageURL(for: item) {
                do { try writePrivately(imageData, to: url) } catch { saveError = error.localizedDescription; return }
            }
            items.insert(item, at: 0)
        }
        trim()
        save()
    }

    public func touch(_ id: UUID, date: Date = .now) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: i)
        item.date = date
        items.insert(item, at: 0)
        save()
    }

    public func togglePin(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        save()
    }

    public func delete(_ id: UUID) {
        remove { $0.id == id }
        save()
    }

    /// Removes everything that is not pinned.
    public func clearUnpinned() {
        remove { !$0.pinned }
        save()
    }

    public func pruneExpired(now: Date = .now) {
        guard keepDays > 0 else { return }
        let cutoff = now.addingTimeInterval(-Double(keepDays) * 86_400)
        let before = items.count
        remove { !$0.pinned && $0.date < cutoff }
        if items.count != before { save() }
    }

    /// Pinned items first, then newest first. Every word of the query has to match.
    public func search(_ query: String) -> [ClipItem] {
        let words = query.split(whereSeparator: \.isWhitespace)
        let hits = Self.matches(items, words)
        return hits.filter(\.pinned) + hits.filter { !$0.pinned }
    }

    public func searchSnippets(_ query: String) -> [ClipItem] {
        Self.matches(snippets, query.split(whereSeparator: \.isWhitespace))
            .sorted { ($0.name ?? "").localizedStandardCompare($1.name ?? "") == .orderedAscending }
    }

    private static func matches(_ items: [ClipItem], _ words: [Substring]) -> [ClipItem] {
        words.isEmpty ? items : items.filter { item in
            words.allSatisfy { w in
                [item.text, item.sourceName, item.imageText, item.name].contains { $0?.localizedCaseInsensitiveContains(w) ?? false }
            }
        }
    }

    public func item(_ id: UUID) -> ClipItem? { items.first { $0.id == id } ?? snippets.first { $0.id == id } }

    public func setImageText(_ id: UUID, _ text: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].imageText = String(text.prefix(20_000))
        save()
    }

    /// Adds a snippet, or replaces the one with the same id.
    public func saveSnippet(_ snippet: ClipItem) {
        if let i = snippets.firstIndex(where: { $0.id == snippet.id }) { snippets[i] = snippet } else { snippets.append(snippet) }
        write(snippets, to: snippetsURL)
    }

    public func deleteSnippet(_ id: UUID) {
        snippets.removeAll { $0.id == id }
        write(snippets, to: snippetsURL)
    }

    private func trim() {
        var unpinned = 0
        var drop = Set<UUID>()
        for item in items where !item.pinned {
            unpinned += 1
            if unpinned > maxItems { drop.insert(item.id) }
        }
        if !drop.isEmpty { remove { drop.contains($0.id) } }
    }

    private func remove(where match: (ClipItem) -> Bool) {
        for item in items where match(item) {
            if let url = imageURL(for: item) { try? FileManager.default.removeItem(at: url) }
        }
        items.removeAll(where: match)
    }

    private func load() {
        items = read(historyURL)
        snippets = read(snippetsURL)
    }

    private func read(_ url: URL) -> [ClipItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        if let list = try? JSONDecoder().decode([ClipItem].self, from: data) { return list }
        // Keep the unreadable file instead of overwriting it on the next save.
        let name = url.deletingPathExtension().lastPathComponent
        try? FileManager.default.moveItem(at: url, to: folder.appending(path: "\(name).unreadable-\(Int(Date.now.timeIntervalSince1970)).json"))
        return []
    }

    private func save() { write(items, to: historyURL) }

    private func write(_ list: [ClipItem], to url: URL) {
        do {
            try writePrivately(JSONEncoder().encode(list), to: url)
            saveError = nil
        } catch { saveError = error.localizedDescription }
    }

    private func writePrivately(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: imagesURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try data.write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
