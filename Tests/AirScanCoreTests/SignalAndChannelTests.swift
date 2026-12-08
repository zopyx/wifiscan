import XCTest
@testable import AirScanCore

// MARK: - SignalScale

final class SignalScaleTests: XCTestCase {
    func testBarsAtThresholds() {
        XCTAssertEqual(SignalScale.bars(for: -40), 4)
        XCTAssertEqual(SignalScale.bars(for: -56), 3)
        XCTAssertEqual(SignalScale.bars(for: -65), 2)
        XCTAssertEqual(SignalScale.bars(for: -75), 1)
        XCTAssertEqual(SignalScale.bars(for: -90), 0)
    }

    func testBarsAtIntervalBoundaries() {
        XCTAssertEqual(SignalScale.bars(for: 0), 4)
        XCTAssertEqual(SignalScale.bars(for: -54), 4)
        XCTAssertEqual(SignalScale.bars(for: -55), 3)
        XCTAssertEqual(SignalScale.bars(for: -62), 3)
        XCTAssertEqual(SignalScale.bars(for: -63), 2)
        XCTAssertEqual(SignalScale.bars(for: -70), 2)
        XCTAssertEqual(SignalScale.bars(for: -71), 1)
        XCTAssertEqual(SignalScale.bars(for: -80), 1)
        XCTAssertEqual(SignalScale.bars(for: -81), 0)
        XCTAssertEqual(SignalScale.bars(for: -120), 0)
    }

    func testQualityClamps() {
        XCTAssertEqual(SignalScale.quality(for: 0), 100)
        XCTAssertEqual(SignalScale.quality(for: 10), 100, "positive dBm must clamp to 100")
        XCTAssertEqual(SignalScale.quality(for: -100), 0)
        XCTAssertEqual(SignalScale.quality(for: -120), 0)
        XCTAssertEqual(SignalScale.quality(for: -50), 100)
        XCTAssertEqual(SignalScale.quality(for: -75), 50)
    }

    func testQualityStaysInRange() {
        for rssi in stride(from: -140, through: 40, by: 1) {
            let q = SignalScale.quality(for: rssi)
            XCTAssertTrue((0...100).contains(q), "quality out of range for \(rssi): \(q)")
        }
    }

    func testLabels() {
        XCTAssertEqual(SignalScale.label(for: -40), "Excellent")
        XCTAssertEqual(SignalScale.label(for: -56), "Good")
        XCTAssertEqual(SignalScale.label(for: -65), "Fair")
        XCTAssertEqual(SignalScale.label(for: -75), "Weak")
        XCTAssertEqual(SignalScale.label(for: -90), "Very weak")
    }

    func testNetworkConvenienceAccessorsUseTheSameCurve() {
        let net = makeNetwork(rssi: -65, noise: -92)
        XCTAssertEqual(net.signalBars, 2)
        XCTAssertEqual(net.signalQuality, 70)
        XCTAssertEqual(net.signalLabel, "Fair")
        XCTAssertEqual(net.snr, 27)
    }

    func testSNRIsNilWhenNoiseIsUnknown() {
        XCTAssertNil(makeNetwork(rssi: -60, noise: 0).snr)
        XCTAssertNil(makeNetwork(rssi: 5, noise: -90).snr)
        XCTAssertEqual(makeNetwork(rssi: 0, noise: -90).snr, 90)
    }
}

// MARK: - ChannelMath

