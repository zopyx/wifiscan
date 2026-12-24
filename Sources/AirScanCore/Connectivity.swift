import Foundation
import CoreWLAN

/// Live connected-interface reading, cheap enough for a menu-bar timer (no scan).
public struct ConnectionSnapshot: Sendable, Equatable {
    public var ssid: String?
    public var rssi: Int
    public var noise: Int
    public var channel: Int
    public var band: WiFiBand
    public var widthMHz: Int
    public var phy: String?
    public var powerOn: Bool

    public init(ssid: String?, rssi: Int, noise: Int, channel: Int, band: WiFiBand,
                widthMHz: Int, phy: String?, powerOn: Bool) {
        self.ssid = ssid
        self.rssi = rssi
        self.noise = noise
        self.channel = channel
        self.band = band
        self.widthMHz = widthMHz
        self.phy = phy
        self.powerOn = powerOn
    }

    public var snr: Int { powerOn ? rssi - noise : 0 }
}

public protocol ConnectionReading: Sendable {
    func current() -> ConnectionSnapshot?
}

/// Reads the default Wi-Fi interface. SSID may be nil without Location access;
/// RSSI, channel and band always work.
public struct CoreWLANConnectionReader: ConnectionReading {
    public init() {}

    public func current() -> ConnectionSnapshot? {
        guard let iface = CWWiFiClient.shared().interface() else { return nil }
        let power = iface.powerOn()
        let channel = iface.wlanChannel()
        return ConnectionSnapshot(
            ssid: power ? iface.ssid() : nil,
            rssi: power ? iface.rssiValue() : 0,
            noise: power ? iface.noiseMeasurement() : 0,
            channel: power ? (channel?.channelNumber ?? 0) : 0,
            band: power ? WiFiBand(channelBandRawValue: channel?.channelBand.rawValue ?? 0) : .unknown,
            widthMHz: power ? Self.widthMHz(channel?.channelWidth.rawValue ?? 0) : 0,
            phy: power ? iface.activePHYMode().swiftName : nil,
            powerOn: power
        )
    }

    private static func widthMHz(_ raw: Int) -> Int {
        switch raw {
        case 1: return 20
        case 2: return 40
        case 3: return 80
        case 4: return 160
        default: return 20
        }
    }
}

// MARK: - Channel watch

public enum ChannelAlert: Equatable, Sendable {
    /// The connected access point moved to another channel.
    case channelChanged(ssid: String, from: Int, to: Int)
    /// A new foreign network is strong on (or overlapping) the connected channel.
    case strongNeighbour(ssid: String, neighbour: String, channel: Int, rssi: Int)

    public var title: String {
        switch self {
        case .channelChanged:
            return "Channel changed"
        case .strongNeighbour:
            return "Strong neighbour on your channel"
        }
    }

    public var body: String {
        switch self {
        case let .channelChanged(ssid, from, to):
            let name = ssid.isEmpty ? "Your network" : ssid
            return "\(name) moved from channel \(from) to \(to)."
        case let .strongNeighbour(ssid, neighbour, channel, rssi):
            let mine = ssid.isEmpty ? "your network" : ssid
            let other = neighbour.isEmpty ? "A hidden network" : neighbour
            return "\(other) is at \(rssi) dBm on channel \(channel), next to \(mine)."
        }
    }
}

/// Compares successive scans and reports the two changes users care about: their
/// own access point hopping channels, and a strong neighbour landing on it.
public struct ChannelWatch: Sendable {
    public var strongThreshold: Int
    /// A neighbour must not be more than this many dB weaker than our own signal
    /// to count — a -78 dBm network is background noise when ours is at -45.
    public var relativeMargin: Int

    private var lastSSID: String?
    private var lastChannel: Int = 0
    private var alerted: Set<String> = []

    public init(strongThreshold: Int = -70, relativeMargin: Int = 8) {
        self.strongThreshold = strongThreshold
        self.relativeMargin = relativeMargin
    }

