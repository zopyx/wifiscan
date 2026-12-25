import XCTest
@testable import AirScanCore

final class ScanFilterNameTests: XCTestCase {
    func testNameMatchIsCaseInsensitive() {
        var filter = ScanFilter()
        filter.query = "fritz"
        XCTAssertTrue(filter.matches(makeNetwork(ssid: "FRITZ!Box 7590 QW")))
        XCTAssertFalse(filter.matches(makeNetwork(ssid: "Vodafone-4F2C")))
    }

    func testNameMatchIsDiacriticInsensitive() {
        var filter = ScanFilter()
        filter.query = "cafe"
        XCTAssertTrue(filter.matches(makeNetwork(ssid: "Café Wireless")))

        filter.query = "CAFÉ"
        XCTAssertTrue(filter.matches(makeNetwork(ssid: "cafe wireless")))
    }

    func testQueryMatchesBSSID() {
        var filter = ScanFilter()
        filter.query = "3c:3e:5f"
        XCTAssertTrue(filter.matches(makeNetwork(bssid: "3C:3E:5F:1A:44:20")))
        XCTAssertFalse(filter.matches(makeNetwork(bssid: "AA:BB:CC:DD:EE:01")))
    }

    func testQueryMatchesSecurityLabel() {
        var filter = ScanFilter()
        filter.query = "enterprise"
        XCTAssertTrue(filter.matches(makeNetwork(security: WiFiSecurity(group: .enterprise, label: "WPA2 Enterprise"))))
        XCTAssertFalse(filter.matches(makeNetwork(security: WiFiSecurity(group: .wpa2, label: "WPA2 Personal"))))
    }

    func testEmptyQueryMatchesEverythingElsePassingOtherFilters() {
        let filter = ScanFilter()
        XCTAssertTrue(filter.matches(makeNetwork()))
        XCTAssertFalse(filter.isActive)
        XCTAssertEqual(filter.activeCount, 0)
    }

    func testWhitespaceOnlyQueryIsIgnored() {
        var filter = ScanFilter()
        filter.query = "   "
        XCTAssertTrue(filter.matches(makeNetwork(ssid: "Anything")))
        XCTAssertFalse(filter.isActive)
    }
}

final class ScanFilterAttributeTests: XCTestCase {
    private let band24 = makeNetwork(ssid: "TwoFour", bssid: "AA:00:00:00:00:01", channel: 6, width: 20, band: .band24)
    private let band5 = makeNetwork(ssid: "Five", bssid: "AA:00:00:00:00:02", channel: 36, width: 80, band: .band5)
    private let band6 = makeNetwork(ssid: "Six", bssid: "AA:00:00:00:00:03", channel: 37, width: 160, band: .band6)

    func testBandFilter() {
        var filter = ScanFilter()
        filter.bands = [.band5]
        XCTAssertTrue(filter.matches(band5))
        XCTAssertFalse(filter.matches(band24))
        XCTAssertFalse(filter.matches(band6))

        filter.bands = [.band24, .band6]
        XCTAssertTrue(filter.matches(band24))
        XCTAssertTrue(filter.matches(band6))
        XCTAssertFalse(filter.matches(band5))
        XCTAssertEqual(filter.activeCount, 1)
    }

    func testSecurityGroupFilter() {
        var filter = ScanFilter()
        filter.securityGroups = [.wpa3]
        XCTAssertTrue(filter.matches(makeNetwork(security: WiFiSecurity(group: .wpa3, label: "WPA3 Personal"))))
        XCTAssertFalse(filter.matches(makeNetwork(security: WiFiSecurity(group: .wpa2, label: "WPA2 Personal"))))

        filter.securityGroups = [.open, .wep]
        XCTAssertTrue(filter.matches(makeNetwork(security: .openNetwork)))
        XCTAssertTrue(filter.matches(makeNetwork(security: WiFiSecurity(group: .wep, label: "WEP"))))
        XCTAssertFalse(filter.matches(makeNetwork(security: WiFiSecurity(group: .wpa3, label: "WPA3 Personal"))))
    }

    func testMinRSSI() {
        var filter = ScanFilter()
        filter.minRSSI = -60
        XCTAssertTrue(filter.matches(makeNetwork(rssi: -60)))
        XCTAssertTrue(filter.matches(makeNetwork(rssi: -40)))
        XCTAssertFalse(filter.matches(makeNetwork(rssi: -61)))
        XCTAssertTrue(filter.isActive)
    }

    func testSecureOnlyExcludesOpenAndOWE() {
        var filter = ScanFilter()
        filter.secureOnly = true
        XCTAssertTrue(filter.matches(makeNetwork(security: WiFiSecurity(group: .wpa2, label: "WPA2 Personal"))))
        XCTAssertFalse(filter.matches(makeNetwork(security: .openNetwork)))
        XCTAssertFalse(filter.matches(makeNetwork(security: WiFiSecurity(group: .owe, label: "OWE"))))
    }

