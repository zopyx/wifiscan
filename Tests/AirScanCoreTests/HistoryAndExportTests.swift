import XCTest
@testable import AirScanCore

final class SignalHistoryRecordTests: XCTestCase {
    func testFirstRecordSetsFirstSeenAndLastSeen() {
        var history = SignalHistory()
        let net = makeNetwork(ssid: "Net", bssid: "AA:BB:CC:00:00:01", rssi: -61)
        history.record([net], at: testEpoch)

        let record = history.record(for: net.id)
        XCTAssertNotNil(record)
        XCTAssertEqual(record?.firstSeen, testEpoch)
        XCTAssertEqual(record?.lastSeen, testEpoch)
        XCTAssertEqual(record?.maxRSSI, -61)
        XCTAssertEqual(record?.minRSSI, -61)
        XCTAssertEqual(record?.samples.count, 1)
        XCTAssertEqual(record?.scans, 1)
        XCTAssertEqual(record?.ssid, "Net")
        XCTAssertEqual(record?.bssid, "AA:BB:CC:00:00:01")
        XCTAssertEqual(record?.band, .band5)
        XCTAssertEqual(record?.channel, 36)
    }

    func testSubsequentRecordsUpdateLastSeenAndKeepFirstSeen() {
        var history = SignalHistory()
        let net = makeNetwork(ssid: "Net", bssid: "AA:BB:CC:00:00:01", rssi: -70)
        history.record([net], at: testEpoch)
        let later = testEpoch.addingTimeInterval(120)
        history.record([net], at: later)

        let record = history.record(for: net.id)
        XCTAssertEqual(record?.firstSeen, testEpoch)
        XCTAssertEqual(record?.lastSeen, later)
        XCTAssertEqual(record?.samples.count, 2)
        XCTAssertEqual(record?.scans, 2)
    }

    func testMaxAndMinRSSITrackExtremes() {
        var history = SignalHistory()
        let base = makeNetwork(ssid: "Net", bssid: "AA:BB:CC:00:00:01", rssi: -70)
        let values = [-70, -55, -82, -60]
        var t = testEpoch
        for value in values {
            var net = base
            net.rssi = value
            history.record([net], at: t)
            t = t.addingTimeInterval(5)
        }
        let record = history.record(for: base.id)
        XCTAssertEqual(record?.maxRSSI, -55)
        XCTAssertEqual(record?.minRSSI, -82)
        XCTAssertEqual(record?.samples.map(\.rssi), values)
    }

    func testSamplesAreAppendedInOrder() {
        var history = SignalHistory()
        let net = makeNetwork(ssid: "Net", bssid: "AA:BB:CC:00:00:01")
        history.record([net], at: testEpoch)
        history.record([net], at: testEpoch.addingTimeInterval(10))
        let samples = history.samples(for: net.id)
        XCTAssertEqual(samples.count, 2)
        XCTAssertEqual(samples[0].rssi, -50)
        XCTAssertEqual(samples[1].rssi, -50)
        XCTAssertEqual(samples[0].noise, -90)
        XCTAssertLessThan(samples[0].time, samples[1].time)
    }

    func testHistoryCapsSamplesAtMaxAndKeepsNewest() {
        XCTAssertEqual(SignalHistory.maxSamples, 180)
        var history = SignalHistory()
        let base = makeNetwork(ssid: "Net", bssid: "AA:BB:CC:00:00:01", rssi: 0)
        let total = 200
        for index in 0..<total {
            var net = base
            net.rssi = -(index + 20) // -20 … -219, monotonically falling
            history.record([net], at: testEpoch.addingTimeInterval(Double(index)))
        }
        let samples = history.samples(for: base.id)
        XCTAssertEqual(samples.count, SignalHistory.maxSamples)
        // 200 recorded, kept the newest 180 → the oldest survivor is index 20.
        XCTAssertEqual(samples.first?.rssi, -40)
        XCTAssertEqual(samples.last?.rssi, -219)
        XCTAssertEqual(samples.first?.time, testEpoch.addingTimeInterval(Double(total - 180)))
    }

    func testNetworksWithNameUnavailableAreIgnored() {
        var history = SignalHistory()
        let redacted = makeNetwork(ssid: "", bssid: nil, fallbackIndex: 0)
        var redacted2 = makeNetwork(ssid: "", bssid: nil, fallbackIndex: 1)
        redacted2.rssi = -70
        XCTAssertTrue(redacted.nameUnavailable)
        XCTAssertTrue(redacted2.nameUnavailable)

        history.record([redacted, redacted2], at: testEpoch)
        XCTAssertTrue(history.isEmpty)
        XCTAssertNil(history.record(for: redacted.id))
    }

