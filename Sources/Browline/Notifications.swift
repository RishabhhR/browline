import AppKit
import ApplicationServices
import NotchCore

/// Copies the notification banners macOS shows into the notch. macOS has no direct way to ask for them,
/// so this reads the banner on screen, which needs the Accessibility permission. Kept in memory only.
@MainActor
final class NotificationReader: ObservableObject {
    struct Item: Identifiable, Equatable { let id = UUID(); var text: BannerText, bundleID: String?, date = Date.now }

    struct Banner { var id: String, text: BannerText, bundleID: String? }

    @Published private(set) var items: [Item] = []
    @Published var unread = 0
    var onNew: (Item) -> Void = { _ in }

    private let prefs: Prefs
    private var timer: Timer?
    /// Banners already handled. Each has its own identifier, which Notification Center's list uses too.
    private var seen: [String] = []
    private var busy = false
    private let queue = DispatchQueue(label: "browline.notifications", qos: .utility)

    init(prefs: Prefs) { self.prefs = prefs }

    static var allowed: Bool { AXIsProcessTrusted() }

    func set(_ on: Bool) {
        timer?.invalidate(); timer = nil
        guard on else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func clear() { items = []; unread = 0 }
    func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    private func check() {
        guard !busy, Self.allowed, let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier else { return }
        busy = true
        queue.async { [weak self] in
            let found = Self.banners(pid)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.busy = false; self?.show(found) } }
        }
    }

    func show(_ found: [Banner]) {
        let new = found.filter { !seen.contains($0.id) }
        seen = (seen + new.map(\.id)).suffix(500)
        // Opening Notification Center lists every old notification at once. Those are not news.
        guard new.count <= 3 else { return }
        for n in new {
            let id = n.bundleID ?? Self.bundleID(named: n.text.app)
            guard id != Bundle.main.bundleIdentifier, !prefs.mutedApps.contains(id ?? n.text.app) else { continue }
            let item = Item(text: n.text, bundleID: id)
            items.insert(item, at: 0)
            if items.count > 30 { items.removeLast() }
            unread += 1
            onNew(item)
        }
    }

    /// The banner only gives a name, and the app that sent it may not be running.
    private static func bundleID(named name: String) -> String? {
        guard !name.isEmpty else { return nil }
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == name })?.bundleIdentifier { return running }
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        return folders.lazy.compactMap { Bundle(path: "\($0)/\(name).app")?.bundleIdentifier }.first
    }

    // MARK: Reading the banner

    private nonisolated static func get<T>(_ e: AXUIElement, _ name: String) -> T? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v as? T : nil
    }

    private nonisolated static func banners(_ pid: pid_t) -> [Banner] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var out: [Banner] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 14, out.count < 40 else { return }
            if let kind: String = get(e, kAXSubroleAttribute), kind == "AXNotificationCenterBanner" || kind == "AXNotificationCenterAlert" {
                var texts: [(id: String?, text: String)] = []
                func collect(_ e: AXUIElement, _ depth: Int) {
                    guard depth < 8 else { return }
                    if let role: String = get(e, kAXRoleAttribute), role == kAXStaticTextRole, let v: String = get(e, kAXValueAttribute) {
                        texts.append((get(e, "AXIdentifier"), v))
                    }
                    for c in (get(e, kAXChildrenAttribute) as [AXUIElement]?) ?? [] { collect(c, depth + 1) }
                }
                collect(e, 0)
                let stack: String? = get(e, "AXStackingIdentifier")
                let id = stack?.firstMatch(of: try! Regex(#"bundleIdentifier=([\w.-]+)"#, as: (Substring, Substring).self)).map { String($0.output.1) }
                if let t = BannerText(summary: get(e, kAXDescriptionAttribute), texts: texts) { out.append(Banner(id: get(e, "AXIdentifier") ?? "\(t.hashValue)", text: t, bundleID: id)) }
                return
            }
            for c in (get(e, kAXChildrenAttribute) as [AXUIElement]?) ?? [] { walk(c, depth + 1) }
        }
        // Windows only: the menus are long and never hold a banner.
        for window in (get(app, kAXWindowsAttribute) as [AXUIElement]?) ?? [] { walk(window, 0) }
        return out
    }

    /// Test runs only: writes the shape of what macOS exposes, with the length of each text instead of the text.
    nonisolated static func outline() -> String {
        guard AXIsProcessTrusted() else { return "no permission" }
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier else { return "not running" }
        var lines: [String] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 16, lines.count < 400 else { return }
            let role: String? = get(e, kAXRoleAttribute), sub: String? = get(e, kAXSubroleAttribute), id: String? = get(e, "AXIdentifier")
            let text = [get(e, kAXDescriptionAttribute), get(e, kAXValueAttribute), get(e, kAXTitleAttribute)].compactMap { $0 as String? }.joined(separator: "|")
            var names: CFArray?
            AXUIElementCopyAttributeNames(e, &names)
            let extra = (names as? [String] ?? []).filter { $0.contains("Stack") }
            lines.append(String(repeating: "  ", count: depth) + "\(role ?? "?") \(sub ?? "") \(id ?? "") \(extra) " + (text.contains("Browline check") ? text : "len \(text.count)"))
            for c in (get(e, kAXChildrenAttribute) as [AXUIElement]?) ?? [] { walk(c, depth + 1) }
        }
        walk(AXUIElementCreateApplication(pid), 0)
        return lines.joined(separator: "\n")
    }
}
