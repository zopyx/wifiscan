import Foundation
import XCTest
@testable import AirScanCore

/// A fixed instant with no sub-second part so ISO8601 persistence round-trips exactly.
let testEpoch = Date(timeIntervalSince1970: 1_700_000_000)

/// Deterministic network factory. Every parameter has a sane 5 GHz default so a
/// test only states the fields it actually cares about.
func makeNetwork(
    ssid: String = "TestNet",
    bssid: String? = "AA:BB:CC:DD:EE:01",
    rssi: Int = -50,
    noise: Int = -90,
    channel: Int = 36,
    width: Int = 80,
    band: WiFiBand = .band5,
    security: WiFiSecurity = WiFiSecurity(group: .wpa2, label: "WPA2 Personal"),
    phy: String = "ax",
    countryCode: String? = "DE",
    isIBSS: Bool = false,
    seenAt: Date = testEpoch,
    fallbackIndex: Int = 0
) -> WiFiNetwork {
    WiFiNetwork(
        ssid: ssid,
        bssid: bssid,
        rssi: rssi,
        noise: noise,
        channel: channel,
        widthMHz: width,
        band: band,
        security: security,
        phy: phy,
        supports6GHz: false,
        beaconInterval: 100,
        countryCode: countryCode,
        isIBSS: isIBSS,
        seenAt: seenAt,
        fallbackIndex: fallbackIndex
    )
}

/// Minimal RFC 4180 field splitter: honours quoted fields and doubled quotes.
func csvFields(_ line: String) -> [String] {
    var fields: [String] = []
    var current = ""
    var inQuotes = false
    let chars = Array(line)
    var i = 0
    while i < chars.count {
        let ch = chars[i]
        if inQuotes {
            if ch == "\"" {
                if i + 1 < chars.count, chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 1
                } else {
                    inQuotes = false
                }
            } else {
                current.append(ch)
            }
        } else if ch == "\"" {
            inQuotes = true
        } else if ch == "," {
            fields.append(current)
            current = ""
        } else {
            current.append(ch)
        }
        i += 1
    }
    fields.append(current)
    return fields
}
