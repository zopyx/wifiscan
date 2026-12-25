import XCTest
@testable import AirScanCore

final class BaselineTests: XCTestCase {

    private func makeInterface(
        ssid: String? = "HomeNet",
        bssid: String? = "AA:BB:CC:DD:EE:01",
        powerOn: Bool = true,
        rssi: Int = -52,
        noise: Int = -92,
        channel: Int = 36,
        band: WiFiBand = .band5,
        widthMHz: Int = 80
    ) -> InterfaceInfo {
        InterfaceInfo(
            name: "en0", powerOn: powerOn, ssid: ssid, bssid: bssid,
            rssi: rssi, noise: noise, channel: channel, band: band,
            widthMHz: widthMHz, transmitRate: 866, countryCode: "DE",
            phy: "ax", hardwareAddress: "00:11:22:33:44:55"
        )
    }

    private func makeSpeed(download: Double = 480, upload: Double = 42,
                           idle: Double = 8, loaded: Double = 21,
                           server: String = "Cloudflare") -> SpeedTestResult {
        SpeedTestResult(
            server: SpeedTestServer(name: server, location: "Frankfurt", colo: "FRA", country: "DE"),
            downloadMbps: download, uploadMbps: upload,
            latencyIdleMs: idle, latencyLoadedMs: loaded,
            measuredAt: testEpoch
        )
    }

    // MARK: Capture

    func testCaptureReturnsNilWhenDisconnected() {
        let baseline = SurveyBaseline.capture(
            networks: [makeNetwork()],
            connected: .empty,
            speed: nil,
            serverName: nil,
            at: testEpoch
        )
        XCTAssertNil(baseline)

        // Power on but no interface identity: still not connected.
        let anonymous = InterfaceInfo(
            name: "en0", powerOn: true, ssid: nil, bssid: nil,
            rssi: -50, noise: -90, channel: 0, band: .unknown,
            widthMHz: 0, transmitRate: 0, countryCode: nil, phy: nil,
            hardwareAddress: nil
        )
        XCTAssertNil(SurveyBaseline.capture(networks: [], connected: anonymous,
                                            speed: nil, serverName: nil, at: testEpoch))
    }

    func testCaptureCountsOverlappingNeighboursAndIgnoresOwnAccessPoint() {
        let own = makeNetwork(ssid: "HomeNet", bssid: "AA:BB:CC:DD:EE:01",
                              rssi: -52, channel: 36, width: 80, band: .band5)
        // Overlaps the 36…48 block.
        let neighbour1 = makeNetwork(ssid: "Neighbour", bssid: "AA:BB:CC:DD:EE:02",
                                     rssi: -64, channel: 44, width: 80, band: .band5)
        // Overlaps too and is the loudest.
        let neighbour2 = makeNetwork(ssid: "Loud", bssid: "AA:BB:CC:DD:EE:03",
                                     rssi: -58, channel: 40, width: 20, band: .band5)
        // Far away on channel 149: no overlap.
        let far = makeNetwork(ssid: "Far", bssid: "AA:BB:CC:DD:EE:04",
                              rssi: -45, channel: 149, width: 80, band: .band5)
        // Same channel number but another band: no overlap.
        let otherBand = makeNetwork(ssid: "Six", bssid: "AA:BB:CC:DD:EE:05",
                                    rssi: -40, channel: 36, width: 80, band: .band6)

        let networks = [own, neighbour1, neighbour2, far, otherBand]
        let interface = makeInterface(rssi: -52, noise: -92, channel: 36, band: .band5, widthMHz: 80)
        let speed = makeSpeed()

        let baseline = SurveyBaseline.capture(networks: networks, connected: interface,
                                              speed: speed, serverName: "Cloudflare · Frankfurt",
                                              at: testEpoch)

        XCTAssertNotNil(baseline)
        XCTAssertEqual(baseline?.savedAt, testEpoch)
        XCTAssertEqual(baseline?.connectedSSID, "HomeNet")
        XCTAssertEqual(baseline?.connectedBSSID, "AA:BB:CC:DD:EE:01")
        XCTAssertEqual(baseline?.channel, 36)
        XCTAssertEqual(baseline?.band, .band5)
        XCTAssertEqual(baseline?.widthMHz, 80)
        XCTAssertEqual(baseline?.rssi, -52)
        XCTAssertEqual(baseline?.noise, -92)
        XCTAssertEqual(baseline?.overlappingCount, 2)
        XCTAssertEqual(baseline?.strongestOverlapRSSI, -58)
        XCTAssertNotNil(baseline?.channelLoad)
        XCTAssertEqual(baseline?.speedDownloadMbps, 480)
        XCTAssertEqual(baseline?.speedUploadMbps, 42)
        XCTAssertEqual(baseline?.speedLatencyIdleMs, 8)
        XCTAssertEqual(baseline?.speedLatencyLoadedMs, 21)
        XCTAssertEqual(baseline?.speedServerName, "Cloudflare · Frankfurt")
    }

