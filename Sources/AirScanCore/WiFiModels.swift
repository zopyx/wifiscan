import Foundation

// MARK: - Band

public enum WiFiBand: String, CaseIterable, Codable, Sendable, Identifiable {
    case band24 = "2.4 GHz"
    case band5 = "5 GHz"
    case band6 = "6 GHz"
    case unknown = "Unknown"

    public var id: String { rawValue }

    /// Short label used in pills: "2.4", "5", "6".
    public var short: String {
        switch self {
        case .band24: return "2.4"
        case .band5: return "5"
        case .band6: return "6"
        case .unknown: return "?"
        }
    }

    public var title: String {
        switch self {
        case .band24: return "2.4 GHz"
        case .band5: return "5 GHz"
        case .band6: return "6 GHz"
        case .unknown: return "Unknown band"
        }
    }

    /// Primaries only — the three non-overlapping 2.4 GHz channels.
    public var candidateChannels: [Int] {
        switch self {
        case .band24: return [1, 6, 11]
        case .band5: return [36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120,
                             124, 128, 132, 136, 140, 144, 149, 153, 157, 161, 165]
        case .band6: return Array(stride(from: 1, through: 233, by: 4))
        case .unknown: return []
        }
    }

    public init(channelBandRawValue raw: Int) {
        switch raw {
        case 1: self = .band24
        case 2: self = .band5
        case 3: self = .band6
        default: self = .unknown
        }
    }
}

// MARK: - Security

public struct WiFiSecurity: Hashable, Codable, Sendable, Identifiable {
    public enum Group: String, CaseIterable, Codable, Sendable, Identifiable {
        case open = "Open"
        case wep = "WEP"
        case wpa = "WPA"
        case wpa2 = "WPA2"
        case wpa3 = "WPA3"
        case owe = "OWE"
        case enterprise = "Enterprise"

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .open: return "Open"
            case .wep: return "WEP"
            case .wpa: return "WPA"
            case .wpa2: return "WPA2"
            case .wpa3: return "WPA3"
            case .owe: return "OWE"
            case .enterprise: return "Enterprise"
            }
        }

        public var isSecure: Bool {
            switch self {
            case .open, .owe: return false
            default: return true
            }
        }
    }

    public var group: Group
    /// Human label as macOS reports it, e.g. "WPA2/WPA3 Personal".
    public var label: String

    public var id: String { label }

    public init(group: Group, label: String) {
        self.group = group
        self.label = label
    }

    public var isSecure: Bool { group.isSecure }

    public static let openNetwork = WiFiSecurity(group: .open, label: "Open")
}

// MARK: - Network

public struct WiFiNetwork: Identifiable, Hashable, Sendable {
    public var ssid: String
    public var bssid: String?
    public var rssi: Int
    public var noise: Int
    public var channel: Int
    public var widthMHz: Int
    public var band: WiFiBand
    public var security: WiFiSecurity
    public var phy: String
    public var supports6GHz: Bool
    public var beaconInterval: Int
    public var countryCode: String?
    public var isIBSS: Bool
    public var seenAt: Date
    /// Stable identity: BSSID when the OS reveals it, otherwise SSID+band+channel,
    /// and a per-scan ordinal when even the SSID is redacted.
    public var id: String

    public init(
        ssid: String,
        bssid: String?,
        rssi: Int,
        noise: Int,
        channel: Int,
        widthMHz: Int,
        band: WiFiBand,
        security: WiFiSecurity,
        phy: String,
        supports6GHz: Bool = false,
        beaconInterval: Int = 100,
        countryCode: String? = nil,
        isIBSS: Bool = false,
        seenAt: Date = Date(),
        fallbackIndex: Int = 0
    ) {
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.noise = noise
        self.channel = channel
        self.widthMHz = widthMHz
        self.band = band
        self.security = security
        self.phy = phy
        self.supports6GHz = supports6GHz
        self.beaconInterval = beaconInterval
        self.countryCode = countryCode
        self.isIBSS = isIBSS
        self.seenAt = seenAt

        if let bssid, !bssid.isEmpty {
            self.id = bssid.uppercased()
        } else if !ssid.isEmpty {
            self.id = "\(ssid)\u{1F}\(band.rawValue)\u{1F}\(channel)"
        } else {
            self.id = "unnamed\u{1F}\(band.rawValue)\u{1F}\(channel)\u{1F}\(fallbackIndex)"
        }
    }

    public var isHidden: Bool { ssid.isEmpty }

    /// True when macOS did not reveal the network name at all (Location access missing).
    public var nameUnavailable: Bool { ssid.isEmpty && (bssid ?? "").isEmpty }

    public var displayName: String {
        if nameUnavailable { return "Name unavailable" }
        if isHidden { return "Hidden network" }
        return ssid
    }

    public var vendor: String? {
        if let bssid, let hit = VendorLookup.vendor(for: bssid) { return hit }
        return VendorLookup.vendor(forSSID: ssid)
    }

    public var frequencyMHz: Double {
        ChannelMath.frequencyMHz(channel: channel, band: band)
    }

    public var frequencyLabel: String {
        String(format: "%.0f MHz", frequencyMHz)
    }

    public var snr: Int? {
        guard noise < 0, rssi <= 0 else { return nil }
        return rssi - noise
    }

    public var signalBars: Int { SignalScale.bars(for: rssi) }
    public var signalQuality: Int { SignalScale.quality(for: rssi) }
    public var signalLabel: String { SignalScale.label(for: rssi) }

    public var widthLabel: String { "\(widthMHz) MHz" }
}

// MARK: - Signal maths

