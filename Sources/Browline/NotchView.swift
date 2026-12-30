import NotchCore
import SwiftUI

/// Flat top that flares into the screen edge, rounded bottom: the outline of the real notch.
struct NotchShape: Shape {
    var flare: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { flare = newValue.first; radius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX - flare, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + flare), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: r.minX + radius, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - radius), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX + flare, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchView: View {
    @ObservedObject var model: NotchModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let flat = !model.isOpen && model.activity == .none && model.alert == nil
        let shape = NotchShape(flare: model.isOpen ? 12 : flat ? 0 : 5, radius: model.isOpen ? 24 : model.alert != nil ? 20 : 9)
        ZStack(alignment: .top) {
            if model.isOpen {
                OpenView(model: model, battery: model.battery, agents: model.agents, notifications: model.notifications)
                    .frame(width: NotchModel.openContent.width, height: model.geometry.notch.height + NotchModel.openContent.height)
                    .transition(.opacity.animation(.easeOut(duration: 0.16)))
            } else if let alert = model.alert {
                AlertView(alert: alert, act: model.act)
                    .padding(.top, model.geometry.notch.height)
                    .frame(width: model.size.width, height: model.size.height)
                    .transition(.opacity.animation(.easeOut(duration: 0.16)))
            } else {
                ClosedView(model: model, media: model.media, day: model.day, focus: model.focus, agents: model.agents)
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        }
        .frame(width: model.size.width, height: model.size.height, alignment: .top)
        .clipShape(shape)
        .background(shape.fill(.black).shadow(color: .black.opacity(model.isOpen ? 0.45 : 0), radius: 12, y: 5))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.36, dampingFraction: 0.82), value: model.size)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}

private struct ClosedView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: MediaService
    @ObservedObject var day: DayService
    @ObservedObject var focus: FocusTimer
    @ObservedObject var agents: AgentService

    var body: some View {
        let wing = NotchModel.wing(model.activity)
        HStack(spacing: 0) {
            left.frame(width: wing)
            Spacer(minLength: 0)
            right.frame(width: wing)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: model.size.width, height: model.size.height)
    }

    @ViewBuilder private var left: some View {
        switch model.activity {
        case .none: EmptyView()
        case .copied: Image(systemName: "doc.on.clipboard.fill").foregroundStyle(.white.opacity(0.85))
        case .music: Artwork(image: media.artwork, size: 20)
        case .queue: Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.white.opacity(0.85))
        case .focus: Image(systemName: focus.clock.isRunning ? "timer" : "pause.fill").foregroundStyle(.orange)
        case .agentWaiting: Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
        case .agentWorking: Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.85))
        case .event: Capsule().fill(Color(nsColor: day.next?.color ?? .white)).frame(width: 4, height: 14)
        }
    }

    @ViewBuilder private var right: some View {
        switch model.activity {
        case .none: EmptyView()
        case .copied: Image(systemName: "checkmark").foregroundStyle(.green)
        case .music: Equalizer().frame(width: 16, height: 12)
        case .queue: Text("\(model.queue.count)").monospacedDigit()
        case .focus: FocusCountdown(clock: focus.clock)
        case .agentWaiting: Text("\(agents.waiting)").monospacedDigit().foregroundStyle(.orange)
        case .agentWorking: Text("\(agents.working)").monospacedDigit()
        case .event:
            TimelineView(.periodic(from: .now, by: 10)) { t in
                if let n = day.next { Text(Countdown.text(to: n.start, end: n.end, now: t.date)).monospacedDigit() }
            }
        }
    }
}

private struct AlertView: View {
    let alert: NotchAlert, act: () -> Void