    func testHiddenNetworksAreExcludedByDefault() {
        var filter = ScanFilter()
        XCTAssertFalse(
            filter.matches(makeNetwork(ssid: "", bssid: "AC:84:C6:0F:77:9B")),
            "hidden access points stay out until the user opts in"
        )
        XCTAssertTrue(filter.matches(makeNetwork(ssid: "Visible")))
        XCTAssertFalse(filter.isActive, "the default must not read as an active filter")
        XCTAssertEqual(filter.activeCount, 0)

        filter.showHidden = true
        XCTAssertTrue(filter.matches(makeNetwork(ssid: "", bssid: "AC:84:C6:0F:77:9B")))
        XCTAssertTrue(filter.matches(makeNetwork(ssid: "Visible")))
        XCTAssertEqual(filter.activeCount, 1)
    }

    func testResetKeepsSortButClearsFilters() {
        var filter = ScanFilter()
        filter.query = "x"
        filter.bands = [.band5]
        filter.minRSSI = -70
        filter.secureOnly = true
        filter.sortKey = .name
        filter.sortAscending = true
        XCTAssertEqual(filter.activeCount, 4)

        filter.reset()
        XCTAssertEqual(filter.activeCount, 0)
        XCTAssertFalse(filter.isActive)
        XCTAssertEqual(filter.sortKey, .name)
        XCTAssertTrue(filter.sortAscending)
    }
}

final class ScanFilterChannelQueryTests: XCTestCase {
    /// 80 MHz network whose primary channel is 36.
    private var wide80On36: WiFiNetwork {
        makeNetwork(ssid: "Wide", bssid: "AA:BB:CC:00:00:01", channel: 36, width: 80, band: .band5)
    }

    func testPlainChannelNumberMatchesOwnChannel() {
        var filter = ScanFilter()
        filter.channelQuery = "36"
        XCTAssertTrue(filter.matches(wide80On36))
    }

    func testPlainChannelNumberMatchesChannelsInsideWideBlock() {
        for query in ["40", "44"] {
            var filter = ScanFilter()
            filter.channelQuery = query
            XCTAssertTrue(filter.matches(wide80On36), "channel \(query) should fall inside the 80 MHz block on 36")
        }
    }

    /// An 80 MHz block on primary channel 36 spans 5170–5250 MHz, so every
    /// channel in the group (36/40/44/48) must match its number.
    func testPlainChannelNumberMatchesLastChannelOfWideBlock() {
        var filter = ScanFilter()
        filter.channelQuery = "48"
        XCTAssertTrue(filter.matches(wide80On36), "ch 48 (5240 MHz) is inside the 5170–5250 block")
    }

    func testWideBlockGeometryIsCentredOnTheGroup() {
        let block = ChannelMath.block(center: 36, width: 80, band: .band5)
        XCTAssertEqual(block.low, 5170, accuracy: 0.001)
        XCTAssertEqual(block.high, 5250, accuracy: 0.001)

        let wide160 = ChannelMath.block(center: 36, width: 160, band: .band5)
        XCTAssertEqual(wide160.low, 5170, accuracy: 0.001)
        XCTAssertEqual(wide160.high, 5330, accuracy: 0.001)

        let sixGHz = ChannelMath.block(center: 37, width: 160, band: .band6)
        XCTAssertEqual(sixGHz.low, 6105, accuracy: 0.001)
        XCTAssertEqual(sixGHz.high, 6265, accuracy: 0.001)
    }

    func testChannelNumberDoesNotMatchAnotherBandChannel() {
        var filter = ScanFilter()
        filter.channelQuery = "6"
        XCTAssertFalse(filter.matches(wide80On36))
        XCTAssertTrue(filter.matches(makeNetwork(channel: 6, width: 20, band: .band24)))
    }

    func testBandSyntax5GHz() {
        var filter = ScanFilter()
        filter.channelQuery = "5GHz"
        XCTAssertTrue(filter.matches(makeNetwork(channel: 100, band: .band5)))
        XCTAssertFalse(filter.matches(makeNetwork(channel: 6, band: .band24)))
        XCTAssertFalse(filter.matches(makeNetwork(channel: 37, band: .band6)))
    }

    func testBandSyntax6E() {
        var filter = ScanFilter()
        filter.channelQuery = "6e"
        XCTAssertTrue(filter.matches(makeNetwork(channel: 37, width: 160, band: .band6)))
        XCTAssertFalse(filter.matches(makeNetwork(channel: 36, band: .band5)))
    }

    func testBandSyntax24GHz() {
        var filter = ScanFilter()
        filter.channelQuery = "2.4GHz"
        XCTAssertTrue(filter.matches(makeNetwork(channel: 1, width: 20, band: .band24)))
        XCTAssertFalse(filter.matches(makeNetwork(channel: 1, width: 20, band: .band5)))
    }

    /// A bare decimal band query is accepted: "2.4" means the 2.4 GHz band.
    func testBareDecimalBandQueryMatchesBand() {
        var filter = ScanFilter()
        filter.channelQuery = "2.4"
        XCTAssertTrue(filter.matches(makeNetwork(channel: 1, width: 20, band: .band24)))
        XCTAssertFalse(filter.matches(makeNetwork(channel: 36, width: 80, band: .band5)))

        filter.channelQuery = "6.0"
        XCTAssertTrue(filter.matches(makeNetwork(channel: 37, width: 160, band: .band6)))
    }

