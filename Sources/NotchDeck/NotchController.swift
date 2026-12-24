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
        panel.title = "NotchDeck"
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
        panel.ignoresMouseEvents = true
        if panel.isKeyWindow {
            // The only way to hand the keyboard back to the app behind.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        updateActivity()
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
        let inside = pointerInside
        if model.isOpen {
            if inside {
                sticky = false
                closeTask?.cancel(); closeTask = nil
            } else if !sticky, closeTask == nil, NSEvent.pressedMouseButtons == 0 {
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
            if model.isOpen, !pointerInside { close() } else if !model.isOpen, pointerInside { open() }
        }
        global(.leftMouseDragged) { [weak self] _ in
            guard let self, !model.isOpen else { return }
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
            .sink { [weak self] _ in self?.place() }.store(in: &bag)
        center.publisher(for: NSWindow.didResignKeyNotification, object: panel)
            .sink { [weak self] _ in if self?.sticky == true { self?.close() } }.store(in: &bag)

        model.media.$now.map { $0?.playing == true }.removeDuplicates()
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.updateActivity() }.store(in: &bag)
        model.day.$next.removeDuplicates()
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.updateActivity() }.store(in: &bag)
        model.prefs.$liveActivities
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.updateActivity() }.store(in: &bag)
        model.clipboard.onRecorded = { [weak self] in
            guard let self else { return }
            model.selection = model.defaultSelection
            flashCopied()
        }
    }

    func updateActivity() {
        var a = NotchModel.Activity.none
        if model.prefs.liveActivities {
            if flashing { a = .copied }
            else if let n = model.day.next, n.start.timeIntervalSinceNow < 15 * 60, n.start.timeIntervalSinceNow > -60 { a = .event }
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
        guard model.tab == .clipboard else { return false }
        let selected = model.clips.first { $0.id == model.selection }
        switch e.keyCode {
        case 125: model.moveSelection(1); return true
        case 126: model.moveSelection(-1); return true
        case 36, 76: if let selected { model.use(selected) }; return true
        case 51 where command: if let selected { model.delete(selected) }; return true
        default: break
        }
        guard command, let key = e.charactersIgnoringModifiers else { return false }
        if key == "p", let selected { model.store.togglePin(selected.id); return true }
        if let n = Int(key), n >= 1, let item = model.clips[safe: n - 1] { model.use(item); return true }
        return false
    }

    // MARK: Test runs only (NOTCHDECK_PROFILE is set)

    /// notchdeck://test/snapshot/<file> draws the window to a PNG in the profile's folder. notchdeck://test/samples/on fills in made-up events.
    /// notchdeck://test/key/<code>?command&text=<t> presses a key.
    func runTest(_ url: URL) {
        let parts = url.pathComponents.dropFirst()
        guard let verb = parts.first, let value = parts.dropFirst().first else { return }
        if verb == "samples" { model.day.showSamples() }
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