public enum SignalScale {
    /// 0…4 bars.
    public static func bars(for rssi: Int) -> Int {
        switch rssi {
        case (-54)...: return 4
        case -62 ..< -54: return 3
        case -70 ..< -62: return 2
        case -80 ..< -70: return 1
        default: return 0
        }
    }

    /// 0…100, the same curve most scanners show.
    public static func quality(for rssi: Int) -> Int {
        let clamped = min(0, max(-100, rssi))
        let q = 2 * (clamped + 100)
        return min(100, max(0, q))
    }

    public static func label(for rssi: Int) -> String {
        switch rssi {
        case (-54)...: return "Excellent"
        case -62 ..< -54: return "Good"
        case -70 ..< -62: return "Fair"
        case -80 ..< -70: return "Weak"
        default: return "Very weak"
        }
    }
}

// MARK: - Scan result

public struct InterfaceInfo: Sendable, Equatable {
    public var name: String
    public var powerOn: Bool
    public var ssid: String?
    public var bssid: String?
    public var rssi: Int
    public var noise: Int
    public var channel: Int
    public var band: WiFiBand
    public var widthMHz: Int
    public var transmitRate: Double
    public var countryCode: String?
    public var phy: String?
    public var hardwareAddress: String?

    public static let empty = InterfaceInfo(
        name: "—", powerOn: false, ssid: nil, bssid: nil, rssi: 0, noise: 0,
        channel: 0, band: .unknown, widthMHz: 0, transmitRate: 0,
        countryCode: nil, phy: nil, hardwareAddress: nil
    )
}

public struct ScanResult: Sendable {
    public var networks: [WiFiNetwork]
    public var interface: InterfaceInfo?
    public var duration: TimeInterval
    /// macOS hides SSID/BSSID from processes without Location authorisation.
    public var namesRedacted: Bool

    public init(networks: [WiFiNetwork], interface: InterfaceInfo?, duration: TimeInterval, namesRedacted: Bool) {
        self.networks = networks
        self.interface = interface
        self.duration = duration
        self.namesRedacted = namesRedacted
    }
}

// MARK: - Channel maths

public enum ChannelMath {
    /// Centre frequency in MHz for a channel in a band.
    public static func frequencyMHz(channel: Int, band: WiFiBand) -> Double {
        switch band {
        case .band24:
            if channel == 14 { return 2484 }
            return 2412 + Double(channel - 1) * 5
        case .band5:
            return 5000 + Double(channel) * 5
        case .band6:
            return 5950 + Double(channel) * 5
        case .unknown:
            return 0
        }
    }

    /// Frequency span (MHz) a channel occupies.
    public static func spanMHz(width: Int) -> Double {
        Double(max(20, width))
    }

    /// Channel number of the first 20 MHz sub-channel of the block a network sits on.
    ///
    /// The channel macOS reports for a wide network is the *primary* channel, which
    /// is not the middle of the group: an 80 MHz AP on ch 36 occupies 36…48.
    public static func blockStartChannel(channel: Int, width: Int, band: WiFiBand) -> Int {
        let step = max(4, (max(20, width) / 20) * 4) // 20 MHz = 4 channel numbers
        switch band {
        case .band24:
            if channel <= 5 { return 1 }
            if channel <= 10 { return 6 }
            return 11
        case .band5:
            if channel >= 149 { return 149 + ((channel - 149) / step) * step }
            if (36...64).contains(channel) { return 36 + ((channel - 36) / step) * step }
            if (100...144).contains(channel) { return 100 + ((channel - 100) / step) * step }
            return channel
        case .band6:
            return 1 + ((max(1, channel) - 1) / step) * step
        case .unknown:
            return channel
        }
    }

    /// Centre frequency (MHz) of the block a network actually occupies.
    public static func blockCenterMHz(channel: Int, width: Int, band: WiFiBand) -> Double {
        let span = max(20, width)
        guard span > 20 else { return frequencyMHz(channel: channel, band: band) }
        let base = blockStartChannel(channel: channel, width: span, band: band)
        let baseFrequency = frequencyMHz(channel: base, band: band)
        guard baseFrequency > 0 else { return frequencyMHz(channel: channel, band: band) }
        return baseFrequency + Double(span) / 2 - 10
    }

    /// The frequency span an 80/160 MHz network actually occupies.
    public static func block(center: Int, width: Int, band: WiFiBand) -> (low: Double, high: Double) {
        let middle = blockCenterMHz(channel: center, width: width, band: band)
        guard middle > 0 else { return (0, 0) }
        let half = spanMHz(width: width) / 2
        return (middle - half, middle + half)
    }

    public static func overlaps(a: (channel: Int, width: Int, band: WiFiBand),
                                b: (channel: Int, width: Int, band: WiFiBand)) -> Bool {
        guard a.band == b.band else { return false }
        let ra = block(center: a.channel, width: a.width, band: a.band)
        let rb = block(center: b.channel, width: b.width, band: b.band)
        return ra.low < rb.high && rb.low < ra.high
    }
}

// MARK: - Sort keys

public enum SortKey: String, CaseIterable, Codable, Sendable, Identifiable {
    case signal = "Signal"
    case name = "Name"
    case channel = "Channel"
    case band = "Band"
    case security = "Security"
    case phy = "Mode"
    case firstSeen = "First seen"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .signal: return "dot.radiowaves.left.and.right"
        case .name: return "textformat"
        case .channel: return "waveform.path"
        case .band: return "antenna.radiowaves.left.and.right"
        case .security: return "lock"
        case .phy: return "cpu"
        case .firstSeen: return "clock"
        }
    }
}
