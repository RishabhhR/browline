import AppKit
import Combine
import NotchCore
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    // AppKit would otherwise push the window down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the window over the notch, and opens and closes it.
@MainActor
final class NotchController {
    private static let margin: CGFloat = 30

    let model: NotchModel
    private let panel: NotchPanel
    private var monitors: [Any] = []
    private var bag = Set<AnyCancellable>()
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var pointerTimer: Timer?
    private var flashTask: Task<Void, Never>?
    private var flashing = false
    /// Opened by the shortcut or a link: stays open until Escape, a click elsewhere, or the pointer comes and goes.
    private var sticky = false
    private var dragStartCount = 0
    private var alerts: [NotchAlert] = []
    private var alertTask: Task<Void, Never>?
    /// An app is full screen on the notch's display, and the user wants the notch out of the way.
    private var hidden = false { didSet { if hidden != oldValue, !model.isOpen { applyHidden() } } }

    init(prefs: Prefs) {
        model = NotchModel(geometry: Self.currentGeometry(), prefs: prefs)
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.title = "Browline"
        panel.contentView = FirstClickHostingView(rootView: NotchView(model: model))
        model.close = { [weak self] in self?.close() }
        place()
        panel.orderFrontRegardless()
        watch()
    }

    private static func currentGeometry() -> NotchGeometry {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
        guard let s = screen else { return NotchGeometry(screen: .zero, safeTop: 0, left: nil, right: nil, menuBarHeight: 24) }
        return NotchGeometry(screen: s.frame, safeTop: s.safeAreaInsets.top, left: s.auxiliaryTopLeftArea, right: s.auxiliaryTopRightArea,
                             menuBarHeight: s.frame.maxY - s.visibleFrame.maxY)
    }

    private func place() {
        model.geometry = Self.currentGeometry()
        let size = CGSize(width: NotchModel.openContent.width + 2 * Self.margin,
                          height: model.geometry.notch.height + NotchModel.openContent.height + Self.margin)
        panel.setFrame(model.geometry.rect(size), display: true)
    }

    // MARK: Opening and closing

    func open(_ tab: NotchModel.Tab? = nil, keyboard: Bool = false) {
        openTask?.cancel(); openTask = nil
        closeTask?.cancel(); closeTask = nil
        if let tab { model.tab = tab }
        sticky = keyboard
        alerts = [] // the open notch shows all of it anyway
        dismissAlert()
        if hidden { panel.orderFrontRegardless() }
        if !model.isOpen {
            model.query = ""
            model.selection = model.defaultSelection
            model.isOpen = true
            model.battery.refresh()
            model.day.tick()
            model.weather.refresh()
            model.clipboard.refreshAccess()
        }
        panel.ignoresMouseEvents = false
        if keyboard {
            panel.makeKeyAndOrderFront(nil)
            model.focusSearch = model.tab == .clipboard
        }
        startPointerTimer()
    }

    func close() {
        openTask?.cancel(); openTask = nil
        closeTask?.cancel(); closeTask = nil
        pointerTimer?.invalidate(); pointerTimer = nil
        guard model.isOpen else { return }
        sticky = false
        model.isOpen = false
        model.focusSearch = false
        model.typing = false
        model.confirmingDelete = nil
        panel.ignoresMouseEvents = true
        if panel.isKeyWindow {
            // The only way to hand the keyboard back to the app behind.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        if hidden { applyHidden() }
        updateActivity()
        showNextAlert()
    }

    // MARK: Alerts

    func post(_ alert: NotchAlert) {
        guard !hidden else { return }
        alerts.append(alert)
        if alerts.count > 5 { alerts.removeFirst() }
        showNextAlert()
    }

    private func showNextAlert() {
        guard model.alert == nil, !model.isOpen, !hidden, !alerts.isEmpty else { return }
        let alert = alerts.removeFirst()
        model.alert = alert
        startPointerTimer()
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: "\(alert.title). \(alert.detail)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        alertTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(alert.seconds))
            // Stays while the pointer rests on it.
            while !Task.isCancelled, self?.pointerInside == true { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            self?.dismissAlert()
            self?.showNextAlert()
        }
    }

    private func dismissAlert() {
        alertTask?.cancel(); alertTask = nil
        guard model.alert != nil else { return }
        model.alert = nil
        if !model.isOpen {
            panel.ignoresMouseEvents = true
            pointerTimer?.invalidate(); pointerTimer = nil
        }
    }

    func actOnAlert() {
        guard let alert = model.alert else { return }
        dismissAlert()
        if let id = alert.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            showNextAlert()
        } else { open(alert.tab) }
    }

