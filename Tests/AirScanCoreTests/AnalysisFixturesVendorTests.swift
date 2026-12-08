import XCTest
@testable import AirScanCore

final class ChannelAnalysisTests: XCTestCase {
    func testWeightIsMonotonicAndBounded() {
        XCTAssertEqual(ChannelAnalysis.weight(rssi: -40), 1.0, accuracy: 0.0001)
        XCTAssertEqual(ChannelAnalysis.weight(rssi: -95), 0.0, accuracy: 0.0001)
        XCTAssertEqual(ChannelAnalysis.weight(rssi: -120), 0.0, accuracy: 0.0001)

        var previous = ChannelAnalysis.weight(rssi: 0)
        for rssi in stride(from: -10, through: -90, by: -5) {
            let w = ChannelAnalysis.weight(rssi: rssi)
            XCTAssertLessThanOrEqual(w, previous, "weight must not grow as signal weakens (\(rssi))")
            previous = w
        }
    }

    func testScoresCountWideNetworkOnEveryCoveredPrimary() {
        let net = makeNetwork(ssid: "Wide160", bssid: "AA:BB:CC:00:00:01", channel: 36, width: 160, band: .band5)
        let scores = ChannelAnalysis.scores(for: [net], band: .band5)

        XCTAssertEqual(scores.count, ChannelAnalysis.primariesInBand(.band5).count)
        // A 160 MHz block on primary 36 spans 5170–5330 MHz: 36/40/44/48/52/56/60/64.
        let expected = [36, 40, 44, 48, 52, 56, 60, 64]
        let covered = scores.filter { $0.networkCount > 0 }
        XCTAssertEqual(covered.map(\.channel), expected)
        for score in covered {
            XCTAssertEqual(score.networkCount, 1)
            XCTAssertGreaterThan(score.load, 0)
        }
        XCTAssertTrue(scores.filter { !expected.contains($0.channel) }
            .allSatisfy { $0.networkCount == 0 && $0.load == 0 })
    }

    func testScoresCountNarrow20MHzNetworkOnlyOnItsChannel() {
        let net = makeNetwork(ssid: "Narrow", bssid: "AA:BB:CC:00:00:02", channel: 100, width: 20, band: .band5)
        let scores = ChannelAnalysis.scores(for: [net], band: .band5)
        let covered = scores.filter { $0.networkCount > 0 }
        XCTAssertEqual(covered.map(\.channel), [100])
    }

    func testScoresIgnoreOtherBands() {
        let net = makeNetwork(ssid: "TwoFour", bssid: "AA:BB:CC:00:00:03", channel: 6, width: 20, band: .band24)
        XCTAssertTrue(ChannelAnalysis.scores(for: [net], band: .band5).allSatisfy { $0.networkCount == 0 })
        XCTAssertEqual(ChannelAnalysis.scores(for: [net], band: .band24)
            .first { $0.channel == 6 }?.networkCount, 1)
    }

    func testPercentIs100ForBusiestChannel() {
        let strong = makeNetwork(ssid: "Strong", bssid: "AA:BB:CC:00:00:04", rssi: -40, channel: 36, width: 20, band: .band5)
        let scores = ChannelAnalysis.scores(for: [strong], band: .band5)
        XCTAssertEqual(scores.first { $0.channel == 36 }?.percent, 100)
        XCTAssertEqual(scores.first { $0.channel == 165 }?.percent, 0)
    }

    func testScoresEmptyInputAreAllZero() {
        let scores = ChannelAnalysis.scores(for: [], band: .band24)
        XCTAssertEqual(scores.count, 13)
        XCTAssertTrue(scores.allSatisfy { $0.networkCount == 0 && $0.load == 0 && $0.percent == 0 })
    }

