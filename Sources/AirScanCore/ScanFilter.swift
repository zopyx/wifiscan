import Foundation

/// Everything the user can narrow the list by: name, band, security, signal floor,
/// channel and hidden/secure-only switches.
public struct ScanFilter: Equatable, Sendable {
    public var query: String = ""
    public var bands: Set<WiFiBand> = []
    public var securityGroups: Set<WiFiSecurity.Group> = []
    public var channelQuery: String = ""
    /// Inclusive frequency window in MHz. A network matches when its channel
    /// block (centre ± width/2) touches the window.
    public var frequencyMin: Double? = nil
    public var frequencyMax: Double? = nil
    public var minRSSI: Int = -100
    public var secureOnly: Bool = false
    /// Networking convention: access points that broadcast no SSID are noise for
    /// most people, so they stay out of the list until asked for.
    public var showHidden: Bool = false
    public var sortKey: SortKey = .signal
    public var sortAscending: Bool = false

    public init() {}

    public var frequencyRange: ClosedRange<Double>? {
        guard frequencyMin != nil || frequencyMax != nil else { return nil }
        let low = frequencyMin ?? 0
        let high = frequencyMax ?? 100_000
        return low <= high ? low...high : high...low
    }

    public var frequencyLabel: String? {
        guard let range = frequencyRange else { return nil }
        return String(format: "%.0f–%.0f MHz", range.lowerBound, range.upperBound)
    }

    public mutating func setFrequencyRange(_ range: ClosedRange<Double>?) {
        frequencyMin = range?.lowerBound
        frequencyMax = range?.upperBound
    }

    public var isActive: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
            || !bands.isEmpty
            || !securityGroups.isEmpty
            || !channelQuery.trimmingCharacters(in: .whitespaces).isEmpty
            || frequencyRange != nil
            || minRSSI > -100
            || secureOnly
            || showHidden
    }

    public var activeCount: Int {
        var n = 0
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { n += 1 }
        if !bands.isEmpty { n += 1 }
        if !securityGroups.isEmpty { n += 1 }
        if !channelQuery.trimmingCharacters(in: .whitespaces).isEmpty { n += 1 }
        if frequencyRange != nil { n += 1 }
        if minRSSI > -100 { n += 1 }
        if secureOnly { n += 1 }
        if showHidden { n += 1 }
        return n
    }

    public mutating func reset() {
        let key = sortKey
        let asc = sortAscending
        self = ScanFilter()
        sortKey = key
        sortAscending = asc
    }

    public func matches(_ network: WiFiNetwork) -> Bool {
        if !bands.isEmpty && !bands.contains(network.band) { return false }
        if !securityGroups.isEmpty && !securityGroups.contains(network.security.group) { return false }
        if network.rssi < minRSSI { return false }
        if secureOnly && !network.security.isSecure { return false }
        // A withheld name (no Location permission) is not a hidden network:
        // the radio data is still usable, so only intentional hidden APs are filtered.
        if !showHidden && network.isHidden && !network.nameUnavailable { return false }

        if let window = frequencyRange {
            let block = ChannelMath.block(center: network.channel, width: network.widthMHz, band: network.band)
            if block.high < window.lowerBound || block.low > window.upperBound { return false }
        }

        let trimmedChannel = channelQuery.trimmingCharacters(in: .whitespaces)
        if !trimmedChannel.isEmpty {
            guard channelMatches(network, raw: trimmedChannel) else { return false }
        }

        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return true }
        return nameMatches(network, needle: trimmed)
    }

    private func nameMatches(_ network: WiFiNetwork, needle: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if network.ssid.range(of: needle, options: options) != nil { return true }
        if let bssid = network.bssid, bssid.range(of: needle, options: options) != nil { return true }
        if let vendor = network.vendor, vendor.range(of: needle, options: options) != nil { return true }
        if network.security.label.range(of: needle, options: options) != nil { return true }
        return false
    }

    /// Accepts "36", "5ghz", "6e", "2.4", "2412" (a frequency in MHz) and "5.0".
    private func channelMatches(_ network: WiFiNetwork, raw: String) -> Bool {
        let lower = raw.lowercased().replacingOccurrences(of: " ", with: "")
        if lower.contains("ghz") || lower == "6e" || lower.contains(".") {
            let digits = lower.replacingOccurrences(of: "ghz", with: "")
                .replacingOccurrences(of: "e", with: "")
                .replacingOccurrences(of: ",", with: ".")
            guard let bandValue = Double(digits) else { return false }
            switch bandValue {
            case 2.4: return network.band == .band24
            case 5.0: return network.band == .band5
            case 6.0: return network.band == .band6
            default: return false
            }
        }
        guard let value = Int(lower) else { return false }
        if value > 1000 {
            // A frequency in MHz: match the block the network sits on.
            let block = ChannelMath.block(center: network.channel, width: network.widthMHz, band: network.band)
            return Double(value) >= block.low - 10 && Double(value) <= block.high + 10
        }
        // A channel number: match the channel itself or any wide block covering it.
        guard let needle = Int(lower) else { return false }
        if network.channel == needle { return true }
        let netBlock = ChannelMath.block(center: network.channel, width: network.widthMHz, band: network.band)
        let target = ChannelMath.frequencyMHz(channel: needle, band: network.band)
        if target > 0 && target >= netBlock.low && target <= netBlock.high { return true }
        return false
    }

    public func apply(to networks: [WiFiNetwork]) -> [WiFiNetwork] {
        networks.filter(matches).sorted(by: comparator)
    }

    public func comparator(_ a: WiFiNetwork, _ b: WiFiNetwork) -> Bool {
        // `less` is the natural order for the key (signal: strongest first,
        // text keys: A→Z); the ascending flag mirrors it.
        sortAscending ? less(b, a) : less(a, b)
    }

    /// Strict ascending order for the active key, with a deterministic tiebreak so
    /// equal rows cannot compare true in both directions.
    private func less(_ a: WiFiNetwork, _ b: WiFiNetwork) -> Bool {
        switch sortKey {
        case .signal:
            // Natural order for signal strength is strongest first.
            if a.rssi != b.rssi { return a.rssi > b.rssi }
        case .name:
            break
        case .channel:
            if a.band != b.band { return a.band.sortIndex < b.band.sortIndex }
            if a.channel != b.channel { return a.channel < b.channel }
            if a.rssi != b.rssi { return a.rssi > b.rssi }
        case .band:
            if a.band != b.band { return a.band.sortIndex < b.band.sortIndex }
            if a.rssi != b.rssi { return a.rssi > b.rssi }
        case .security:
            let order = a.security.label.localizedStandardCompare(b.security.label)
            if order != .orderedSame { return order == .orderedAscending }
        case .phy:
            let order = a.phy.localizedStandardCompare(b.phy)
            if order != .orderedSame { return order == .orderedAscending }
        case .firstSeen:
            if a.seenAt != b.seenAt { return a.seenAt < b.seenAt }
        }
        let order = a.displayName.localizedStandardCompare(b.displayName)
        if order != .orderedSame { return order == .orderedAscending }
        return a.id < b.id
    }
}

public extension WiFiBand {
    var sortIndex: Int {
        switch self {
        case .band24: return 0
        case .band5: return 1
        case .band6: return 2
        case .unknown: return 3
        }
    }

    /// The frequency span this band covers, in MHz.
    var frequencyRange: ClosedRange<Double> {
        switch self {
        case .band24: return 2400...2483.5
        case .band5: return 5150...5895
        case .band6: return 5925...7125
        case .unknown: return 0...100_000
        }
    }
}