    func testHiddenButIdentifiedNetworkIsRecorded() {
        var history = SignalHistory()
        let net = makeNetwork(ssid: "", bssid: "AC:84:C6:0F:77:9B", channel: 13, band: .band24)
        history.record([net], at: testEpoch)
        XCTAssertEqual(history.record(for: net.id)?.ssid, "Hidden network")
    }

    func testRecordMergesByIDAcrossScans() {
        var history = SignalHistory()
        let a = makeNetwork(ssid: "Net", bssid: "AA:BB:CC:00:00:01", channel: 36)
        var b = a
        b.channel = 40
        b.rssi = -44
        history.record([a], at: testEpoch)
        history.record([b], at: testEpoch.addingTimeInterval(30))
        XCTAssertEqual(history.records.count, 1)
        XCTAssertEqual(history.record(for: a.id)?.channel, 40)
        XCTAssertEqual(history.record(for: a.id)?.scans, 2)
    }

    func testAverageRSSI() {
        var history = SignalHistory()
        let net = makeNetwork(ssid: "Net", bssid: "AA:BB:CC:00:00:01")
        for rssi in [-60, -70, -80] {
            var n = net
            n.rssi = rssi
            history.record([n], at: testEpoch)
        }
        XCTAssertEqual(history.record(for: net.id)?.averageRSSI, -70)
    }
}

final class SignalHistoryPersistenceTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        super.setUp()
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirScanTests-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        super.tearDown()
    }

    func testSaveAndLoadRoundTrip() {
        var history = SignalHistory()
        let a = makeNetwork(ssid: "Alpha", bssid: "AA:BB:CC:00:00:01", rssi: -61)
        let b = makeNetwork(ssid: "Bravo", bssid: "AA:BB:CC:00:00:02", rssi: -72, channel: 11, width: 20, band: .band24)
        history.record([a, b], at: testEpoch)
        history.record([a], at: testEpoch.addingTimeInterval(60))

        history.save(to: url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let loaded = SignalHistory.load(from: url)
        XCTAssertEqual(loaded.records.count, 2)
        XCTAssertEqual(loaded.samples(for: a.id).count, 2)
        XCTAssertEqual(loaded.record(for: a.id)?.samples.first?.rssi, -61)
        XCTAssertEqual(loaded.record(for: a.id)?.firstSeen, testEpoch)
        XCTAssertEqual(loaded.record(for: a.id)?.lastSeen, testEpoch.addingTimeInterval(60))
        XCTAssertEqual(loaded.record(for: b.id)?.band, .band24)
        XCTAssertEqual(loaded.record(for: b.id)?.channel, 11)
    }

    func testSavedFileUsesISO8601Dates() throws {
        var history = SignalHistory()
        let net = makeNetwork(ssid: "Alpha", bssid: "AA:BB:CC:00:00:01")
        history.record([net], at: testEpoch)
        history.save(to: url)

        let json = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(json.contains("\"firstSeen\""))
        // ISO8601 renders 1_700_000_000 as 2023-11-14T22:13:20Z.
        XCTAssertTrue(json.contains("2023-11-14T22:13:20Z"), "expected ISO8601 date, got: \(json)")
    }

    func testLoadFromMissingFileReturnsEmptyHistory() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirScanMissing-\(UUID().uuidString).json")
        let loaded = SignalHistory.load(from: missing)
        XCTAssertTrue(loaded.isEmpty)
    }

    func testLoadFromCorruptFileReturnsEmptyHistory() throws {
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(SignalHistory.load(from: url).isEmpty)
    }
}

final class CSVExporterTests: XCTestCase {
    func testEscapeLeavesPlainValuesAlone() {
        XCTAssertEqual(CSVExporter.escape("plain"), "plain")
        XCTAssertEqual(CSVExporter.escape(""), "")
        XCTAssertEqual(CSVExporter.escape("with space"), "with space")
    }

    func testEscapeQuotesCommaQuoteAndNewline() {
        XCTAssertEqual(CSVExporter.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(CSVExporter.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSVExporter.escape("line1\nline2"), "\"line1\nline2\"")
        XCTAssertEqual(CSVExporter.escape("line1\rline2"), "\"line1\rline2\"")
    }

    /// KNOWN LIBRARY LIMITATION (see report): `escape` looks for "\n" and "\r" as
    /// `Character`s, but a CRLF pair is a single grapheme, so a value containing
    /// "\r\n" slips through unquoted and would break the row.
    func testEscapeDoesNotQuoteCRLFKnownLimitation() {
        XCTAssertEqual(CSVExporter.escape("line1\r\nline2"), "line1\r\nline2")
    }

    func testHeaderMatchesFieldCountOfEveryRow() {
        let networks = [
            makeNetwork(ssid: "Comma, Network", bssid: "AA:BB:CC:00:00:01", rssi: -61),
            makeNetwork(ssid: "", bssid: "AC:84:C6:0F:77:9B", channel: 13, width: 20, band: .band24),
            makeNetwork(ssid: "Quote \"Net\"", bssid: "AA:BB:CC:00:00:03", channel: 37, width: 160, band: .band6),
        ]
        let csv = CSVExporter.string(for: networks)
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.count, networks.count + 1)

        let headerFields = csvFields(lines[0])
        XCTAssertEqual(headerFields.count, CSVExporter.header.count)
        XCTAssertEqual(headerFields, CSVExporter.header)

        for line in lines.dropFirst() {
            XCTAssertEqual(csvFields(line).count, CSVExporter.header.count,
                           "row field count mismatch: \(line)")
        }
    }

