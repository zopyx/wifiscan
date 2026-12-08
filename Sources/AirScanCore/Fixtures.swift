import Foundation

/// Demo data decoded through the same value types the live scanner produces, so
/// demo mode exercises the real formatting and filtering code.
public enum Fixtures {
    private struct Seed {
        var ssid: String
        var bssid: String?
        var rssi: Int
        var channel: Int
        var width: Int
        var band: WiFiBand
        var security: WiFiSecurity
        var phy: String
        var noise: Int
    }

    private static func sec(_ group: WiFiSecurity.Group, _ label: String) -> WiFiSecurity {
        WiFiSecurity(group: group, label: label)
    }

    private static let seeds: [Seed] = [
        // 6 GHz — the network this Mac would be joined to
        Seed(ssid: "FRITZ!Box 7590 QW", bssid: "3C:3E:5F:1A:44:20", rssi: -52, channel: 37, width: 160,
             band: .band6, security: sec(.wpa3, "WPA3 Personal"), phy: "be", noise: -92),
        Seed(ssid: "FRITZ!Box 7590 QW", bssid: "3C:3E:5F:1A:44:1E", rssi: -56, channel: 120, width: 80,
             band: .band5, security: sec(.wpa3, "WPA2/WPA3 Personal"), phy: "ax", noise: -92),
        Seed(ssid: "FRITZ!Box 7590 QW", bssid: "3C:3E:5F:1A:44:1C", rssi: -48, channel: 6, width: 20,
             band: .band24, security: sec(.wpa3, "WPA2/WPA3 Personal"), phy: "ax", noise: -92),

        Seed(ssid: "Vodafone-4F2C", bssid: "74:97:81:4F:2C:10", rssi: -63, channel: 11, width: 20,
             band: .band24, security: sec(.wpa2, "WPA2 Personal"), phy: "ax", noise: -90),
        Seed(ssid: "Vodafone-4F2C", bssid: "74:97:81:4F:2C:11", rssi: -71, channel: 104, width: 80,
             band: .band5, security: sec(.wpa2, "WPA2 Personal"), phy: "ac", noise: -91),

        Seed(ssid: "WLAN-Gast", bssid: "2C:3A:2C:8B:01:44", rssi: -67, channel: 1, width: 20,
             band: .band24, security: sec(.wpa2, "WPA2 Personal"), phy: "n", noise: -89),
        Seed(ssid: "eduroam", bssid: "6C:F3:7F:02:19:A0", rssi: -74, channel: 48, width: 80,
             band: .band5, security: sec(.enterprise, "WPA2 Enterprise"), phy: "ac", noise: -92),
        Seed(ssid: "eduroam", bssid: "6C:F3:7F:02:19:A1", rssi: -79, channel: 9, width: 20,
             band: .band24, security: sec(.enterprise, "WPA2 Enterprise"), phy: "n", noise: -92),
        Seed(ssid: "Telekom_FON", bssid: "00:1C:4A:7D:33:08", rssi: -81, channel: 6, width: 20,
             band: .band24, security: sec(.open, "Open"), phy: "g", noise: -88),
        Seed(ssid: "Sonos-Wohnzimmer", bssid: "48:A6:B8:11:9C:62", rssi: -58, channel: 44, width: 80,
             band: .band5, security: sec(.wpa2, "WPA2 Personal"), phy: "ac", noise: -93),
        Seed(ssid: "esp32-sensor-04", bssid: "24:6F:28:AA:12:31", rssi: -86, channel: 3, width: 20,
             band: .band24, security: sec(.wpa2, "WPA2 Personal"), phy: "n", noise: -85),
        Seed(ssid: "Printer-5C:2A", bssid: "B4:99:BA:5C:2A:07", rssi: -76, channel: 36, width: 20,
             band: .band5, security: sec(.wpa2, "WPA2 Personal"), phy: "n", noise: -92),
        Seed(ssid: "", bssid: "AC:84:C6:0F:77:9B", rssi: -88, channel: 13, width: 20,
             band: .band24, security: sec(.wpa2, "WPA2 Personal"), phy: "g", noise: -85),
        Seed(ssid: "Casa Verde", bssid: "F0:9F:C2:3D:41:88", rssi: -83, channel: 161, width: 40,
             band: .band5, security: sec(.wpa2, "WPA2 Personal"), phy: "ac", noise: -94),
        Seed(ssid: "Lab-6E-Net", bssid: "24:5A:4C:61:02:90", rssi: -69, channel: 69, width: 160,
             band: .band6, security: sec(.wpa3, "WPA3 Enterprise"), phy: "be", noise: -95),
        Seed(ssid: "Pumuckl", bssid: "9C:3D:CF:44:10:02", rssi: -91, channel: 4, width: 20,
             band: .band24, security: sec(.wep, "WEP"), phy: "g", noise: -84),
    ]

    public static var networks: [WiFiNetwork] {
        timestampedNetworks()
    }

    public static func timestampedNetworks(at date: Date = Date()) -> [WiFiNetwork] {
        seeds.enumerated().map { index, seed in
            WiFiNetwork(
                ssid: seed.ssid,
                bssid: seed.bssid,
                rssi: seed.rssi,
                noise: seed.noise,
                channel: seed.channel,
                widthMHz: seed.width,
                band: seed.band,
                security: seed.security,
                phy: seed.phy,
                supports6GHz: seed.phy == "ax" || seed.phy == "be",
                beaconInterval: 100,
                countryCode: "DE",
                isIBSS: false,
                seenAt: date.addingTimeInterval(-Double(index) * 0.03),
                fallbackIndex: index
            )
        }
    }

    public static let demoInterface = InterfaceInfo(
        name: "en0",
        powerOn: true,
        ssid: "FRITZ!Box 7590 QW",
        bssid: "3C:3E:5F:1A:44:20",
        rssi: -52,
        noise: -92,
        channel: 37,
        band: .band6,
        widthMHz: 160,
        transmitRate: 1297,
        countryCode: "DE",
        phy: "be",
        hardwareAddress: "62:69:8D:3D:E2:F8"
    )

    /// Synthesised history series so the sparkline has something to draw in demo mode.
    public static func demoHistory(now: Date = Date()) -> SignalHistory {
        var history = SignalHistory()
        let jitter = [0, -2, 1, 3, 0, -4, -6, -3, 2, 4, 1, -2, -5, -1, 2, 0, -3, 1, 4, 2,
                      0, -1, -3, -5, -2, 1, 3, 5, 2, 0, -2, 1, -1, 0, 3, 2, 0, -1, -4, -2]
        for net in networks {
            for (index, delta) in jitter.enumerated() {
                var sampleNet = net
                sampleNet.rssi = net.rssi + delta / 2
                history.record([sampleNet], at: now.addingTimeInterval(-Double(jitter.count - index) * 3))
            }
        }
        return history
    }
}
