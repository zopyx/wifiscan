import Foundation

// MARK: - Baseline snapshot

/// A snapshot of the connection the user wants to compare against later.
///
/// Pure value type: the App fills it from a scan and an optional speed-test
/// result, stores it as JSON and builds another one after the user moves the
/// Mac or changes a router setting.
public struct SurveyBaseline: Codable, Sendable, Equatable {
    public var savedAt: Date
    public var connectedSSID: String?
    public var connectedBSSID: String?
    public var channel: Int
    public var band: WiFiBand
    public var widthMHz: Int
    public var rssi: Int
    public var noise: Int
    /// Number of other networks whose occupied block overlaps ours.
    public var overlappingCount: Int
    public var strongestOverlapRSSI: Int?
    /// Interference weight of our own channel from `ChannelAnalysis.scores`.
    public var channelLoad: Double?
    public var speedDownloadMbps: Double?
    public var speedUploadMbps: Double?
    public var speedLatencyIdleMs: Double?
    public var speedLatencyLoadedMs: Double?
    public var speedServerName: String?

    public init(
        savedAt: Date = Date(),
        connectedSSID: String? = nil,
        connectedBSSID: String? = nil,
        channel: Int,
        band: WiFiBand,
        widthMHz: Int,
        rssi: Int,
        noise: Int = 0,
        overlappingCount: Int = 0,
        strongestOverlapRSSI: Int? = nil,
        channelLoad: Double? = nil,
        speedDownloadMbps: Double? = nil,
        speedUploadMbps: Double? = nil,
        speedLatencyIdleMs: Double? = nil,
        speedLatencyLoadedMs: Double? = nil,
        speedServerName: String? = nil
    ) {
        self.savedAt = savedAt
        self.connectedSSID = connectedSSID
        self.connectedBSSID = connectedBSSID
        self.channel = channel
        self.band = band
        self.widthMHz = widthMHz
        self.rssi = rssi
        self.noise = noise
        self.overlappingCount = overlappingCount
        self.strongestOverlapRSSI = strongestOverlapRSSI
        self.channelLoad = channelLoad
        self.speedDownloadMbps = speedDownloadMbps
        self.speedUploadMbps = speedUploadMbps
        self.speedLatencyIdleMs = speedLatencyIdleMs
        self.speedLatencyLoadedMs = speedLatencyLoadedMs
        self.speedServerName = speedServerName
    }

    // MARK: Capture

    /// Builds a baseline from one scan and the last speed-test result. Returns
    /// nil when the Mac is not joined to a network.
    ///
    /// `serverName` identifies the speed-test server; when it is nil the result's
    /// server display is used. `date` is injectable so tests can pin the stamp.
    public static func capture(networks: [WiFiNetwork],
                               connected: InterfaceInfo,
                               speed: SpeedTestResult?,
                               serverName: String?,
                               at date: Date = Date()) -> SurveyBaseline? {
        guard connected.powerOn, connected.channel > 0 else { return nil }
        let ssid = connected.ssid.flatMap { $0.isEmpty ? nil : $0 }
        let bssid = connected.bssid.flatMap { $0.isEmpty ? nil : $0 }
        guard ssid != nil || bssid != nil else { return nil }

        let ownRange = occupiedRange(channel: connected.channel,
                                     widthMHz: connected.widthMHz,
                                     band: connected.band)
        var overlapCount = 0
        var strongest: Int?
        for net in networks where net.band == connected.band {
            if isSameAccessPoint(net, ssid: ssid, bssid: bssid) { continue }
            let range = occupiedRange(channel: net.channel, widthMHz: net.widthMHz, band: net.band)
            guard rangesOverlap(ownRange, range) else { continue }
            overlapCount += 1
            if strongest == nil || net.rssi > strongest! { strongest = net.rssi }
        }

        let score = ChannelAnalysis.scores(for: networks, band: connected.band)
            .first { $0.channel == connected.channel }
        let explicitServer = serverName.flatMap { $0.isEmpty ? nil : $0 }
        let resolvedServer = explicitServer ?? speed.map { $0.server.display }

        return SurveyBaseline(
            savedAt: date,
            connectedSSID: ssid,
            connectedBSSID: bssid,
            channel: connected.channel,
            band: connected.band,
            widthMHz: connected.widthMHz,
            rssi: connected.rssi,
            noise: connected.noise,
            overlappingCount: overlapCount,
            strongestOverlapRSSI: strongest,
            channelLoad: score?.load,
            speedDownloadMbps: speed?.downloadMbps,
            speedUploadMbps: speed?.uploadMbps,
            speedLatencyIdleMs: speed?.latencyIdleMs,
            speedLatencyLoadedMs: speed?.latencyLoadedMs,
            speedServerName: resolvedServer
        )
    }