    // MARK: Full screen

    private func checkFullScreen() {
        hidden = model.prefs.hideInFullScreen && model.geometry.hasNotch && Self.notchDisplayIsFullScreen()
    }

    /// Only macOS's private space list says this reliably, since the menu bar may be auto-hidden everywhere.
    /// If Apple removes it, this answers no and the notch simply stays.
    private static func notchDisplayIsFullScreen() -> Bool {
        typealias Connection = @convention(c) () -> Int32
        typealias Spaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
        let all = dlopen(nil, RTLD_NOW)
        guard let c = dlsym(all, "CGSMainConnectionID"), let f = dlsym(all, "CGSCopyManagedDisplaySpaces"),
              let number = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(), let id = CFUUIDCreateString(nil, uuid) as String?,
              let displays = unsafeBitCast(f, to: Spaces.self)(unsafeBitCast(c, to: Connection.self)())?.takeRetainedValue() as? [[String: Any]] else { return false }
        // One entry called "Main" when displays share their spaces.
        let mine = displays.first { $0["Display Identifier"] as? String == id } ?? displays.first { $0["Display Identifier"] as? String == "Main" }
        return (mine?["Current Space"] as? [String: Any])?["type"] as? Int == 4
    }

    private func applyHidden() {
        if hidden { alerts = []; dismissAlert(); panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    private func checkFullScreenSoon() {
        for delay in [0.05, 0.8, 2] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.checkFullScreen() } }
    }

    func toggleClipboard() {
        if model.isOpen, model.tab == .clipboard, panel.isKeyWindow { close() } else { open(.clipboard, keyboard: true) }
    }

    private var pointerInside: Bool {
        var rect = model.geometry.rect(model.size)
        rect.size.height += 2 // the very top row of pixels counts
        if model.isOpen { rect = rect.insetBy(dx: -10, dy: -10) }
        return rect.contains(NSEvent.mouseLocation)
    }