    func testCaptureFallsBackToSpeedServerDisplayAndNilWithoutSpeed() {
        let networks = [makeNetwork()]
        let interface = makeInterface()
        let speed = makeSpeed()
        let withSpeed = SurveyBaseline.capture(networks: networks, connected: interface,
                                               speed: speed, serverName: nil, at: testEpoch)
        XCTAssertEqual(withSpeed?.speedServerName, speed.server.display)

        let withoutSpeed = SurveyBaseline.capture(networks: networks, connected: interface,
                                                  speed: nil, serverName: nil, at: testEpoch)
        XCTAssertNotNil(withoutSpeed)
        XCTAssertNil(withoutSpeed?.speedDownloadMbps)
        XCTAssertNil(withoutSpeed?.speedServerName)
    }

    // MARK: Compare

    func testCompareComputesSignedDeltas() {
        let baseline = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -60, noise: -92,
            overlappingCount: 3, strongestOverlapRSSI: -66, channelLoad: 0.8,
            speedDownloadMbps: 400, speedUploadMbps: 40,
            speedLatencyIdleMs: 10, speedLatencyLoadedMs: 30,
            speedServerName: "Cloudflare"
        )
        let current = SurveyBaseline(
            savedAt: testEpoch.addingTimeInterval(60),
            connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -52, noise: -92,
            overlappingCount: 1, strongestOverlapRSSI: -72, channelLoad: 0.3,
            speedDownloadMbps: 520, speedUploadMbps: 35,
            speedLatencyIdleMs: 7, speedLatencyLoadedMs: 45,
            speedServerName: "Cloudflare"
        )