    func testRawMHzValueMatchesBlock() {
        var filter = ScanFilter()
        filter.channelQuery = "5180"
        XCTAssertTrue(filter.matches(wide80On36))
        XCTAssertFalse(filter.matches(makeNetwork(channel: 100, width: 80, band: .band5)))

        filter.channelQuery = "2437"
        XCTAssertTrue(filter.matches(makeNetwork(channel: 6, width: 20, band: .band24)))
        XCTAssertFalse(filter.matches(makeNetwork(channel: 1, width: 20, band: .band24)))
    }

    func testGarbageChannelQueryMatchesNothing() {
        var filter = ScanFilter()
        filter.channelQuery = "abc"
        XCTAssertFalse(filter.matches(makeNetwork()))
    }
}

final class ScanFilterSortingTests: XCTestCase {
    private var networks: [WiFiNetwork] {
        [
            makeNetwork(ssid: "Bravo", bssid: "AA:00:00:00:00:02", rssi: -70, channel: 36, band: .band5),
            makeNetwork(ssid: "alpha", bssid: "AA:00:00:00:00:01", rssi: -40, channel: 40, band: .band5),
            makeNetwork(ssid: "Charlie", bssid: "AA:00:00:00:00:03", rssi: -55, channel: 44, band: .band5),
        ]
    }

    func testDefaultSortIsSignalDescending() {
        let filter = ScanFilter()
        let sorted = filter.apply(to: networks)
        XCTAssertEqual(sorted.map(\.ssid), ["alpha", "Charlie", "Bravo"])
        XCTAssertEqual(sorted.map(\.rssi), [-40, -55, -70])
    }

    func testNameSortIsAscending() {
        var filter = ScanFilter()
        filter.sortKey = .name
        let sorted = filter.apply(to: networks)
        XCTAssertEqual(sorted.map(\.ssid), ["alpha", "Bravo", "Charlie"])
    }

    func testTogglingAscendingReversesOrder() {
        var filter = ScanFilter()
        filter.sortKey = .name
        filter.sortAscending = true
        XCTAssertEqual(filter.apply(to: networks).map(\.ssid), ["Charlie", "Bravo", "alpha"])

        filter.sortKey = .signal
        filter.sortAscending = true
        XCTAssertEqual(filter.apply(to: networks).map(\.ssid), ["Bravo", "Charlie", "alpha"])
    }

    func testChannelSortGroupsByBandThenChannel() {
        var filter = ScanFilter()
        filter.sortKey = .channel
        let mixed = [
            makeNetwork(ssid: "Six", bssid: "AA:00:00:00:00:09", channel: 37, band: .band6),
            makeNetwork(ssid: "Five100", bssid: "AA:00:00:00:00:08", channel: 100, band: .band5),
            makeNetwork(ssid: "TwoSix", bssid: "AA:00:00:00:00:07", channel: 6, band: .band24),
            makeNetwork(ssid: "Five36", bssid: "AA:00:00:00:00:06", channel: 36, band: .band5),
        ]
        XCTAssertEqual(filter.apply(to: mixed).map(\.ssid), ["TwoSix", "Five36", "Five100", "Six"])
    }

    func testFiltersAndSortCompose() {
        var filter = ScanFilter()
        filter.minRSSI = -60
        filter.sortKey = .name
        XCTAssertEqual(filter.apply(to: networks).map(\.ssid), ["alpha", "Charlie"])
    }
}

final class WithheldNameFilterTests: XCTestCase {

    func testWithheldNamesStayVisibleWhileTrueHiddenNetworksAreFiltered() {
        // macOS withholds SSID *and* BSSID without Location permission.
        let withheld = WiFiNetwork(ssid: "", bssid: nil, rssi: -62, noise: -95, channel: 36,
                                   widthMHz: 80, band: .band5,
                                   security: WiFiSecurity(group: .wpa3, label: "WPA3"), phy: "ax")
        // A hidden AP still broadcasts its BSSID — that one is intentionally hidden.
        let hidden = WiFiNetwork(ssid: "", bssid: "AA:BB:CC:DD:EE:01", rssi: -70, noise: -95, channel: 6,
                                 widthMHz: 20, band: .band24,
                                 security: WiFiSecurity(group: .wpa2, label: "WPA2"), phy: "n")
        var filter = ScanFilter()
        filter.query = ""

        XCTAssertTrue(filter.matches(withheld), "radio data must be usable with Location declined")
        XCTAssertFalse(filter.matches(hidden), "intentionally hidden APs stay behind the Hidden chip")

        filter.showHidden = true
        XCTAssertTrue(filter.matches(hidden))
        XCTAssertEqual(withheld.displayName, "Name unavailable")
        XCTAssertEqual(hidden.displayName, "Hidden network")
    }
}
