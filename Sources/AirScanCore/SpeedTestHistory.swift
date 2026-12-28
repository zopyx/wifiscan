import Foundation

/// Finished speed tests, newest first, persisted as JSON between launches.
/// The cap keeps the file and the "Recent results" card small — the point is to
/// compare the line over time, not to keep an archive.
public struct SpeedTestHistory: Codable, Sendable, Equatable {
    public static let maxEntries = 30

    public private(set) var entries: [SpeedTestResult]

    public init(entries: [SpeedTestResult] = []) {
        self.entries = Array(entries.prefix(Self.maxEntries))
    }

    public var isEmpty: Bool { entries.isEmpty }

    /// A new history with `result` at the front, trimmed to the cap.
    public func appending(_ result: SpeedTestResult) -> SpeedTestHistory {
        var next = entries
        next.insert(result, at: 0)
        if next.count > Self.maxEntries {
            next.removeLast(next.count - Self.maxEntries)
        }
        return SpeedTestHistory(entries: next)
    }

    // MARK: Persistence

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("AirScan", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("speedtest-history.json")
    }

    /// Loads the stored history; a missing or unreadable file is an empty history,
    /// never an error the app has to handle.
    public static func load(from url: URL? = nil) -> SpeedTestHistory {
        let target = url ?? defaultURL()
        guard let data = try? Data(contentsOf: target) else { return SpeedTestHistory() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(SpeedTestHistory.self, from: data)) ?? SpeedTestHistory()
    }

    public func save(to url: URL? = nil) {
        let target = url ?? Self.defaultURL()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: target, options: .atomic)
    }

    // MARK: CSV export

    public static let csvHeader = [
        "measured_at", "server", "backend", "download_mbps", "upload_mbps",
        "latency_idle_ms", "latency_loaded_ms", "jitter_ms", "stability_percent",
    ]

    /// One row per finished test, first line the header. Values carry one decimal
    /// with a dot (a CSV reader in another locale expects that), timestamps are
    /// ISO8601 in UTC.
    public func csv() -> String {
        let stamp = ISO8601DateFormatter()
        var lines = [Self.csvHeader.joined(separator: ",")]
        for entry in entries {
            let fields: [String] = [
                stamp.string(from: entry.measuredAt),
                CSVExporter.escape(entry.server.display),
                CSVExporter.escape(entry.backendID),
                String(format: "%.1f", entry.downloadMbps),
                String(format: "%.1f", entry.uploadMbps),
                String(format: "%.1f", entry.latencyIdleMs),
                entry.latencyLoadedMs.map { String(format: "%.1f", $0) } ?? "",
                String(format: "%.1f", entry.jitterMs),
                String(format: "%.1f", entry.stabilityPercent),
            ]
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}
