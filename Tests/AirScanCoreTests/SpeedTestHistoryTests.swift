import XCTest
@testable import AirScanCore

private func makeSpeedResult(
    index: Int = 0,
    download: Double = 486.2,
    upload: Double = 38.7,
    loaded: Double? = 24.6,
    server: SpeedTestServer = SpeedTestServer(name: "Cloudflare", location: "Frankfurt", colo: "FRA", country: "DE"),
    backendID: String = "cloudflare"
) -> SpeedTestResult {
    SpeedTestResult(
        server: server,
        backendID: backendID,
        durationSeconds: 10,
        parallelStreams: 6,
        downloadMbps: download,
        uploadMbps: upload,
        downloadPeakMbps: 521.0,
        uploadPeakMbps: 44.2,
        downloadBytes: 608_000_000,
        uploadBytes: 48_000_000,
        latencyIdleMs: 11.8,
        latencyLoadedMs: loaded,
        jitterMs: 1.4,
        stabilityPercent: 94,
        measuredAt: testEpoch.addingTimeInterval(Double(index))
    )
}

final class SpeedTestHistoryTests: XCTestCase {
    func testAppendingKeepsNewestFirst() {
        var history = SpeedTestHistory()
        history = history.appending(makeSpeedResult(index: 1))
        history = history.appending(makeSpeedResult(index: 2))
        XCTAssertEqual(history.entries.count, 2)
        XCTAssertEqual(history.entries.first?.measuredAt, testEpoch.addingTimeInterval(2))
        XCTAssertEqual(history.entries.last?.measuredAt, testEpoch.addingTimeInterval(1))
    }

    func testAppendingCapsAtThirtyAndDropsOldest() {
        XCTAssertEqual(SpeedTestHistory.maxEntries, 30)
        var history = SpeedTestHistory()
        let total = 35
        for index in 0..<total {
            history = history.appending(makeSpeedResult(index: index, download: Double(index)))
        }
        XCTAssertEqual(history.entries.count, 30)
        // Newest at the front, oldest survivors are index 5 onward.
        XCTAssertEqual(history.entries.first?.measuredAt, testEpoch.addingTimeInterval(Double(total - 1)))
        XCTAssertEqual(history.entries.last?.measuredAt, testEpoch.addingTimeInterval(Double(total - 30)))
        XCTAssertEqual(history.entries.first?.downloadMbps, Double(total - 1))
    }

    func testEmptyHistoryIsEmpty() {
        let history = SpeedTestHistory()
        XCTAssertTrue(history.isEmpty)
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testDefaultURLPointsAtApplicationSupport() {
        let url = SpeedTestHistory.defaultURL()
        XCTAssertEqual(url.lastPathComponent, "speedtest-history.json")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "AirScan")
    }
}

final class SpeedTestHistoryPersistenceTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        super.setUp()
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirScanSpeedTests-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        super.tearDown()
    }

    func testSaveAndLoadRoundTrip() {
        let first = makeSpeedResult(index: 0)
        let second = makeSpeedResult(index: 1, download: 123.4, upload: 12.3, loaded: nil)
        let history = SpeedTestHistory().appending(first).appending(second)

        history.save(to: url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let loaded = SpeedTestHistory.load(from: url)
        XCTAssertEqual(loaded, history)
        XCTAssertEqual(loaded.entries.count, 2)
        XCTAssertEqual(loaded.entries.first?.server, second.server)
        XCTAssertEqual(loaded.entries.first?.backendID, "cloudflare")
        XCTAssertNil(loaded.entries.first?.latencyLoadedMs)
        XCTAssertEqual(loaded.entries.last?.latencyLoadedMs, 24.6)
    }

    func testLoadFromMissingFileReturnsEmptyHistory() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirScanSpeedMissing-\(UUID().uuidString).json")
        XCTAssertTrue(SpeedTestHistory.load(from: missing).isEmpty)
    }

    func testLoadFromCorruptFileReturnsEmptyHistory() throws {
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(SpeedTestHistory.load(from: url).isEmpty)
    }
}

final class SpeedTestHistoryCSVTests: XCTestCase {
    func testEmptyHistoryCSVHasHeaderOnly() {
        let csv = SpeedTestHistory().csv()
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0], "measured_at,server,backend,download_mbps,upload_mbps,latency_idle_ms,latency_loaded_ms,jitter_ms,stability_percent")
        XCTAssertEqual(csv, "measured_at,server,backend,download_mbps,upload_mbps,latency_idle_ms,latency_loaded_ms,jitter_ms,stability_percent\r\n")
    }

    func testCSVHeaderAndRowCount() {
        var history = SpeedTestHistory()
        history = history.appending(makeSpeedResult(index: 1))
        history = history.appending(makeSpeedResult(index: 2))
        let lines = history.csv().components(separatedBy: "\r\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0], "measured_at,server,backend,download_mbps,upload_mbps,latency_idle_ms,latency_loaded_ms,jitter_ms,stability_percent")
        for line in lines {
            XCTAssertEqual(csvFields(line).count, SpeedTestHistory.csvHeader.count, "field count mismatch: \(line)")
        }
    }

    func testCSVRowValues() {
        let result = makeSpeedResult(index: 0)
        let fields = csvFields(SpeedTestHistory().appending(result).csv()
            .components(separatedBy: "\r\n").filter { !$0.isEmpty }[1])
        XCTAssertEqual(fields[0], "2023-11-14T22:13:20Z")
        XCTAssertEqual(fields[1], "Cloudflare · Frankfurt (FRA) · DE")
        XCTAssertEqual(fields[2], "cloudflare")
        XCTAssertEqual(fields[3], "486.2")
        XCTAssertEqual(fields[4], "38.7")
        XCTAssertEqual(fields[5], "11.8")
        XCTAssertEqual(fields[6], "24.6")
        XCTAssertEqual(fields[7], "1.4")
        XCTAssertEqual(fields[8], "94.0")
    }

    func testCSVMissingLoadedLatencyIsEmptyAndServerEscaped() {
        let server = SpeedTestServer(name: "Casa, Verde", location: "Berlin")
        let result = makeSpeedResult(loaded: nil, server: server)
        let fields = csvFields(SpeedTestHistory().appending(result).csv()
            .components(separatedBy: "\r\n").filter { !$0.isEmpty }[1])
        XCTAssertEqual(fields[1], "Casa, Verde · Berlin")
        XCTAssertEqual(fields[6], "")
    }
}
