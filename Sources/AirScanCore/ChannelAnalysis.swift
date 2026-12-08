import Foundation

/// One access point as it should be drawn in the channel graph.
public struct ChannelBar: Identifiable, Sendable {
    public var id: String
    public var ssid: String
    public var channel: Int
    public var widthMHz: Int
    public var rssi: Int
    public var band: WiFiBand
    public var securityLabel: String
    /// Left edge in MHz.
    public var lowMHz: Double
    public var highMHz: Double
}

/// Congestion for one 20 MHz channel slot.
public struct ChannelScore: Identifiable, Sendable {
    public var id: Int { channel }
    public var channel: Int
    public var networkCount: Int
    /// Sum of interference weights, higher = busier.
    public var load: Double
    /// 0…100 normalised against the busiest channel in the band.
    public var percent: Int
}

public enum ChannelAnalysis {
    /// Interference weight of one network on any channel: closer and wider hits harder.
    public static func weight(rssi: Int) -> Double {
        // -40 dBm → 1.0, -90 dBm → ~0.02
        let normalised = max(0, min(1, Double(rssi + 95) / 55))
        return pow(normalised, 1.6)
    }

    public static func bars(for networks: [WiFiNetwork], band: WiFiBand) -> [ChannelBar] {
        networks
            .filter { $0.band == band }
            .map { net in
                let block = ChannelMath.block(center: net.channel, width: net.widthMHz, band: band)
                return ChannelBar(
                    id: net.id,
                    ssid: net.displayName,
                    channel: net.channel,
                    widthMHz: net.widthMHz,
                    rssi: net.rssi,
                    band: band,
                    securityLabel: net.security.label,
                    lowMHz: block.low,
                    highMHz: block.high
                )
            }
            .sorted { $0.lowMHz < $1.lowMHz }
    }

    /// Channel-by-channel load for a band.
    public static func scores(for networks: [WiFiNetwork], band: WiFiBand) -> [ChannelScore] {
        let primaries = primariesInBand(band)
        var raw: [Int: (count: Int, load: Double)] = [:]
        for ch in primaries { raw[ch] = (0, 0) }

        for net in networks where net.band == band {
            let block = ChannelMath.block(center: net.channel, width: net.widthMHz, band: band)
            let w = weight(rssi: net.rssi)
            for ch in primaries {
                let f = ChannelMath.frequencyMHz(channel: ch, band: band)
                guard f >= block.low, f <= block.high else { continue }
                var entry = raw[ch] ?? (0, 0)
                entry.count += 1
                entry.load += w
                raw[ch] = entry
            }
        }

        let maxLoad = raw.values.map(\.load).max() ?? 0
        return primaries.map { ch in
            let entry = raw[ch] ?? (0, 0)
            let percent = maxLoad > 0 ? Int((entry.load / maxLoad * 100).rounded()) : 0
            return ChannelScore(channel: ch, networkCount: entry.count, load: entry.load, percent: percent)
        }
    }

    /// The emptiest primary channel in a band, preferring the low three for 2.4 GHz.
    public static func recommendedChannel(for networks: [WiFiNetwork], band: WiFiBand) -> Int? {
        recommendation(for: networks, band: band)?.channel
    }

    /// Emptiest channel, restricted to 1/6/11 on 2.4 GHz where only those three
    /// are genuinely non-overlapping.
    public static func recommendation(for networks: [WiFiNetwork], band: WiFiBand) -> ChannelScore? {
        let scores = scores(for: networks, band: band)
        let candidates: Set<Int> = band == .band24 ? [1, 6, 11] : Set(scores.map(\.channel))
        return scores
            .filter { candidates.contains($0.channel) }
            .min { a, b in
                if abs(a.load - b.load) < 0.0001 { return a.channel < b.channel }
                return a.load < b.load
            }
    }

    public static func primariesInBand(_ band: WiFiBand) -> [Int] {
        switch band {
        case .band24: return Array(1...13)
        case .band5:
            return [36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120,
                    124, 128, 132, 136, 140, 144, 149, 153, 157, 161, 165]
        case .band6:
            return Array(stride(from: 1, through: 93, by: 4))
        case .unknown: return []
        }
    }

    /// Frequency window (MHz) to draw for a band.
    public static func frequencyWindow(for band: WiFiBand) -> ClosedRange<Double>? {
        switch band {
        case .band24: return 2390...2495
        case .band5: return 5140...5860
        case .band6: return 5945...7135
        case .unknown: return nil
        }
    }

    /// Per-band counts for the little distribution bars.
    public static func countsByBand(_ networks: [WiFiNetwork]) -> [WiFiBand: Int] {
        var counts: [WiFiBand: Int] = [:]
        for net in networks { counts[net.band, default: 0] += 1 }
        return counts
    }
}
