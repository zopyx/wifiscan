import XCTest
@testable import AirScanCore

final class AppPreferencesTests: XCTestCase {

    func testTextSizesScaleMonotonicallyAndDefaultIsLargerThanBefore() {
        let scales = TextSizeSetting.allCases.map(\.scale)
        XCTAssertEqual(scales, scales.sorted(), "each step must be at least as large as the one before")
        XCTAssertEqual(Set(scales).count, scales.count, "no two choices may look the same")
        XCTAssertEqual(TextSizeSetting.standard.scale, 1.0)
        XCTAssertGreaterThan(TextSizeSetting.default.scale, 1.0, "the default must fix the too-small type")
        XCTAssertEqual(TextSizeSetting.default, .large)
        XCTAssertLessThanOrEqual(scales.last!, 2.0, "a scale beyond 2× would break every fixed-width layout")
    }

    func testSignalDisplayMapsRSSIOrQuality() {
        XCTAssertEqual(SignalDisplay.allCases.map(\.title), ["dBm", "%"])
        XCTAssertEqual(SignalDisplay.dBm.value(for: -52), -52)
        XCTAssertEqual(SignalDisplay.percent.value(for: -52), SignalScale.quality(for: -52))
        XCTAssertEqual(SignalDisplay.percent.value(for: -40), 100)
        XCTAssertEqual(SignalDisplay.percent.value(for: -95), 10)
    }

    func testAppearanceChoicesRoundTripThroughTheirRawValues() {
        for choice in AppAppearance.allCases {
            XCTAssertEqual(AppAppearance(rawValue: choice.rawValue), choice)
            XCTAssertFalse(choice.title.isEmpty)
        }
        XCTAssertEqual(AppAppearance.allCases.map(\.title), ["System", "Light", "Dark"])
    }

    func testTextSizeTitlesAreDistinct() {
        let titles = TextSizeSetting.allCases.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
        for choice in TextSizeSetting.allCases {
            XCTAssertEqual(TextSizeSetting(rawValue: choice.rawValue), choice)
        }
    }
}

final class VendorRegistryTests: XCTestCase {

    func testRegistryCoversTheFullIEEEList() {
        // Nokia Shanghai Bell — assignment 286FB9 from the IEEE MA-L registry.
        XCTAssertEqual(VendorLookup.vendor(for: "28:6F:B9:00:00:01"), "Nokia Shanghai Bell Co., Ltd.")
        XCTAssertGreaterThan(VendorLookup.registryCount, 35_000)
    }

    func testSpeedGaugeScaleDefaultAndTitles() {
        XCTAssertEqual(SpeedGaugeScale.default, .gigabit)
        XCTAssertEqual(SpeedGaugeScale.default.mbps, 1000)
        XCTAssertEqual(SpeedGaugeScale.allCases.map(\.title),
                       ["10 Mbps", "20 Mbps", "50 Mbps", "100 Mbps", "250 Mbps", "500 Mbps",
                        "1 Gbps", "2 Gbps", "5 Gbps", "10 Gbps"])
    }

    func testCuratedNamesWinOverTheRawRegistry() {
        XCTAssertEqual(VendorLookup.vendor(for: "3C:3E:5F:1A:44:20"), "AVM (FRITZ!Box)")
    }

    func testUnknownOUIYieldsNilRatherThanAWrongVendor() {
        XCTAssertNil(VendorLookup.vendor(for: "02:00:00:00:00:00"), "locally administered prefix is never in the registry")
        XCTAssertNil(VendorLookup.vendor(for: "not-a-mac"))
    }

    func testSSIDPatternFallsBackWhenTheBSSIDIsUnknownOrHidden() {
        XCTAssertEqual(VendorLookup.vendor(forSSID: "FRITZ!Box 7590 QW"), "AVM (FRITZ!Box)")
        XCTAssertEqual(VendorLookup.vendor(forSSID: "Vodafone-8F21"), "Vodafone")
        XCTAssertEqual(VendorLookup.vendor(forSSID: "TP-LINK_5G_2F"), "TP-Link")
        XCTAssertNil(VendorLookup.vendor(forSSID: "eduroam"))

        let hidden = WiFiNetwork(ssid: "", bssid: "02:11:22:33:44:55", rssi: -60, noise: -95,
                                 channel: 36, widthMHz: 80, band: .band5,
                                 security: WiFiSecurity(group: .wpa3, label: "WPA3"), phy: "ax")
        XCTAssertNil(hidden.vendor, "randomized BSSID and no name must not invent a vendor")

        let named = WiFiNetwork(ssid: "FRITZ!Box 4060", bssid: "02:11:22:33:44:55", rssi: -60, noise: -95,
                                channel: 36, widthMHz: 80, band: .band5,
                                security: WiFiSecurity(group: .wpa3, label: "WPA3"), phy: "ax")
        XCTAssertEqual(named.vendor, "AVM (FRITZ!Box)")
    }
}