    // MARK: Redacted export

    /// Plain-text CSV-ish summary of the comparison. BSSIDs are always masked
    /// and network names are replaced by "My network" (same name) or
    /// "Network A" / "Network B" (different names), so the text is safe to
    /// paste into a bug report.
    public static func redactedSummary(baseline: SurveyBaseline, current: SurveyBaseline) -> String {
        BaselineComparison.redactedSummary(baseline: baseline, current: current)
    }

    // MARK: Persistence

    public static func storeURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("AirScan", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("baseline.json")
    }

    public static func load(from url: URL? = nil) -> SurveyBaseline? {
        let target = url ?? storeURL()
        guard let data = try? Data(contentsOf: target) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SurveyBaseline.self, from: data)
    }

    public func save(to url: URL? = nil) {
        let target = url ?? Self.storeURL()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: target, options: .atomic)
    }

    public static func clear(from url: URL? = nil) {
        let target = url ?? storeURL()
        try? FileManager.default.removeItem(at: target)
    }

    // MARK: Helpers (occupied block, like ChannelWatch)

    static func occupiedRange(channel: Int, widthMHz: Int, band: WiFiBand) -> ClosedRange<Double> {
        let half = Double(max(widthMHz, 20)) / 2
        let centre = frequencyMHz(channel: channel, band: band)
        return (centre - half)...(centre + half)
    }

    static func frequencyMHz(channel: Int, band: WiFiBand) -> Double {
        switch band {
        case .band24: return 2407 + 5 * Double(channel - 1)
        case .band5: return 5000 + 5 * Double(channel)
        case .band6: return 5950 + 5 * Double(channel)
        case .unknown: return Double(channel)
        }
    }

    static func rangesOverlap(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> Bool {
        a.lowerBound < b.upperBound && b.lowerBound < a.upperBound
    }

    /// True when `net` is the access point we are joined to, so it is not
    /// counted as an overlapping neighbour.
    static func isSameAccessPoint(_ net: WiFiNetwork, ssid: String?, bssid: String?) -> Bool {
        if let bssid, !bssid.isEmpty, let peer = net.bssid, !peer.isEmpty {
            return peer.caseInsensitiveCompare(bssid) == .orderedSame
        }
        if let ssid, !ssid.isEmpty, net.bssid == nil || (net.bssid ?? "").isEmpty {
            return net.ssid == ssid
        }
        return false
    }
}

// MARK: - Comparison

/// What changed between two baselines (current minus baseline). Positive RSSI,
/// download and upload deltas are improvements; positive latency and overlap
/// deltas are not.
public struct BaselineComparison: Equatable, Sendable {
    public enum ChangeDirection: Equatable, Sendable {
        case improved
        case worse
        case unchanged
    }

    public struct Deltas: Equatable, Sendable {
        public var rssiDelta: Int?
        public var overlappingDelta: Int?
        public var strongestOverlapDelta: Int?
        public var downloadDelta: Double?
        public var uploadDelta: Double?
        public var latencyIdleDelta: Double?
        public var latencyLoadedDelta: Double?

        public init(rssiDelta: Int? = nil,
                    overlappingDelta: Int? = nil,
                    strongestOverlapDelta: Int? = nil,
                    downloadDelta: Double? = nil,
                    uploadDelta: Double? = nil,
                    latencyIdleDelta: Double? = nil,
                    latencyLoadedDelta: Double? = nil) {
            self.rssiDelta = rssiDelta
            self.overlappingDelta = overlappingDelta
            self.strongestOverlapDelta = strongestOverlapDelta
            self.downloadDelta = downloadDelta
            self.uploadDelta = uploadDelta
            self.latencyIdleDelta = latencyIdleDelta
            self.latencyLoadedDelta = latencyLoadedDelta
        }
    }

    public struct Flags: Equatable, Sendable {
        public var accessPointChanged: Bool
        public var channelChanged: Bool
        public var serverChanged: Bool

        public init(accessPointChanged: Bool = false,
                    channelChanged: Bool = false,
                    serverChanged: Bool = false) {
            self.accessPointChanged = accessPointChanged
            self.channelChanged = channelChanged
            self.serverChanged = serverChanged
        }

        public var hasAny: Bool { accessPointChanged || channelChanged || serverChanged }
    }

    public var deltas: Deltas
    public var flags: Flags

    public init(deltas: Deltas = Deltas(), flags: Flags = Flags()) {
        self.deltas = deltas
        self.flags = flags
    }

    // MARK: Computed helpers

