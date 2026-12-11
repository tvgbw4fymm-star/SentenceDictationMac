import Foundation

/// A sentence-local playback window. Seeking is always clamped so playback can
/// never drift into the previous or next sentence.
public struct PlaybackWindow: Equatable, Sendable {
    public let start: Double
    public let end: Double

    public init?(start: Double, end: Double) {
        guard start.isFinite, end.isFinite, end > start, start >= 0 else { return nil }
        self.start = start
        self.end = end
    }

    public var duration: Double { end - start }

    public func clamped(_ time: Double) -> Double {
        if time.isNaN { return start }
        if time == .infinity { return end }
        if time == -.infinity { return start }
        return min(max(time, start), end)
    }

    public func seek(from current: Double, by delta: Double) -> Double {
        guard delta.isFinite else { return clamped(current) }
        return clamped(current + delta)
    }

    public func elapsed(for current: Double) -> Double {
        max(0, clamped(current) - start)
    }

    public func isAtStart(_ current: Double) -> Bool {
        clamped(current) <= start + 0.001
    }

    public func isAtEnd(_ current: Double) -> Bool {
        clamped(current) >= end - 0.001
    }
}