        let comparison = BaselineComparison.compare(baseline: baseline, current: current)
        XCTAssertEqual(comparison.deltas.rssiDelta, 8)
        XCTAssertEqual(comparison.deltas.overlappingDelta, -2)
        XCTAssertEqual(comparison.deltas.strongestOverlapDelta, -6)
        XCTAssertEqual(comparison.deltas.downloadDelta ?? 0, 120, accuracy: 0.001)
        XCTAssertEqual(comparison.deltas.uploadDelta ?? 0, -5, accuracy: 0.001)
        XCTAssertEqual(comparison.deltas.latencyIdleDelta ?? 0, -3, accuracy: 0.001)
        XCTAssertEqual(comparison.deltas.latencyLoadedDelta ?? 0, 15, accuracy: 0.001)
        XCTAssertEqual(comparison.rssiChange, .improved)
        XCTAssertEqual(comparison.overlapChange, .improved)
        XCTAssertEqual(comparison.downloadChange, .improved)
        XCTAssertEqual(comparison.uploadChange, .worse)
        XCTAssertEqual(comparison.latencyIdleChange, .improved)
        XCTAssertEqual(comparison.latencyLoadedChange, .worse)
        XCTAssertEqual(comparison.strongestOverlapChange, .improved)
    }

    func testCompareLeavesMissingSpeedDeltasNilAndFindsNoFlags() {
        let baseline = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -60, overlappingCount: 2
        )
        let current = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "aa:bb:cc:dd:ee:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -60, overlappingCount: 2
        )
        let comparison = BaselineComparison.compare(baseline: baseline, current: current)
        XCTAssertEqual(comparison.deltas.rssiDelta, 0)
        XCTAssertEqual(comparison.deltas.overlappingDelta, 0)
        XCTAssertNil(comparison.deltas.strongestOverlapDelta)
        XCTAssertNil(comparison.deltas.downloadDelta)
        XCTAssertNil(comparison.deltas.uploadDelta)
        XCTAssertNil(comparison.deltas.latencyIdleDelta)
        XCTAssertNil(comparison.deltas.latencyLoadedDelta)
        XCTAssertFalse(comparison.flags.accessPointChanged)
        XCTAssertFalse(comparison.flags.channelChanged)
        XCTAssertFalse(comparison.flags.serverChanged)
        XCTAssertFalse(comparison.flags.hasAny)
        XCTAssertEqual(comparison.rssiChange, .unchanged)
        XCTAssertNil(comparison.downloadChange)
    }

    func testCompareFlagsAccessPointChannelAndServerChanges() {
        let baseline = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -60,
            speedServerName: "Cloudflare"
        )
        // Same SSID, different BSSID: roaming to another access point.
        let roamed = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:99",
            channel: 36, band: .band5, widthMHz: 80, rssi: -60,
            speedServerName: "Cloudflare"
        )
        let roamComparison = BaselineComparison.compare(baseline: baseline, current: roamed)
        XCTAssertTrue(roamComparison.flags.accessPointChanged)
        XCTAssertFalse(roamComparison.flags.channelChanged)
        XCTAssertFalse(roamComparison.flags.serverChanged)

        // Different SSID on the same BSSID is still an access-point change.
        let renamed = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "OtherNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -60,
            speedServerName: "Cloudflare"
        )
        XCTAssertTrue(BaselineComparison.compare(baseline: baseline, current: renamed).flags.accessPointChanged)

        // Channel change.
        let movedChannel = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 40, band: .band5, widthMHz: 80, rssi: -60,
            speedServerName: "Cloudflare"
        )
        let channelComparison = BaselineComparison.compare(baseline: baseline, current: movedChannel)
        XCTAssertFalse(channelComparison.flags.accessPointChanged)
        XCTAssertTrue(channelComparison.flags.channelChanged)
        XCTAssertFalse(channelComparison.flags.serverChanged)

        // Band change is a channel change too.
        let movedBand = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band24, widthMHz: 20, rssi: -60,
            speedServerName: "Cloudflare"
        )
        XCTAssertTrue(BaselineComparison.compare(baseline: baseline, current: movedBand).flags.channelChanged)

        // Server change.
        let otherServer = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -60,
            speedServerName: "M-Lab · Zurich"
        )
        let serverComparison = BaselineComparison.compare(baseline: baseline, current: otherServer)
        XCTAssertFalse(serverComparison.flags.accessPointChanged)
        XCTAssertFalse(serverComparison.flags.channelChanged)
        XCTAssertTrue(serverComparison.flags.serverChanged)
        XCTAssertTrue(serverComparison.flags.hasAny)

        // Missing server on either side does not read as a change.
        let noServer = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -60,
            speedServerName: nil
        )
        XCTAssertFalse(BaselineComparison.compare(baseline: baseline, current: noServer).flags.serverChanged)
        XCTAssertFalse(BaselineComparison.compare(baseline: noServer, current: baseline).flags.serverChanged)
    }

    // MARK: Redacted summary

    func testRedactedSummaryHidesBSSIDsAndNetworkNames() {
        let baseline = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "SecretHomeNet", connectedBSSID: "3C:3E:5F:1A:44:20",
            channel: 36, band: .band5, widthMHz: 80, rssi: -52, noise: -92,
            overlappingCount: 2, strongestOverlapRSSI: -66, channelLoad: 0.4,
            speedDownloadMbps: 480, speedUploadMbps: 42,
            speedLatencyIdleMs: 8, speedLatencyLoadedMs: 21,
            speedServerName: "Cloudflare"
        )
        let current = SurveyBaseline(
            savedAt: testEpoch.addingTimeInterval(120),
            connectedSSID: "GuestNet", connectedBSSID: "AA:BB:CC:DD:EE:99",
            channel: 40, band: .band5, widthMHz: 80, rssi: -60, noise: -92,
            overlappingCount: 4, strongestOverlapRSSI: -58, channelLoad: 0.9,
            speedDownloadMbps: 300, speedUploadMbps: 30,
            speedLatencyIdleMs: 12, speedLatencyLoadedMs: 40,
            speedServerName: "M-Lab"
        )

        let summary = BaselineComparison.redactedSummary(baseline: baseline, current: current)
        XCTAssertFalse(summary.isEmpty)
        XCTAssertFalse(summary.contains("3C:3E:5F:1A:44:20"))
        XCTAssertFalse(summary.contains("AA:BB:CC:DD:EE:99"))
        XCTAssertFalse(summary.contains("3c:3e:5f:1a:44:20"))
        XCTAssertFalse(summary.contains("SecretHomeNet"))
        XCTAssertFalse(summary.contains("GuestNet"))
        XCTAssertTrue(summary.contains("Network A"))
        XCTAssertTrue(summary.contains("Network B"))
        XCTAssertTrue(summary.contains("XX:XX:XX:XX:XX:XX"))
        XCTAssertTrue(summary.contains("access point changed"))
        XCTAssertTrue(summary.contains("-60"))
        XCTAssertTrue(summary.contains("M-Lab"))
        // Forwarding helper on SurveyBaseline produces the same text.
        XCTAssertEqual(SurveyBaseline.redactedSummary(baseline: baseline, current: current), summary)
    }

    func testRedactedSummaryUsesMyNetworkForTheSameSSID() {
        let baseline = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "SecretHomeNet", connectedBSSID: "3C:3E:5F:1A:44:20",
            channel: 36, band: .band5, widthMHz: 80, rssi: -52
        )
        let current = SurveyBaseline(
            savedAt: testEpoch.addingTimeInterval(30), connectedSSID: "SecretHomeNet",
            connectedBSSID: "3C:3E:5F:1A:44:20", channel: 36, band: .band5,
            widthMHz: 80, rssi: -50
        )
        let summary = SurveyBaseline.redactedSummary(baseline: baseline, current: current)
        XCTAssertFalse(summary.contains("SecretHomeNet"))
        XCTAssertFalse(summary.contains("3C:3E:5F:1A:44:20"))
        XCTAssertTrue(summary.contains("My network"))
        XCTAssertTrue(summary.contains("flags,none"))
    }

    // MARK: Persistence

    func testJSONRoundTrip() throws {
        let baseline = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 44, band: .band5, widthMHz: 160, rssi: -58, noise: -93,
            overlappingCount: 3, strongestOverlapRSSI: -61, channelLoad: 0.72,
            speedDownloadMbps: 512.4, speedUploadMbps: 38.9,
            speedLatencyIdleMs: 9.5, speedLatencyLoadedMs: 27.3,
            speedServerName: "Cloudflare · Frankfurt (FRA) · DE"
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(baseline)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(SurveyBaseline.self, from: data)
        XCTAssertEqual(decoded, baseline)
    }

    func testSaveLoadClearUsesInjectedURL() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("airscan-baseline-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("baseline.json")

        XCTAssertNil(SurveyBaseline.load(from: url))

        let baseline = SurveyBaseline(
            savedAt: testEpoch, connectedSSID: "HomeNet", connectedBSSID: "AA:BB:CC:DD:EE:01",
            channel: 36, band: .band5, widthMHz: 80, rssi: -52
        )
        baseline.save(to: url)
        XCTAssertEqual(SurveyBaseline.load(from: url), baseline)

        SurveyBaseline.clear(from: url)
        XCTAssertNil(SurveyBaseline.load(from: url))
    }
}