    public var rssiChange: ChangeDirection? {
        Self.direction(deltas.rssiDelta.map(Double.init), higherIsBetter: true)
    }

    public var overlapChange: ChangeDirection? {
        Self.direction(deltas.overlappingDelta.map(Double.init), higherIsBetter: false)
    }

    public var strongestOverlapChange: ChangeDirection? {
        Self.direction(deltas.strongestOverlapDelta.map(Double.init), higherIsBetter: false)
    }

    public var downloadChange: ChangeDirection? {
        Self.direction(deltas.downloadDelta, higherIsBetter: true)
    }

    public var uploadChange: ChangeDirection? {
        Self.direction(deltas.uploadDelta, higherIsBetter: true)
    }

    public var latencyIdleChange: ChangeDirection? {
        Self.direction(deltas.latencyIdleDelta, higherIsBetter: false)
    }

    public var latencyLoadedChange: ChangeDirection? {
        Self.direction(deltas.latencyLoadedDelta, higherIsBetter: false)
    }

    static func direction(_ delta: Double?, higherIsBetter: Bool) -> ChangeDirection? {
        guard let delta, delta.isFinite else { return nil }
        if abs(delta) < 0.05 { return .unchanged }
        return (delta > 0) == higherIsBetter ? .improved : .worse
    }

    // MARK: Compare

    public static func compare(baseline: SurveyBaseline, current: SurveyBaseline) -> BaselineComparison {
        func difference(_ before: Double?, _ after: Double?) -> Double? {
            guard let before, let after else { return nil }
            return after - before
        }
        func difference(_ before: Int?, _ after: Int?) -> Int? {
            guard let before, let after else { return nil }
            return after - before
        }

        let ssidChanged = baseline.connectedSSID != current.connectedSSID
        let bssidChanged: Bool
        switch (baseline.connectedBSSID, current.connectedBSSID) {
        case let (a?, b?):
            bssidChanged = a.caseInsensitiveCompare(b) != .orderedSame
        case (nil, nil):
            bssidChanged = false
        default:
            bssidChanged = true
        }

        let channelChanged = baseline.channel != current.channel || baseline.band != current.band
        let serverChanged: Bool
        if let before = baseline.speedServerName, let after = current.speedServerName {
            serverChanged = before != after
        } else {
            serverChanged = false
        }

        return BaselineComparison(
            deltas: Deltas(
                rssiDelta: current.rssi - baseline.rssi,
                overlappingDelta: current.overlappingCount - baseline.overlappingCount,
                strongestOverlapDelta: difference(baseline.strongestOverlapRSSI, current.strongestOverlapRSSI),
                downloadDelta: difference(baseline.speedDownloadMbps, current.speedDownloadMbps),
                uploadDelta: difference(baseline.speedUploadMbps, current.speedUploadMbps),
                latencyIdleDelta: difference(baseline.speedLatencyIdleMs, current.speedLatencyIdleMs),
                latencyLoadedDelta: difference(baseline.speedLatencyLoadedMs, current.speedLatencyLoadedMs)
            ),
            flags: Flags(
                accessPointChanged: ssidChanged || bssidChanged,
                channelChanged: channelChanged,
                serverChanged: serverChanged
            )
        )
    }

    // MARK: Redacted summary

