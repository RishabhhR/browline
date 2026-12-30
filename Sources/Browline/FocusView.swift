import NotchCore
import SwiftUI

struct FocusCountdown: View {
    let clock: FocusClock
    var body: some View {
        if case .running(let ends) = clock.phase {
            // Counting from the start keeps the ticks on whole seconds.
            TimelineView(.periodic(from: ends.addingTimeInterval(-clock.length), by: 1)) { t in
                Text(FocusClock.text(clock.left(at: t.date))).monospacedDigit()
            }
        } else { Text(FocusClock.text(clock.left())).monospacedDigit() }
    }
}

struct FocusView: View {
    @ObservedObject var focus: FocusTimer
    @ObservedObject var prefs: Prefs

    var body: some View {
        let idle = focus.clock.phase == .idle
        HStack(spacing: 40) {
            ZStack {
                Circle().stroke(.white.opacity(0.14), lineWidth: 7)
                if !idle { ring }
                Group {
                    if idle { Text("\(prefs.focusMinutes):00").monospacedDigit() } else { FocusCountdown(clock: focus.clock) }
                }
                .font(.system(size: 34, weight: .medium)).minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 16)
            }
            .frame(width: 148, height: 148)
            VStack(alignment: .leading, spacing: 16) {
                if idle {
                    HStack(spacing: 6) {
                        ForEach([5, 15, 25, 45, 60], id: \.self) { m in
                            Button { prefs.focusMinutes = m } label: {
                                Text("\(m) min").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 11).frame(height: 28)
                                    .background(.white.opacity(prefs.focusMinutes == m ? 1 : 0.14), in: Capsule())
                                    .foregroundStyle(prefs.focusMinutes == m ? .black : .white).contentShape(Capsule())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(prefs.focusMinutes == m ? .isSelected : [])
                        }
                    }
                    BigButton("Start", "play.fill") { focus.start(prefs.focusMinutes) }
                } else {
                    Text(focus.clock.isRunning ? "Stay with it" : "Paused").font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 8) {
                        BigButton(focus.clock.isRunning ? "Pause" : "Resume", focus.clock.isRunning ? "pause.fill" : "play.fill") { focus.toggle() }
                        PillButton("+5 min") { focus.add(5) }
                        PillButton("Stop") { focus.stop() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var ring: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            Circle().trim(from: 0, to: focus.clock.length > 0 ? focus.clock.left(at: t.date) / focus.clock.length : 0)
                .stroke(.orange, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .accessibilityHidden(true)
    }
}

private struct BigButton: View {
    let title: String, symbol: String, action: () -> Void
    init(_ title: String, _ symbol: String, action: @escaping () -> Void) { (self.title, self.symbol, self.action) = (title, symbol, action) }
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 18).frame(height: 34)
                .background(.orange, in: Capsule()).foregroundStyle(.black).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
