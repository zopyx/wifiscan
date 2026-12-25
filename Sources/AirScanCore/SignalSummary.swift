import Foundation

/// Plain-language trend over the stored signal samples.
public enum SignalSummary {
    public enum Trend: Equatable, Sendable {
        case fell(Int)
        case rose(Int)
        case steady
    }

    public struct Result: Equatable, Sendable {
        public var trend: Trend
        public var windowSeconds: TimeInterval
    }

    /// Needs at least three samples spanning five seconds; a delta under 3 dB
    /// reads as steady so noise does not flip the sentence every scan.
    public static func summarize(_ samples: [SignalSample]) -> Result? {
        guard samples.count >= 3 else { return nil }
        let ordered = samples.sorted { $0.time < $1.time }
        guard let first = ordered.first, let last = ordered.last else { return nil }
        let seconds = last.time.timeIntervalSince(first.time)
        guard seconds >= 5 else { return nil }
        let delta = last.rssi - first.rssi
        let trend: Trend = delta <= -3 ? .fell(abs(delta)) : (delta >= 3 ? .rose(delta) : .steady)
        return Result(trend: trend, windowSeconds: seconds)
    }
}
