import Foundation

/// A channel worth moving to, and the reason in a sentence the user can act on.
///
/// The load maths lives in `ChannelAnalysis.scores`; this layer turns numbers into
/// advice: which channel, how wide, what it costs to stay put, and the two traps
/// people fall into (overlapping 2.4 GHz channels and DFS channels that look empty).
public struct ChannelAdvice: Sendable, Equatable {
    public var channel: Int
    /// Widest width that is clear around `channel`, in MHz.
    public var widthMHz: Int
    public var load: Double
    /// 0…100 against the busiest channel in the band.
    public var percent: Int
    public var networkCount: Int
    public var band: WiFiBand
    /// 5 GHz channel that radar sharing can take away (52…144).
    public var needsDFS: Bool
    public var currentChannel: Int?
    public var currentLoad: Double?
    public var headline: String
    public var detail: String
}

public extension ChannelAnalysis {
    /// Channels a router should actually be set to: 1/6/11 on 2.4 GHz because
    /// everything else overlaps, every 20 MHz primary elsewhere.
    static func candidateChannels(for band: WiFiBand) -> [Int] {
        switch band {
        case .band24: return [1, 6, 11]
        case .band5, .band6: return primariesInBand(band)
        case .unknown: return []
        }
    }

    /// Channels between 52 and 144 need DFS: they are shared with radar and the AP
    /// may vacate them, so an empty DFS channel is a worse answer than a quiet one.
    static func needsDFS(_ channel: Int, band: WiFiBand) -> Bool {
        band == .band5 && (52...144).contains(channel)
    }

    static func advice(for networks: [WiFiNetwork],
                       band: WiFiBand,
                       currentChannel: Int? = nil) -> ChannelAdvice? {
        let scores = scores(for: networks, band: band)
        let candidates = Set(candidateChannels(for: band))
        let usable = scores.filter { candidates.contains($0.channel) }
        guard !usable.isEmpty else { return nil }

        // Quietest first, with DFS carrying a standing penalty: radar can take the
        // channel away, so it should win only when clearly quieter, never on a tie.
        let ranked = usable.sorted { a, b in
            let aCost = cost(a, band: band)
            let bCost = cost(b, band: band)
            if abs(aCost - bCost) > 0.0001 { return aCost < bCost }
            let aDFS = needsDFS(a.channel, band: band)
            let bDFS = needsDFS(b.channel, band: band)
            if aDFS != bDFS { return !bDFS }
            return a.channel < b.channel
        }
        let best = ranked[0]
        let width = widestClearWidth(channel: best.channel, band: band, networks: networks)
        let currentScore = currentChannel.flatMap { channel in
            scores.first { $0.channel == channel }
        }
        let dfs = needsDFS(best.channel, band: band)

        var headline: String
        if let currentChannel, currentChannel == best.channel {
            headline = "You are already on the best channel."
        } else {
            headline = "Use channel \(best.channel) at \(width) MHz."
        }

        var parts: [String] = []
        if best.networkCount == 0 {
            // A single scan cannot prove a channel is empty in the world, only
            // that nothing overlapping was heard.
            parts.append("No overlapping access points detected in this scan.")
        } else {
            let plural = best.networkCount == 1 ? "network" : "networks"
            let strongest = strongestOverlap(channel: best.channel, band: band, networks: networks)
                .map { " (strongest \($0) dBm)" } ?? ""
            parts.append("\(best.networkCount) overlapping \(plural)\(strongest).")
        }
        if let currentChannel, currentChannel != best.channel, let currentScore {
            let curPlural = currentScore.networkCount == 1 ? "network" : "networks"
            let curStrongest = strongestOverlap(channel: currentChannel, band: band, networks: networks)
                .map { " (strongest \($0) dBm)" } ?? ""
            parts.append("Your channel \(currentChannel): \(currentScore.networkCount) overlapping \(curPlural)\(curStrongest).")
            let ratio = currentScore.load / max(best.load, 0.001)
            if ratio >= 1.15 {
                parts.append("Moving would cut the detected overlap clearly; scan again after switching to verify.")
            } else {
                parts.append("The difference is small — stay on Auto unless you still see problems.")
            }
        }
        if dfs {
            parts.append("DFS channel: radar can force the access point to switch.")
        }
        if band == .band24 {
            parts.append("Only 1, 6 and 11 avoid overlap here.")
        }

        return ChannelAdvice(channel: best.channel,
                             widthMHz: width,
                             load: best.load,
                             percent: best.percent,
                             networkCount: best.networkCount,
                             band: band,
                             needsDFS: dfs,
                             currentChannel: currentChannel,
                             currentLoad: currentScore?.load,
                             headline: headline,
                             detail: parts.joined(separator: " "))
    }

    /// Strongest RSSI of any network whose occupied block covers `channel`.
    static func strongestOverlap(channel: Int, band: WiFiBand, networks: [WiFiNetwork]) -> Int? {
        let probe = ChannelMath.frequencyMHz(channel: channel, band: band)
        var strongest: Int?
        for net in networks where net.band == band {
            let block = ChannelMath.block(center: net.channel, width: net.widthMHz, band: band)
            guard probe >= block.low, probe <= block.high else { continue }
            if strongest == nil || net.rssi > strongest! { strongest = net.rssi }
        }
        return strongest
    }

    /// Ranking cost: interference plus a fixed price for DFS, so an empty DFS
    /// channel only wins against a non-DFS channel that is actually busy.
    static func cost(_ score: ChannelScore, band: WiFiBand) -> Double {
        needsDFS(score.channel, band: band) ? score.load * 1.6 + 0.08 : score.load
    }

    /// Widest 20/40/80/160 MHz block around `channel` that no other network touches.
    static func widestClearWidth(channel: Int, band: WiFiBand, networks: [WiFiNetwork]) -> Int {
        // 2.4 GHz has no useful wide channels: 40 MHz spans almost the whole band.
        guard band != .band24 else { return 20 }

        let others = networks.filter { $0.band == band }
        for width in [160, 80, 40] {
            let block = ChannelMath.block(center: channel, width: width, band: band)
            let clear = others.allSatisfy { net in
                let theirs = ChannelMath.block(center: net.channel, width: net.widthMHz, band: band)
                return theirs.high <= block.low || theirs.low >= block.high
            }
            if clear { return width }
        }
        return 20
    }
}