    /// CSV-ish plain-text summary safe to share: no BSSIDs and no network names
    /// beyond the "My network" / "Network A" / "Network B" aliases.
    public static func redactedSummary(baseline: SurveyBaseline, current: SurveyBaseline) -> String {
        let comparison = compare(baseline: baseline, current: current)
        let iso = ISO8601DateFormatter()
        let (beforeName, afterName) = aliases(baseline: baseline, current: current)

        func row(_ key: String, _ value: String) -> String {
            "\(CSVExporter.escape(key)),\(CSVExporter.escape(value))"
        }
        func intDelta(_ value: Int?) -> String {
            guard let value else { return "—" }
            return String(format: "%+d", value)
        }
        func doubleDelta(_ value: Double?, digits: Int = 1) -> String {
            guard let value else { return "—" }
            return String(format: "%+.\(digits)f", value)
        }
        func optionalInt(_ value: Int?, unit: String = "") -> String {
            guard let value else { return "—" }
            return "\(value)\(unit)"
        }
        func optionalDouble(_ value: Double?, unit: String = "", digits: Int = 1) -> String {
            guard let value else { return "—" }
            return String(format: "%.\(digits)f", value) + unit
        }

        var lines: [String] = []
        lines.append("AirScan Before & After (redacted)")
        lines.append(row("baseline_saved_at", iso.string(from: baseline.savedAt)))
        lines.append(row("current_saved_at", iso.string(from: current.savedAt)))
        lines.append(row("network_before", beforeName))
        lines.append(row("network_after", afterName))
        lines.append(row("bssid_before", maskedBSSID(baseline.connectedBSSID)))
        lines.append(row("bssid_after", maskedBSSID(current.connectedBSSID)))
        lines.append(row("access_point_changed", comparison.flags.accessPointChanged ? "yes" : "no"))
        lines.append(row("channel_before", "\(baseline.channel) (\(baseline.band.title), \(baseline.widthMHz) MHz)"))
        lines.append(row("channel_after", "\(current.channel) (\(current.band.title), \(current.widthMHz) MHz)"))
        lines.append(row("channel_changed", comparison.flags.channelChanged ? "yes" : "no"))
        lines.append(row("signal_dbm_before", "\(baseline.rssi)"))
        lines.append(row("signal_dbm_after", "\(current.rssi)"))
        lines.append(row("signal_delta_db", intDelta(comparison.deltas.rssiDelta)))
        lines.append(row("overlap_count_before", "\(baseline.overlappingCount)"))
        lines.append(row("overlap_count_after", "\(current.overlappingCount)"))
        lines.append(row("overlap_delta", intDelta(comparison.deltas.overlappingDelta)))
        lines.append(row("strongest_overlap_before", optionalInt(baseline.strongestOverlapRSSI, unit: " dBm")))
        lines.append(row("strongest_overlap_after", optionalInt(current.strongestOverlapRSSI, unit: " dBm")))
        lines.append(row("strongest_overlap_delta_db", intDelta(comparison.deltas.strongestOverlapDelta)))
        lines.append(row("channel_load_before", optionalDouble(baseline.channelLoad, digits: 2)))
        lines.append(row("channel_load_after", optionalDouble(current.channelLoad, digits: 2)))
        lines.append(row("download_mbps_before", optionalDouble(baseline.speedDownloadMbps)))
        lines.append(row("download_mbps_after", optionalDouble(current.speedDownloadMbps)))
        lines.append(row("download_delta_mbps", doubleDelta(comparison.deltas.downloadDelta)))
        lines.append(row("upload_mbps_before", optionalDouble(baseline.speedUploadMbps)))
        lines.append(row("upload_mbps_after", optionalDouble(current.speedUploadMbps)))
        lines.append(row("upload_delta_mbps", doubleDelta(comparison.deltas.uploadDelta)))
        lines.append(row("latency_idle_ms_before", optionalDouble(baseline.speedLatencyIdleMs)))
        lines.append(row("latency_idle_ms_after", optionalDouble(current.speedLatencyIdleMs)))
        lines.append(row("latency_idle_delta_ms", doubleDelta(comparison.deltas.latencyIdleDelta)))
        lines.append(row("latency_loaded_ms_before", optionalDouble(baseline.speedLatencyLoadedMs)))
        lines.append(row("latency_loaded_ms_after", optionalDouble(current.speedLatencyLoadedMs)))
        lines.append(row("latency_loaded_delta_ms", doubleDelta(comparison.deltas.latencyLoadedDelta)))
        lines.append(row("speed_server_before", baseline.speedServerName ?? "—"))
        lines.append(row("speed_server_after", current.speedServerName ?? "—"))
        lines.append(row("server_changed", comparison.flags.serverChanged ? "yes" : "no"))
        var flagList: [String] = []
        if comparison.flags.accessPointChanged { flagList.append("access point changed") }
        if comparison.flags.channelChanged { flagList.append("channel changed") }
        if comparison.flags.serverChanged { flagList.append("server changed") }
        lines.append(row("flags", flagList.isEmpty ? "none" : flagList.joined(separator: "; ")))
        return lines.joined(separator: "\n") + "\n"
    }

    /// "My network" when both baselines name the same network; otherwise the
    /// per-side aliases "Network A" / "Network B". Raw names never leak.
    static func aliases(baseline: SurveyBaseline, current: SurveyBaseline) -> (before: String, after: String) {
        let before = baseline.connectedSSID?.trimmingCharacters(in: .whitespaces)
        let after = current.connectedSSID?.trimmingCharacters(in: .whitespaces)
        let beforeName = (before?.isEmpty == false) ? before : nil
        let afterName = (after?.isEmpty == false) ? after : nil
        if let beforeName, let afterName, beforeName == afterName {
            return ("My network", "My network")
        }
        return (beforeName == nil ? "Unknown network" : "Network A",
                afterName == nil ? "Unknown network" : "Network B")
    }

    static func maskedBSSID(_ bssid: String?) -> String {
        guard let bssid, !bssid.isEmpty else { return "—" }
        return "XX:XX:XX:XX:XX:XX"
    }
}