    private func startPointerTimer() {
        guard pointerTimer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }
        RunLoop.main.add(t, forMode: .common)
        pointerTimer = t
    }

    private func pointerMoved() {
        var inside = pointerInside
        if model.alert != nil, !model.isOpen {
            // Only the alert itself takes clicks. Hovering it keeps it up; hovering the notch above it opens the notch.
            if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
            inside = model.geometry.rect(model.geometry.notch).insetBy(dx: 0, dy: -2).contains(NSEvent.mouseLocation)
        }
        if hidden, !model.isOpen { return }
        if model.isOpen {
            if inside {
                sticky = false
                closeTask?.cancel(); closeTask = nil
            } else if !sticky, !model.typing, closeTask == nil, NSEvent.pressedMouseButtons == 0 {
                closeTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    self?.close()
                }
            }
        } else if inside, model.prefs.openOnHover, NSEvent.pressedMouseButtons == 0 {
            guard openTask == nil else { return }
            openTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled, let self else { return }
                self.openTask = nil
                if self.pointerInside { self.open() }
            }
        } else {
            openTask?.cancel(); openTask = nil
        }
    }

    // MARK: Watching

    private func watch() {
        func global(_ mask: NSEvent.EventTypeMask, _ body: @escaping (NSEvent) -> Void) {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { e in MainActor.assumeIsolated { body(e) } }) { monitors.append(m) }
        }
        global(.mouseMoved) { [weak self] _ in self?.pointerMoved() }
        global(.leftMouseDown) { [weak self] _ in
            guard let self else { return }
            dragStartCount = NSPasteboard(name: .drag).changeCount
            if model.isOpen, !pointerInside { close() }
            else if !model.isOpen, !hidden, pointerInside { if model.alert != nil { actOnAlert() } else { open() } }
        }
        global(.leftMouseDragged) { [weak self] _ in
            guard let self, !model.isOpen, !hidden else { return }
            // The drag clipboard keeps its last contents, so only a change since the press means a real drag.
            let drag = NSPasteboard(name: .drag)
            guard drag.changeCount != dragStartCount, drag.types?.contains(.fileURL) == true else { return }
            if model.geometry.rect(model.size).insetBy(dx: -40, dy: -24).contains(NSEvent.mouseLocation) { open(.shelf) }
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.handleKey(e) ?? true } ? nil : e
        }) { monitors.append(m) }

        let center = NotificationCenter.default
        center.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.place(); self?.checkFullScreen() }.store(in: &bag)
        center.publisher(for: NSWindow.didResignKeyNotification, object: panel)
            .sink { [weak self] _ in if self?.sticky == true { self?.close() } }.store(in: &bag)

        model.media.$now.map { $0?.playing == true }.removeDuplicates()
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.updateActivity() }.store(in: &bag)
        model.day.$next.removeDuplicates()
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.updateActivity() }.store(in: &bag)
        model.prefs.$liveActivities
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.updateActivity() }.store(in: &bag)
        model.prefs.$hideInFullScreen
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.checkFullScreen() }.store(in: &bag)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.publisher(for: name).receive(on: RunLoop.main).sink { [weak self] _ in self?.checkFullScreenSoon() }.store(in: &bag)
        }
        for change in [model.focus.objectWillChange.eraseToAnyPublisher(), model.agents.objectWillChange.eraseToAnyPublisher(),
                       model.$queue.map { _ in }.eraseToAnyPublisher(), model.$collecting.map { _ in }.eraseToAnyPublisher()] {
            change.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateActivity() }.store(in: &bag)
        }
        model.act = { [weak self] in self?.actOnAlert() }
        model.clipboard.onRecorded = { [weak self] in
            guard let self else { return }
            if model.collecting, let new = model.store.items.first { model.queue.append(new.id) }
            model.selection = model.defaultSelection
            flashCopied()
        }
    }

    func updateActivity() {
        var a = NotchModel.Activity.none
        if model.prefs.liveActivities {
            if flashing { a = .copied }
            else if model.agents.waiting > 0 { a = .agentWaiting }
            else if let n = model.day.next, n.start.timeIntervalSinceNow < 15 * 60, n.start.timeIntervalSinceNow > -60 { a = .event }
            else if model.collecting || !model.queue.isEmpty { a = .queue }
            else if model.focus.clock.phase != .idle { a = .focus }
            else if model.agents.working > 0 { a = .agentWorking }
            else if model.media.now?.playing == true { a = .music }
        }
        if model.activity != a { model.activity = a }
    }

    private func flashCopied() {
        flashTask?.cancel()
        flashing = true
        updateActivity()
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            self?.flashing = false
            self?.updateActivity()
        }
    }

    /// Returns true when the key was used here.
    private func handleKey(_ e: NSEvent) -> Bool {
        guard e.window === panel, model.isOpen else { return false }
        if e.keyCode == 53 { close(); return true }
        let command = e.modifierFlags.contains(.command)
        if command, e.charactersIgnoringModifiers == "," { close(); model.openSettings(); return true }
        guard model.tab == .clipboard, !model.typing else { return false }
        let selected = model.clips.first { $0.id == model.selection }
        switch e.keyCode {
        case 125: model.moveSelection(1); return true
        case 126: model.moveSelection(-1); return true
        case 36, 76: if let selected { if command { model.toggleQueued(selected) } else { model.use(selected) } }; return true
        case 51 where command: if let selected { model.delete(selected) }; return true
        default: break
        }
        guard command, let key = e.charactersIgnoringModifiers else { return false }
        if key == "n" { model.newSnippet(); return true }
        if key == "p", model.clipMode == .history, let selected { model.store.togglePin(selected.id); return true }
        if let n = Int(key), n >= 1, let item = model.clips[safe: n - 1] { model.use(item); return true }
        return false
    }

    // MARK: Test runs only (BROWLINE_PROFILE is set)

    /// browline://test/snapshot/<file> draws the window to a PNG in the profile's folder. browline://test/samples/on fills in made-up events.
    /// browline://test/key/<code>?command&text=<t> presses a key.
    func runTest(_ url: URL) {
        let parts = url.pathComponents.dropFirst()
        guard let verb = parts.first, let value = parts.dropFirst().first else { return }
        if verb == "samples" {
            model.day.showSamples()
            for (n, s) in [("Browline", AgentSession.State.working), ("website", .waiting), ("notes-api", .finished)].enumerated() {
                let a = AgentSession(agent: n == 1 ? .codex : .claude, session: "sample\(n)", folder: s.0, state: s.1, date: .now.addingTimeInterval(Double(-n * 90)))
                try? JSONEncoder().encode(a).write(to: AgentService.folder.appending(path: "\(a.id).json"), options: .atomic)
            }
            model.notifications.show([.init(id: "a", text: BannerText(summary: "Messages, Asha", texts: [("title", "Asha"), ("body", "Running ten minutes late, start without me")])!, bundleID: "com.apple.MobileSMS"),
                                      .init(id: "b", text: BannerText(summary: "Mail, Invoice 4471", texts: [("title", "Invoice 4471"), ("body", "Due on Friday")])!, bundleID: "com.apple.mail")])
        }
        else if verb == "focus" { model.focus.start(Int(value) ?? 1) }
        else if verb == "collect" { model.collecting = value == "on" }
        else if verb == "hotkey", let n = UInt32(value) { HotKey.simulate(n) }
        else if verb == "query" { model.query = value }
        else if verb == "use", let c = model.clips.first { model.use(c) }
        else if verb == "snippets" { model.clipMode = .snippets }
        else if verb == "remind" { model.lastTestResult = model.day.add(value) ?? "nil" }
        else if verb == "connect" { for a in AgentSession.Agent.allCases { model.agents.setConnected(a, value == "on") } }
        else if verb == "alert" {
            switch value {
            case "power": model.battery.onAlert(.low(10))
            case "headphones": model.audio.onConnect("AirPods Pro", 80)
            default: actOnAlert()
            }
        }
        else if verb == "state" {
            // For the check scripts: what is showing, without any clipboard contents.
            var out: [String] = ["hidden=\(hidden)", "onscreen=\(panel.isVisible)", "open=\(model.isOpen)", "tab=\(model.tab.rawValue)", "activity=\(model.activity)"]
            out += ["alert=\(model.alert?.title ?? "none")", "pointer=\(pointerInside)", "queue=\(model.queue.count)", "snippets=\(model.store.snippets.count)", "remind=\(model.lastTestResult)"]
            out += ["accessibility=\(NotificationReader.allowed)", "agents=\(model.agents.sessions.map { "\($0.folder):\($0.state)" }.joined(separator: ","))", "connected=\(model.agents.connected.count)"]
            out += ["notifications=\(model.notifications.items.count)", "clips=\(model.clips.count)", "typing=\(model.typing)", "imagesread=\(model.store.items.filter { $0.imageText?.isEmpty == false }.count)"]
            try? out.joined(separator: "\n").write(to: Prefs.supportFolder.appending(path: "\(value).txt"), atomically: true, encoding: .utf8)
        }
        else if verb == "outline" { try? NotificationReader.outline().write(to: Prefs.supportFolder.appending(path: "\(value).txt"), atomically: true, encoding: .utf8) }
        else if verb == "battery" { Task { let b = await AudioDevices.battery(of: value); try? "\(b.map(String.init) ?? "nil")".write(to: Prefs.supportFolder.appending(path: "battery.txt"), atomically: true, encoding: .utf8) } }
        else if verb == "snapshot", let view = value == "settings" ? NSApp.windows.first(where: { $0.title.hasSuffix("Settings") })?.contentView : panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: Prefs.supportFolder.appending(path: "\(value).png"))
        } else if verb == "key", let code = UInt16(value) {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let text = query.first { $0.name == "text" }?.value ?? ""
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: query.contains { $0.name == "command" } ? .command : [],
                                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                                        characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) }
        }
    }
}