final class ChannelMathTests: XCTestCase {
    func testFrequency24GHz() {
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 1, band: .band24), 2412)
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 6, band: .band24), 2437)
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 13, band: .band24), 2472)
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 14, band: .band24), 2484)
    }

    func testFrequency5GHz() {
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 36, band: .band5), 5180)
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 149, band: .band5), 5745)
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 165, band: .band5), 5825)
    }

    func testFrequency6GHz() {
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 1, band: .band6), 5955)
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 37, band: .band6), 6135)
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 233, band: .band6), 7115)
    }

    func testUnknownBandHasNoFrequency() {
        XCTAssertEqual(ChannelMath.frequencyMHz(channel: 36, band: .unknown), 0)
    }

    func testSpanNeverBelow20MHz() {
        XCTAssertEqual(ChannelMath.spanMHz(width: 20), 20)
        XCTAssertEqual(ChannelMath.spanMHz(width: 10), 20)
        XCTAssertEqual(ChannelMath.spanMHz(width: 40), 40)
        XCTAssertEqual(ChannelMath.spanMHz(width: 80), 80)
        XCTAssertEqual(ChannelMath.spanMHz(width: 160), 160)
    }

    func testBlockHalfWidthPerWidth() {
        // A wide channel is reported by its *primary* channel, so the block centre
        // shifts with the width: ch 36 is the middle of a 20 MHz channel but the
        // first channel of the 40/80/160 MHz groups around it.
        let centres: [Int: Double] = [20: 5180, 40: 5190, 80: 5210, 160: 5250]
        for (width, centre) in centres {
            let block = ChannelMath.block(center: 36, width: width, band: .band5)
            XCTAssertEqual(block.high - block.low, Double(width), "span for \(width) MHz")
            XCTAssertEqual((block.low + block.high) / 2, centre, accuracy: 0.0001,
                           "centre for \(width) MHz on ch 36")
        }
    }

    func testBlockOfUnknownBandIsEmpty() {
        let block = ChannelMath.block(center: 36, width: 80, band: .unknown)
        XCTAssertEqual(block.low, 0)
        XCTAssertEqual(block.high, 0)
    }

    func testOverlappingWideBlocksSameBand() {
        let a = (channel: 36, width: 80, band: WiFiBand.band5)
        let b = (channel: 40, width: 80, band: WiFiBand.band5)
        XCTAssertTrue(ChannelMath.overlaps(a: a, b: b))
    }

    func testOverlapAcrossBandsIsFalse() {
        let five = (channel: 36, width: 80, band: WiFiBand.band5)   // 5170…5250
        let six = (channel: 36, width: 80, band: WiFiBand.band6)    // 6105…6185
        XCTAssertFalse(ChannelMath.overlaps(a: five, b: six))
        XCTAssertFalse(ChannelMath.overlaps(a: six, b: five))
    }

    func testAdjacentNarrowChannelsDoNotOverlap() {
        let ch1 = (channel: 1, width: 20, band: WiFiBand.band24)
        let ch11 = (channel: 11, width: 20, band: WiFiBand.band24)
        XCTAssertFalse(ChannelMath.overlaps(a: ch1, b: ch11))
        let ch2 = (channel: 2, width: 20, band: WiFiBand.band24)
        XCTAssertTrue(ChannelMath.overlaps(a: ch1, b: ch2))
    }

    func testNetworkFrequencyMatchesChannelMath() {
        let net = makeNetwork(channel: 37, width: 160, band: .band6)
        XCTAssertEqual(net.frequencyMHz, 6135)
        XCTAssertEqual(net.frequencyLabel, "6135 MHz")
    }
}

// MARK: - Identity

final class WiFiNetworkIdentityTests: XCTestCase {
    func testSameSSIDDifferentBSSIDGivesDifferentIDs() {
        let a = makeNetwork(ssid: "FRITZ!Box 7590 QW", bssid: "3C:3E:5F:1A:44:1E", channel: 120, band: .band5)
        let b = makeNetwork(ssid: "FRITZ!Box 7590 QW", bssid: "3C:3E:5F:1A:44:1C", channel: 6, band: .band24)
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertEqual(Set([a.id, b.id]).count, 2)
    }

    func testBSSIDIsNormalisedToUppercaseForIdentity() {
        let lower = makeNetwork(bssid: "aa:bb:cc:dd:ee:01")
        let upper = makeNetwork(bssid: "AA:BB:CC:DD:EE:01")
        XCTAssertEqual(lower.id, upper.id)
        XCTAssertEqual(lower.id, "AA:BB:CC:DD:EE:01")
    }

    func testEmptyBSSIDFallsBackToSSID() {
        let net = makeNetwork(ssid: "Guest", bssid: "", channel: 6, band: .band24)
        XCTAssertNotEqual(net.id, "")
        XCTAssertTrue(net.id.hasPrefix("Guest"))
    }

    /// Regression: a nil/empty id makes every ForEach row reuse the first view.
    func testUnnamedNetworkStillGetsUniqueIDPerFallbackIndex() {
        let first = makeNetwork(ssid: "", bssid: nil, fallbackIndex: 0)
        let second = makeNetwork(ssid: "", bssid: nil, fallbackIndex: 1)
        XCTAssertFalse(first.id.isEmpty)
        XCTAssertFalse(second.id.isEmpty)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertTrue(first.nameUnavailable)
    }

    func testHiddenButIdentifiedNetworkIsNotNameUnavailable() {
        let net = makeNetwork(ssid: "", bssid: "AC:84:C6:0F:77:9B", channel: 13, band: .band24)
        XCTAssertTrue(net.isHidden)
        XCTAssertFalse(net.nameUnavailable)
        XCTAssertEqual(net.displayName, "Hidden network")
        XCTAssertEqual(net.id, "AC:84:C6:0F:77:9B")
    }

    func testDisplayNameIsSSIDWhenPresent() {
        XCTAssertEqual(makeNetwork(ssid: "eduroam").displayName, "eduroam")
    }
}