    func testRecommendationOn24GHzOnlyUsesOneSixEleven() {
        let networks = [
            makeNetwork(ssid: "A", bssid: "AA:00:00:00:00:01", rssi: -40, channel: 1, width: 20, band: .band24),
            makeNetwork(ssid: "B", bssid: "AA:00:00:00:00:02", rssi: -50, channel: 3, width: 20, band: .band24),
            makeNetwork(ssid: "C", bssid: "AA:00:00:00:00:03", rssi: -55, channel: 6, width: 20, band: .band24),
            makeNetwork(ssid: "D", bssid: "AA:00:00:00:00:04", rssi: -60, channel: 9, width: 20, band: .band24),
        ]
        let rec = ChannelAnalysis.recommendation(for: networks, band: .band24)
        XCTAssertNotNil(rec)
        XCTAssertTrue([1, 6, 11].contains(rec!.channel), "2.4 GHz recommendation must be 1/6/11, got \(rec!.channel)")
        XCTAssertEqual(ChannelAnalysis.recommendedChannel(for: networks, band: .band24), rec?.channel)
    }

    func testRecommendationPicksEmptiest24GHzPrimary() {
        let networks = [
            makeNetwork(ssid: "One", bssid: "AA:00:00:00:00:01", rssi: -40, channel: 1, width: 20, band: .band24),
            makeNetwork(ssid: "Six", bssid: "AA:00:00:00:00:02", rssi: -45, channel: 6, width: 20, band: .band24),
        ]
        XCTAssertEqual(ChannelAnalysis.recommendedChannel(for: networks, band: .band24), 11)
    }

    func testRecommendationPicksEmptiest5GHzChannel() {
        let networks = [
            makeNetwork(ssid: "Busy", bssid: "AA:00:00:00:00:05", rssi: -45, channel: 36, width: 80, band: .band5),
            makeNetwork(ssid: "Busy2", bssid: "AA:00:00:00:00:06", rssi: -50, channel: 100, width: 80, band: .band5),
        ]
        let rec = ChannelAnalysis.recommendation(for: networks, band: .band5)
        // An 80 MHz block on 36 covers 36/40/44/48 and the one on 100 covers
        // 100/104/108/112, so the lowest genuinely empty primary is 52.
        XCTAssertEqual(rec?.channel, 52)
        XCTAssertEqual(rec?.load, 0)
        XCTAssertEqual(rec?.networkCount, 0)
    }

    func testRecommendationOnEmptyBandIsLowestChannel() {
        XCTAssertEqual(ChannelAnalysis.recommendedChannel(for: [], band: .band5), 36)
        XCTAssertEqual(ChannelAnalysis.recommendedChannel(for: [], band: .band24), 1)
    }

    func testRecommendationIsNilForUnknownBand() {
        XCTAssertNil(ChannelAnalysis.recommendation(for: [makeNetwork()], band: .unknown))
    }

    func testCountsByBand() {
        let networks = [
            makeNetwork(bssid: "AA:00:00:00:00:01", channel: 36, band: .band5),
            makeNetwork(bssid: "AA:00:00:00:00:02", channel: 40, band: .band5),
            makeNetwork(bssid: "AA:00:00:00:00:03", channel: 37, band: .band6),
            makeNetwork(bssid: "AA:00:00:00:00:04", channel: 6, band: .band24),
            makeNetwork(bssid: "AA:00:00:00:00:05", channel: 11, band: .band24),
            makeNetwork(bssid: "AA:00:00:00:00:06", channel: 1, band: .band24),
        ]
        let counts = ChannelAnalysis.countsByBand(networks)
        XCTAssertEqual(counts[.band24], 3)
        XCTAssertEqual(counts[.band5], 2)
        XCTAssertEqual(counts[.band6], 1)
        XCTAssertNil(counts[.unknown])
        XCTAssertEqual(counts.values.reduce(0, +), networks.count)
    }

    func testBarsAreBandFilteredAndSortedByLowEdge() {
        let networks = [
            makeNetwork(ssid: "High", bssid: "AA:00:00:00:00:07", channel: 149, width: 80, band: .band5),
            makeNetwork(ssid: "Low", bssid: "AA:00:00:00:00:08", channel: 36, width: 80, band: .band5),
            makeNetwork(ssid: "Other", bssid: "AA:00:00:00:00:09", channel: 6, width: 20, band: .band24),
        ]
        let bars = ChannelAnalysis.bars(for: networks, band: .band5)
        XCTAssertEqual(bars.map(\.ssid), ["Low", "High"])
        XCTAssertEqual(bars[0].lowMHz, 5170)
        XCTAssertEqual(bars[0].highMHz, 5250)
        XCTAssertEqual(bars[0].band, .band5)
        XCTAssertEqual(bars[0].securityLabel, "WPA2 Personal")
    }