    func testSSIDWithCommaIsQuoted() {
        let net = makeNetwork(ssid: "Casa, Verde", bssid: "AA:BB:CC:00:00:01")
        let csv = CSVExporter.string(for: [net])
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[1].hasPrefix("\"Casa, Verde\","), "got: \(lines[1])")
        XCTAssertEqual(csvFields(lines[1]).first, "Casa, Verde")
    }

    func testLineEndingsAreCRLF() {
        let csv = CSVExporter.string(for: [makeNetwork()])
        XCTAssertTrue(csv.hasSuffix("\r\n"))
        XCTAssertEqual(csv.components(separatedBy: "\r\n").count, 3) // header, row, trailing empty
        // No bare LF: every "\n" is preceded by "\r".
        for (index, ch) in Array(csv).enumerated() where ch == "\n" {
            XCTAssertGreaterThan(index, 0)
            XCTAssertEqual(Array(csv)[index - 1], "\r")
        }
    }

    func testRowContentsForKnownNetwork() {
        let net = makeNetwork(ssid: "FRITZ!Box 7590 QW", bssid: "3C:3E:5F:1A:44:20", rssi: -52, noise: -92, channel: 37, width: 160, band: .band6, security: WiFiSecurity(group: .wpa3, label: "WPA3 Personal"), phy: "be")
        let csv = CSVExporter.string(for: [net])
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        let fields = csvFields(lines[1])
        XCTAssertEqual(fields[0], "FRITZ!Box 7590 QW")
        XCTAssertEqual(fields[1], "3C:3E:5F:1A:44:20")
        XCTAssertEqual(fields[2], "AVM (FRITZ!Box)")
        XCTAssertEqual(fields[3], "-52")
        XCTAssertEqual(fields[4], "96")
        XCTAssertEqual(fields[5], "-92")
        XCTAssertEqual(fields[6], "40")
        XCTAssertEqual(fields[7], "6 GHz")
        XCTAssertEqual(fields[8], "37")
        XCTAssertEqual(fields[9], "6135")
        XCTAssertEqual(fields[10], "160")
        XCTAssertEqual(fields[11], "WPA3 Personal")
        XCTAssertEqual(fields[12], "802.11be")
        XCTAssertEqual(fields[13], "no")
        XCTAssertEqual(fields[14], "DE")
    }

    func testUnknownNoiseLeavesNoiseAndSNREmpty() {
        let net = makeNetwork(ssid: "NoNoise", bssid: "AA:BB:CC:00:00:01", noise: 0)
        let csv = CSVExporter.string(for: [net])
        let fields = csvFields(csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }[1])
        XCTAssertEqual(fields[5], "")
        XCTAssertEqual(fields[6], "")
    }

    func testHiddenColumnAndDisplayName() {
        let net = makeNetwork(ssid: "", bssid: "AC:84:C6:0F:77:9B", channel: 13, width: 20, band: .band24)
        let fields = csvFields(CSVExporter.string(for: [net]).components(separatedBy: "\r\n").filter { !$0.isEmpty }[1])
        XCTAssertEqual(fields[0], "Hidden network")
        XCTAssertEqual(fields[13], "yes")
    }

    func testUsesHistoryTimestampsWhenAvailable() {
        var history = SignalHistory()
        let net = makeNetwork(ssid: "Net", bssid: "AA:BB:CC:00:00:01")
        history.record([net], at: testEpoch)
        history.record([net], at: testEpoch.addingTimeInterval(90))
        let fields = csvFields(CSVExporter.string(for: [net], history: history)
            .components(separatedBy: "\r\n").filter { !$0.isEmpty }[1])
        XCTAssertEqual(fields[15], "2023-11-14T22:13:20Z")
        XCTAssertEqual(fields[16], "2023-11-14T22:14:50Z")
    }

    func testDefaultFilenameShape() {
        let name = CSVExporter.defaultFilename(for: testEpoch)
        XCTAssertTrue(name.hasPrefix("AirScan-"))
        XCTAssertTrue(name.hasSuffix(".csv"))
        XCTAssertEqual(name.count, "AirScan-2023-11-14-2213.csv".count)
    }
}
