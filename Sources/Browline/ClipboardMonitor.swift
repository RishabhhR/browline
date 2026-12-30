import AppKit
import ApplicationServices
import NotchCore

/// Watches the system clipboard and records what is copied.
@MainActor
final class ClipboardMonitor: ObservableObject {
    /// Marks what Browline itself puts on the clipboard, so it is not recorded again.
    private static let ownType = NSPasteboard.PasteboardType("com.rishabhraj.browline.item")

    /// False when macOS will not let the app read the clipboard in the background.
    @Published private(set) var canRead = true

    let store: ClipboardStore
    private let prefs: Prefs
    private let board = NSPasteboard.general
    private var lastChange: Int
    private var timer: Timer?
    private var readingImages = false
    var onRecorded: () -> Void = {}

    init(store: ClipboardStore, prefs: Prefs) {
        self.store = store
        self.prefs = prefs
        lastChange = board.changeCount
    }

    func start() {
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refreshAccess()
        readImages()
    }

    /// Reads the words in images that have not been read yet, one at a time.
    func readImages() {
        guard !readingImages else { return }
        readingImages = true
        Task {
            while let next = store.items.first(where: { $0.kind == .image && $0.imageText == nil }), let url = store.imageURL(for: next) {
                store.setImageText(next.id, await TextReader.read(url))
            }
            readingImages = false
        }
    }

    func refreshAccess() {
        let allowed = board.accessBehavior != .alwaysDeny
        if canRead != allowed { canRead = allowed }
    }

    private func check() {
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        guard prefs.recordClipboard else { return }
        refreshAccess()
        guard canRead, let types = board.types?.map(\.rawValue), !types.contains(Self.ownType.rawValue) else { return }
        let app = NSWorkspace.shared.frontmostApplication
        guard !ClipPrivacy.shouldIgnore(types: types, sourceBundleID: app?.bundleIdentifier, excludedApps: prefs.excludedApps) else { return }
        if record(id: app?.bundleIdentifier, name: app?.localizedName) { onRecorded(); readImages() }
    }

    private func record(id: String?, name: String?) -> Bool {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            store.add(.files(urls.map(\.path), sourceBundleID: id, sourceName: name))
            return true
        }
        if let s = board.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard s.utf8.count <= ClipboardStore.maxTextBytes else { return false }
            store.add(.text(s, sourceBundleID: id, sourceName: name))
            return true
        }
        guard let data = board.data(forType: .png) ?? board.data(forType: .tiff), data.count <= ClipboardStore.maxImageBytes * 4,
              let rep = NSBitmapImageRep(data: data), let png = rep.representation(using: .png, properties: [:]),
              png.count <= ClipboardStore.maxImageBytes else { return false }
        store.add(.image(png, width: rep.pixelsWide, height: rep.pixelsHigh, sourceBundleID: id, sourceName: name), imageData: png)
        return true
    }

    /// Puts a saved item back on the clipboard. Returns false if its file is gone.
    @discardableResult
    func copy(_ item: ClipItem, moveToTop: Bool = true) -> Bool {
        var objects: [NSPasteboardWriting] = []
        switch item.kind {
        case .text, .link, .color:
            objects = [item.text as NSString]
        case .files:
            objects = item.paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(filePath: $0) as NSURL }
        case .image:
            if let url = store.imageURL(for: item), let image = NSImage(contentsOf: url) { objects = [image] }
        }
        guard !objects.isEmpty else { return false }
        board.clearContents()
        board.writeObjects(objects)
        board.addTypes([Self.ownType], owner: nil)
        board.setData(Data(), forType: Self.ownType)
        lastChange = board.changeCount
        if moveToTop { store.touch(item.id) }
        return true
    }

    static var canPaste: Bool { AXIsProcessTrusted() }

    static func askForPastePermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Presses Command-V in the app the user was working in.
    static func pressPaste() {
        guard canPaste else { return }
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }
}