    var body: some View {
        Button(action: act) {
            HStack(spacing: 11) {
                switch alert.icon {
                case .symbol(let name, let color):
                    Image(systemName: name).font(.system(size: 18, weight: .medium)).foregroundStyle(Color(nsColor: color)).frame(width: 30, height: 30)
                case .app(let id): AppIcon(bundleID: id).frame(width: 30, height: 30)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(alert.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if !alert.detail.isEmpty { Text(alert.detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.white)
    }
}

struct AppIcon: View {
    let bundleID: String
    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: "app.badge").font(.system(size: 16)).foregroundStyle(.white.opacity(0.7))
        }
    }
}

private struct OpenView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var battery: Battery
    @ObservedObject var agents: AgentService
    @ObservedObject var notifications: NotificationReader

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(NotchModel.Tab.allCases) { tab in
                    Button { model.tab = tab } label: {
                        Image(systemName: tab.symbol)
                            .symbolVariant(model.tab == tab ? .fill : .none)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 36, height: 24)
                            .background(.white.opacity(model.tab == tab ? 0.16 : 0), in: Capsule())
                            .foregroundStyle(.white.opacity(model.tab == tab ? 1 : 0.6))
                            .overlay(alignment: .topTrailing) {
                                if tab == .updates, agents.waiting > 0 || notifications.unread > 0 { Circle().fill(.orange).frame(width: 6, height: 6).offset(x: -7, y: 3) }
                            }
                            .contentShape(Rectangle())
                    }
                    .help(tab.title).accessibilityLabel(tab.title)
                    .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
                }
                Spacer()
                if let p = battery.percent {
                    HStack(spacing: 4) {
                        Text("\(p)%").font(.system(size: 11, weight: .medium)).monospacedDigit()
                        Image(systemName: battery.charging ? "battery.100percent.bolt" : p > 60 ? "battery.75percent" : p > 20 ? "battery.50percent" : "battery.25percent")
                            .foregroundStyle(battery.charging ? .green : p <= 20 ? .red : .white)
                    }
                    .foregroundStyle(.white.opacity(0.8))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Battery \(p) percent\(battery.charging ? ", charging" : "")")
                }
                IconButton("Settings", "gearshape") { model.close(); model.openSettings() }
            }
            .padding(.horizontal, 14)
            .frame(height: model.geometry.notch.height)

            Group {
                switch model.tab {
                case .today: TodayView(model: model)
                case .clipboard: ClipboardView(model: model, store: model.store, monitor: model.clipboard, prefs: model.prefs)
                case .weather: WeatherView(weather: model.weather, prefs: model.prefs)
                case .shelf: ShelfView(model: model, prefs: model.prefs)
                case .focus: FocusView(focus: model.focus, prefs: model.prefs)
                case .updates: UpdatesView(model: model, agents: agents, notifications: notifications, prefs: model.prefs)
                }
            }
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
            Task { @MainActor in
                var urls: [URL] = []
                for p in providers { if let u = await p.fileURL() { urls.append(u) } }
                if !urls.isEmpty { model.addToShelf(urls) }
            }
            return true
        }
    }
}

extension NSItemProvider {
    func fileURL() async -> URL? {
        await withCheckedContinuation { done in
            _ = loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url?.isFileURL == true ? url : nil) }
        }
    }
}

// MARK: Shared pieces

struct IconButton: View {
    let title: String, symbol: String, size: CGFloat, action: () -> Void
    @State private var hovering = false

    init(_ title: String, _ symbol: String, size: CGFloat = 13, action: @escaping () -> Void) {
        (self.title, self.symbol, self.size, self.action) = (title, symbol, size, action)
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .frame(width: size + 15, height: size + 13)
                .background(.white.opacity(hovering ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(hovering ? 1 : 0.75))
        .onHover { hovering = $0 }
        .help(title).accessibilityLabel(title)
    }
}

struct PillButton: View {
    let title: String, symbol: String?, action: () -> Void

    init(_ title: String, symbol: String? = nil, action: @escaping () -> Void) {
        (self.title, self.symbol, self.action) = (title, symbol, action)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(.white.opacity(0.16), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct Artwork: View {
    let image: NSImage?, size: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { Image(systemName: "music.note").font(.system(size: size * 0.5)).foregroundStyle(.white.opacity(0.6)) }
        }
        .frame(width: size, height: size)
        .background(.white.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
        .accessibilityHidden(true)
    }
}

/// Bars that move while music plays. Core Animation runs them, so the app itself stays idle.
struct Equalizer: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Bars() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class Bars: NSView {
        override func layout() {
            super.layout()
            wantsLayer = true
            layer?.sublayers = nil
            let count = 4, gap: CGFloat = 2, w = (bounds.width - gap * CGFloat(count - 1)) / CGFloat(count)
            for i in 0..<count {
                let bar = CALayer()
                bar.backgroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
                bar.cornerRadius = w / 2
                bar.frame = CGRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: bounds.height)
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    bar.transform = CATransform3DMakeScale(1, [0.5, 0.9, 0.7, 0.4][i], 1)
                } else {
                    let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
                    a.values = [[0.3, 0.9, 0.5, 0.3], [0.8, 0.4, 1, 0.8], [0.5, 1, 0.3, 0.5], [0.9, 0.3, 0.7, 0.9]][i]
                    a.duration = [0.9, 1.1, 0.8, 1.0][i]
                    a.repeatCount = .infinity
                    a.isRemovedOnCompletion = false
                    bar.add(a, forKey: "bounce")
                }
                layer?.addSublayer(bar)
            }
        }
    }
}

struct EmptyNote: View {
    let symbol: String, title: String, detail: String
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(.white.opacity(0.55))
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
