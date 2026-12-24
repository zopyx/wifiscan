import XCTest
@testable import AirScanCore

final class ConnectivityTests: XCTestCase {

    private func net(_ ssid: String, _ bssid: String, rssi: Int, channel: Int,
                     width: Int = 80, band: WiFiBand = .band5) -> WiFiNetwork {
        WiFiNetwork(ssid: ssid, bssid: bssid, rssi: rssi, noise: -95, channel: channel,
                    widthMHz: width, band: band, security: WiFiSecurity(group: .wpa3, label: "WPA3"),
                    phy: "ax")
    }

    private func connected(channel: Int, rssi: Int = -50, ssid: String = "Mine", width: Int = 80) -> InterfaceInfo {
        InterfaceInfo(name: "en0", powerOn: true, ssid: ssid, bssid: "AA:00:00:00:00:01",
                      rssi: rssi, noise: -95, channel: channel, band: channel <= 14 ? .band24 : .band5,
                      widthMHz: width, transmitRate: 866, countryCode: "DE", phy: "ax", hardwareAddress: nil)
    }

    func testChannelChangeOfOwnNetworkIsReportedOnce() {
        var watch = ChannelWatch()
        let mine = net("Mine", "AA:00:00:00:00:01", rssi: -50, channel: 36)
        XCTAssertEqual(watch.evaluate(networks: [mine], connected: connected(channel: 36)), [])
        let moved = watch.evaluate(networks: [mine], connected: connected(channel: 44))
        XCTAssertEqual(moved, [.channelChanged(ssid: "Mine", from: 36, to: 44)])
        XCTAssertEqual(watch.evaluate(networks: [mine], connected: connected(channel: 44)), [],
                       "the same channel on the next scan is not another change")
    }

    func testStrongOverlappingNeighbourAlertsOnceAndWeakOrDistantDoNot() {
        var watch = ChannelWatch()
        let mine = net("Mine", "AA:00:00:00:00:01", rssi: -52, channel: 36)
        let strong = net("Neighbour", "BB:00:00:00:00:02", rssi: -56, channel: 40)
        let weak = net("Weak", "CC:00:00:00:00:03", rssi: -84, channel: 36)
        let far = net("Far", "DD:00:00:00:00:04", rssi: -50, channel: 149)

        let first = watch.evaluate(networks: [mine, strong, weak, far], connected: connected(channel: 36))
        XCTAssertEqual(first, [.strongNeighbour(ssid: "Mine", neighbour: "Neighbour", channel: 40, rssi: -56)])

        // Same snapshot again: already alerted, no repeat notification.
        let second = watch.evaluate(networks: [mine, strong, weak, far], connected: connected(channel: 36))
        XCTAssertEqual(second, [])

        // Neighbour disappears and comes back: loud again.
        _ = watch.evaluate(networks: [mine], connected: connected(channel: 36))
        let again = watch.evaluate(networks: [mine, strong], connected: connected(channel: 36))
        XCTAssertEqual(again.count, 1)
    }

    func testNonOverlappingNeighbourOnAdjacentChannelIsNotAnAlert() {
        var watch = ChannelWatch()
        let mine = net("Mine", "AA:00:00:00:00:01", rssi: -50, channel: 36, width: 20)
        // 20 MHz on 36 sits at 5170-5190; 20 MHz on 40 sits at 5190-5210.
        let adjacent = net("Adjacent", "BB:00:00:00:00:02", rssi: -45, channel: 40, width: 20)
        let events = watch.evaluate(networks: [mine, adjacent], connected: connected(channel: 36, width: 20))
        XCTAssertEqual(events, [])
    }

    func testPowerOffClearsPreviousChannel() {
        var watch = ChannelWatch()
        let mine = net("Mine", "AA:00:00:00:00:01", rssi: -50, channel: 36)
        _ = watch.evaluate(networks: [mine], connected: connected(channel: 36))
        XCTAssertEqual(watch.evaluate(networks: [], connected: .empty), [])
        // Reconnecting on a different channel after Wi-Fi was off is not a hop.
        XCTAssertEqual(watch.evaluate(networks: [mine], connected: connected(channel: 149)), [])
    }

    func testAlertTextIsReadable() {
        XCTAssertEqual(ChannelAlert.channelChanged(ssid: "Mine", from: 36, to: 44).body,
                       "Mine moved from channel 36 to 44.")
        XCTAssertEqual(ChannelAlert.strongNeighbour(ssid: "", neighbour: "", channel: 6, rssi: -58).body,
                       "A hidden network is at -58 dBm on channel 6, next to your network.")
    }

    func testHistoryCSVHasOneRowPerRecordWithHeader() {
        var history = SignalHistory()
        history.record(Fixtures.networks)
        let csv = HistoryCSV.string(for: history)
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.first, HistoryCSV.header.joined(separator: ","))
        XCTAssertEqual(lines.count, 1 + history.records.count)
        for line in lines.dropFirst() {
            XCTAssertEqual(line.filter { $0 == "," }.count, HistoryCSV.header.count - 1,
                           "field count must match the header: \(line)")
        }
    }

    func testCLIJSONIsValidAndCarriesTheDocumentedFields() throws {
        let result = ScanResult(networks: Fixtures.networks, interface: Fixtures.demoInterface,
                                duration: 1.2, namesRedacted: false)
        let data = try XCTUnwrap(CLIReport.json(for: result).data(using: .utf8))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["network_count"] as? Int, Fixtures.networks.count)
        let networks = try XCTUnwrap(object["networks"] as? [[String: Any]])
        XCTAssertEqual(networks.count, Fixtures.networks.count)
        let first = try XCTUnwrap(networks.first)
        for key in ["ssid", "rssi", "channel", "width_mhz", "band", "security", "phy", "hidden", "quality"] {
            XCTAssertNotNil(first[key], "missing \(key)")
        }
        XCTAssertNotNil(object["connected"])
    }
}