    public mutating func evaluate(networks: [WiFiNetwork], connected: InterfaceInfo) -> [ChannelAlert] {
        let present = Set(networks.map(\.id))
        alerted.formIntersection(present)

        guard connected.powerOn, connected.channel > 0 else {
            lastChannel = 0
            lastSSID = connected.ssid
            return []
        }

        var alerts: [ChannelAlert] = []
        let ssid = connected.ssid ?? ""

        if lastChannel > 0, lastChannel != connected.channel, lastSSID == ssid {
            alerts.append(.channelChanged(ssid: ssid, from: lastChannel, to: connected.channel))
        }
        lastChannel = connected.channel
        lastSSID = ssid

        let own = occupiedRange(channel: connected.channel, widthMHz: connected.widthMHz, band: connected.band)
        for net in networks where net.id != connected.bssid {
            guard net.rssi >= strongThreshold, net.rssi >= connected.rssi - relativeMargin else { continue }
            let range = occupiedRange(channel: net.channel, widthMHz: net.widthMHz, band: net.band)
            guard rangesOverlap(own, range), !alerted.contains(net.id) else { continue }
            alerted.insert(net.id)
            alerts.append(.strongNeighbour(ssid: ssid, neighbour: net.ssid, channel: net.channel, rssi: net.rssi))
        }
        return alerts
    }

    private func occupiedRange(channel: Int, widthMHz: Int, band: WiFiBand) -> ClosedRange<Double> {
        let half = Double(max(widthMHz, 20)) / 2
        return (frequency(channel: channel, band: band) - half)...(frequency(channel: channel, band: band) + half)
    }

    private func frequency(channel: Int, band: WiFiBand) -> Double {
        switch band {
        case .band24: return 2407 + 5 * Double(channel - 1)
        case .band5: return 5000 + 5 * Double(channel)
        case .band6: return 5950 + 5 * Double(channel)
        case .unknown: return Double(channel)
        }
    }

    private func rangesOverlap(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> Bool {
        a.lowerBound < b.upperBound && b.lowerBound < a.upperBound
    }
}

// MARK: - Survey / history export

public enum HistoryCSV {
    public static let header = ["ssid", "bssid", "band", "channel", "first_seen", "last_seen",
                                "scans", "min_rssi", "max_rssi", "avg_rssi", "samples"]

    /// One row per recorded access point, newest first. The whole signal history,
    /// which is what a walk-through survey produces.
    public static func string(for history: SignalHistory) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = [header.joined(separator: ",")]
        let records = history.records.values.sorted { $0.lastSeen > $1.lastSeen }
        for record in records {
            let fields: [String] = [
                CSVExporter.escape(record.ssid),
                CSVExporter.escape(record.bssid ?? ""),
                record.band.rawValue,
                String(record.channel),
                formatter.string(from: record.firstSeen),
                formatter.string(from: record.lastSeen),
                String(record.scans),
                String(record.minRSSI),
                String(record.maxRSSI),
                String(record.averageRSSI),
                String(record.samples.count),
            ]
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

// MARK: - CLI / scripting JSON

public enum CLIReport {
    /// Machine-readable scan result for `--json`, Shortcuts and shell pipelines.
    public static func json(for result: ScanResult) -> String {
        let formatter = ISO8601DateFormatter()
        var networks: [[String: Any]] = []
        for net in result.networks {
            var entry: [String: Any] = [
                "ssid": net.ssid,
                "rssi": net.rssi,
                "noise": net.noise,
                "quality": net.signalQuality,
                "channel": net.channel,
                "width_mhz": net.widthMHz,
                "band": net.band.rawValue,
                "security": net.security.label,
                "phy": net.phy,
                "hidden": net.isHidden,
                "seen_at": formatter.string(from: net.seenAt),
            ]
            if let snr = net.snr { entry["snr"] = snr }
            if let bssid = net.bssid {
                entry["bssid"] = bssid
                if let vendor = VendorLookup.vendor(for: bssid) { entry["vendor"] = vendor }
            }
            if let country = net.countryCode { entry["country"] = country }
            networks.append(entry)
        }
        let iface = result.interface
        var root: [String: Any] = [
            "interface": iface?.name ?? "",
            "power_on": iface?.powerOn ?? false,
            "scan_seconds": result.duration,
            "names_redacted": result.namesRedacted,
            "network_count": networks.count,
            "networks": networks,
        ]
        if let iface {
            root["connected"] = [
                "ssid": iface.ssid ?? "",
                "bssid": iface.bssid ?? "",
                "channel": iface.channel,
                "band": iface.band.rawValue,
                "rssi": iface.rssi,
            ]
        }
        let data = (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
