import CoreGraphics
import Foundation

public enum MeetingLink {
    /// The first video call link in an event's URL, location or notes.
    public static func find(in fields: [String?]) -> URL? {
        let pattern = /https:\/\/(?:[\w.-]+\.)?(?:zoom\.us\/(?:j|my|w)\/|meet\.google\.com\/|teams\.microsoft\.com\/(?:l\/meetup-join|meet)\/|teams\.live\.com\/meet\/|webex\.com\/)[^\s<>"')]+/
        for case let field? in fields {
            if let m = field.firstMatch(of: pattern) {
                return URL(string: String(m.output).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!")))
            }
        }
        return nil
    }
}

public enum Countdown {
    public static func text(to start: Date, end: Date, now: Date = .now) -> String {
        if now >= start { return now < end ? "now" : "ended" }
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}

public enum Clock {
    /// 65 -> 1:05, 3700 -> 1:01:40
    public static func text(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Where the notch sits, in AppKit screen coordinates (origin bottom left).
public struct NotchGeometry: Equatable, Sendable {
    public var screen: CGRect
    public var notch: CGSize
    public var hasNotch: Bool
    public var centerX: CGFloat

    public init(screen: CGRect, safeTop: CGFloat, left: CGRect?, right: CGRect?, menuBarHeight: CGFloat) {
        self.screen = screen
        if safeTop > 0, let left, let right, right.minX > left.maxX {
            hasNotch = true
            notch = CGSize(width: right.minX - left.maxX, height: safeTop)
            centerX = (right.minX + left.maxX) / 2
        } else {
            hasNotch = false
            notch = CGSize(width: 180, height: max(24, menuBarHeight))
            centerX = screen.midX
        }
    }

    public func rect(_ size: CGSize) -> CGRect {
        CGRect(x: centerX - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height)
    }
}