    func testFrequencyWindowCoversBand() throws {
        let band5 = try XCTUnwrap(ChannelAnalysis.frequencyWindow(for: .band5))
        XCTAssertTrue(band5.contains(5180))
        XCTAssertTrue(band5.contains(5825))
        XCTAssertNil(ChannelAnalysis.frequencyWindow(for: .unknown))
    }
}

final class FixturesTests: XCTestCase {
    func testFixturesAreNonEmpty() {
        XCTAssertFalse(Fixtures.networks.isEmpty)
        XCTAssertGreaterThanOrEqual(Fixtures.networks.count, 10)
    }

    func testEveryFixtureHasNonEmptyUniqueID() {
        let ids = Fixtures.networks.map(\.id)
        XCTAssertTrue(ids.allSatisfy { !$0.isEmpty }, "empty id in fixtures: \(ids.filter(\.isEmpty).count)")
        XCTAssertEqual(Set(ids).count, ids.count, "duplicate fixture ids")
    }

    func testEveryFixtureChannelIsSensibleForItsBand() {
        for net in Fixtures.networks {
            switch net.band {
            case .band24:
                XCTAssertTrue((1...14).contains(net.channel), "2.4 GHz channel \(net.channel) for \(net.ssid)")
            case .band5:
                XCTAssertTrue((32...177).contains(net.channel), "5 GHz channel \(net.channel) for \(net.ssid)")
            case .band6:
                XCTAssertTrue((1...233).contains(net.channel), "6 GHz channel \(net.channel) for \(net.ssid)")
            case .unknown:
                XCTFail("fixture \(net.ssid) has unknown band")
            }
            XCTAssertGreaterThan(net.frequencyMHz, 0, "no frequency for \(net.ssid)")
        }
    }

    func testFixturesAreDeterministicForAFixedDate() {
        let a = Fixtures.timestampedNetworks(at: testEpoch)
        let b = Fixtures.timestampedNetworks(at: testEpoch)
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertEqual(a.map(\.seenAt), b.map(\.seenAt))
    }

    func testDemoHistoryIsPopulated() {
        let history = Fixtures.demoHistory(now: testEpoch)
        XCTAssertFalse(history.isEmpty)
    }
}

final class VendorLookupTests: XCTestCase {
    func testKnownOUIResolvesToAVM() throws {
        let vendor = try XCTUnwrap(VendorLookup.vendor(for: "3C:3E:5F:1A:44:20"))
        XCTAssertTrue(vendor.contains("AVM"), "got \(vendor)")
    }

    func testUnknownOUIReturnsNil() {
        XCTAssertNil(VendorLookup.vendor(for: "02:00:00:00:00:01"))
        XCTAssertNil(VendorLookup.vendor(for: "AA:BB:CC:DD:EE:FF"))
    }

    func testOUIStripsSeparatorsAndUppercases() {
        XCTAssertEqual(VendorLookup.oui(for: "3c:5a:37:aa:bb:cc"), "3C5A37")
        XCTAssertEqual(VendorLookup.oui(for: "3C-5A-37-AA-BB-CC"), "3C5A37")
        XCTAssertEqual(VendorLookup.oui(for: "3c5a37aabbcc"), "3C5A37")
    }

    func testOUIRejectsTooShortInput() {
        XCTAssertNil(VendorLookup.oui(for: "3C:5A"))
        XCTAssertNil(VendorLookup.oui(for: ""))
    }

    func testVendorLookupIsCaseInsensitive() {
        XCTAssertEqual(VendorLookup.vendor(for: "3c:3e:5f:1a:44:20"),
                       VendorLookup.vendor(for: "3C:3E:5F:1A:44:20"))
    }

    func testNetworkVendorProperty() {
        XCTAssertEqual(makeNetwork(bssid: "3C:3E:5F:1A:44:20").vendor, "AVM (FRITZ!Box)")
        XCTAssertNil(makeNetwork(bssid: "02:00:00:00:00:01").vendor)
        XCTAssertNil(makeNetwork(bssid: nil).vendor)
    }
}
