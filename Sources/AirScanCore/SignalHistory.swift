import Foundation

public struct SignalSample: Codable, Sendable, Identifiable, Hashable {
    public var id: Date { time }
    public var time: Date
    public var rssi: Int
    public var noise: Int

    public init(time: Date, rssi: Int, noise: Int) {
        self.time = time
        self.rssi = rssi
        self.noise = noise
    }
}

public struct NetworkRecord: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var ssid: String
    public var bssid: String?
    public var band: WiFiBand
    public var channel: Int
    public var firstSeen: Date
    public var lastSeen: Date
    public var maxRSSI: Int
    public var minRSSI: Int
    public var scans: Int
    public var samples: [SignalSample]

    public var averageRSSI: Int {
        guard !samples.isEmpty else { return maxRSSI }
        return samples.reduce(0) { $0 + $1.rssi } / samples.count
    }
}

/// Rolling per-network signal history, persisted as JSON between launches.
public struct SignalHistory: Codable, Sendable {
    public static let maxSamples = 180
    public private(set) var records: [String: NetworkRecord] = [:]

    public init() {}

    public var isEmpty: Bool { records.isEmpty }

    public mutating func record(_ networks: [WiFiNetwork], at date: Date = Date()) {
        for net in networks where !net.nameUnavailable {
            var record = records[net.id] ?? NetworkRecord(
                id: net.id,
                ssid: net.displayName,
                bssid: net.bssid,
                band: net.band,
                channel: net.channel,
                firstSeen: date,
                lastSeen: date,
                maxRSSI: net.rssi,
                minRSSI: net.rssi,
                scans: 0,
                samples: []
            )
            record.ssid = net.displayName
            record.bssid = net.bssid ?? record.bssid
            record.band = net.band
            record.channel = net.channel
            record.lastSeen = date
            record.maxRSSI = max(record.maxRSSI, net.rssi)
            record.minRSSI = min(record.minRSSI, net.rssi)
            record.scans += 1
            record.samples.append(SignalSample(time: date, rssi: net.rssi, noise: net.noise))
            if record.samples.count > Self.maxSamples {
                record.samples.removeFirst(record.samples.count - Self.maxSamples)
            }
            records[net.id] = record
        }
    }

    public mutating func prune(keeping keys: Set<String>, maximum: Int = 400) {
        for key in records.keys where !keys.contains(key) {
            // Dormant networks are kept so their history survives a later visit;
            // only the overall cap below actually removes anything.
            _ = key
        }
        if records.count > maximum {
            let ordered = records.values.sorted { $0.lastSeen > $1.lastSeen }
            var fresh: [String: NetworkRecord] = [:]
            for record in ordered.prefix(maximum) { fresh[record.id] = record }
            records = fresh
        }
    }

    public func record(for id: String) -> NetworkRecord? { records[id] }

    public func samples(for id: String) -> [SignalSample] { records[id]?.samples ?? [] }

    public mutating func removeAll() { records.removeAll() }

    // MARK: Persistence

    public static func storeURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("AirScan", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("signal-history.json")
    }

    public static func load(from url: URL? = nil) -> SignalHistory {
        let target = url ?? storeURL()
        guard let data = try? Data(contentsOf: target) else { return SignalHistory() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(SignalHistory.self, from: data)) ?? SignalHistory()
    }

    public func save(to url: URL? = nil) {
        let target = url ?? Self.storeURL()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: target, options: .atomic)
    }
}
