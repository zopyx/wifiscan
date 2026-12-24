import Foundation

/// Best-effort vendor lookup from the BSSID OUI.
///
/// A full IEEE registry is ~35k entries; this ships the prefixes that actually
/// show up in a home/office scan. Unknown prefixes return nil and the UI shows
/// an em dash instead of pretending.
public enum VendorLookup {
    private static let table: [String: String] = [
        "000C29": "VMware", "005056": "VMware", "080027": "Oracle VirtualBox",
        "3C5A37": "Apple", "3C2EF9": "Apple", "A4C361": "Apple", "F0B479": "Apple",
        "ACBC32": "Apple", "D0E140": "Apple", "F45C89": "Apple", "68DBCA": "Apple",
        "9C4FDA": "Apple", "F0DBE2": "Apple", "8C8590": "Apple", "DC2B2A": "Apple",
        "2C3361": "Apple", "BC52B7": "Apple", "7CD1C3": "Apple", "E0B9BA": "Apple",
        "C82A14": "Apple", "C869CD": "Apple", "84FCFE": "Apple", "F01898": "Apple",

        "001C4A": "AVM (FRITZ!Box)", "3C3E5F": "AVM (FRITZ!Box)", "9C3DCF": "AVM (FRITZ!Box)",
        "38DF1E": "AVM (FRITZ!Box)", "2C3A2C": "AVM (FRITZ!Box)", "E8DF70": "AVM (FRITZ!Box)",
        "5C4952": "AVM (FRITZ!Box)", "0C8B7D": "AVM (FRITZ!Box)", "FC4B1C": "AVM (FRITZ!Box)",

        "001E58": "D-Link", "1CBDB9": "D-Link", "3C1E04": "D-Link", "B8A386": "D-Link",
        "F81A67": "TP-Link", "98DAC4": "TP-Link", "003192": "TP-Link", "A42BB0": "TP-Link",
        "9C5322": "Compal (TP-Link)", "C46E1F": "TP-Link", "1C61B4": "TP-Link", "60A4B7": "TP-Link",
        "A0F3C1": "TP-Link", "3C84D8": "TP-Link", "5C6299": "TP-Link",

        "00184D": "Netgear", "0024B2": "Netgear", "204E7F": "Netgear", "A040A0": "Netgear",
        "9C3DCFD": "Netgear", "C40415": "Netgear", "E091F5": "Netgear", "3C3786": "Netgear",

        "000FB5": "Netgear", "001FA4": "ASUS", "2C56DC": "ASUS", "AC220B": "ASUS",
        "D017C2": "ASUS", "F832E4": "ASUS", "1C872C": "ASUS", "047C16": "Micro-Star (MSI)",

        "001D7E": "Cisco-Linksys", "C0C1C0": "Cisco", "0025B3": "Cisco", "F09E63": "Cisco",
        "001A2B": "Cisco", "18E728": "Cisco", "6C416A": "Cisco",
        "001A1E": "Aruba Networks", "6CF37F": "Aruba Networks", "204C03": "Aruba Networks",
        "24DEC6": "Aruba Networks", "D8C7C8": "Aruba Networks",
        "2C5D93": "Ruckus Wireless", "C4018A": "Ruckus Wireless", "24C9A1": "Ruckus Wireless",

        "B827EB": "Raspberry Pi", "DCA632": "Raspberry Pi", "E45F01": "Raspberry Pi",
        "2CCF67": "Raspberry Pi", "D83ADD": "Raspberry Pi",

        "24F5A2": "Espressif (ESP32)", "3C71BF": "Espressif (ESP32)", "A020A6": "Espressif",
        "807D3A": "Espressif", "246F28": "Espressif", "F008D1": "Espressif",
        "18FE34": "Espressif", "84F3EB": "Espressif",

        "B0C554": "Samsung", "B8D9CE": "Samsung", "34AA8B": "Samsung", "5CA39D": "Samsung",
        "E8039A": "Samsung", "78BDBC": "Samsung", "8C7712": "Samsung", "F8042E": "Samsung",
        "0012FB": "Samsung", "D0176A": "Samsung",

        "0018FE": "HP", "3C52A1": "HP", "9C8E99": "HP", "B499BA": "HP", "D89D67": "HP",
        "001B78": "HP", "FC15B4": "HP", "70106F": "HP",

        "0025B5": "Cisco", "00D861": "Huawei", "781DBA": "Huawei", "8C34FD": "Huawei",
        "F83DFF": "Huawei", "48AD08": "Huawei", "44C346": "Huawei", "00E0FC": "Huawei",
        "0C37DC": "Huawei", "283152": "Huawei",

        "F8A45F": "Xiaomi", "50EC50": "Xiaomi", "64CC2E": "Xiaomi", "78 11 DC": "Xiaomi",
        "9C99A0": "Xiaomi", "C46AB7": "Xiaomi", "24DA9B": "Xiaomi", "1047BE": "Xiaomi",

        "001788": "Philips (Hue)", "ECB5FA": "Philips Lighting", "B0F893": "Philips Hue",
        "001A22": "eQ-3 (Homematic)", "C4C9EC": "eQ-3 (Homematic)", "B0C7DE": "eQ-3",
        "680AE2": "Espressif (Shelly)", "C82B96": "Espressif",
        "001124": "Apple (AirPort)", "0017F2": "Apple (AirPort)", "001CB3": "Apple (AirPort)",
        "001B63": "Apple (AirPort)", "002436": "Apple (AirPort)", "0050E4": "Apple",

        "00095B": "Netgear", "001E2A": "Netgear", "4C60DE": "Netgear",
        "001C10": "Cisco-Linksys", "48F8B3": "Cisco-Linksys",
        "0026F2": "Netgear", "F8D111": "TP-Link",
        "00A0C9": "Intel", "001B21": "Intel", "34E12D": "Intel", "F8E43B": "Intel",
        "9C7BEF": "Hewlett Packard Enterprise", "B4B686": "HP",
        "749781": "Askey (Vodafone)", "001D19": "Belkin", "944452": "Belkin",
        "AC84C6": "TP-Link", "002191": "D-Link",
        "0004ED": "Billion", "001F90": "Actiontec",
        "D4CA6D": "Routerboard/MikroTik", "4C5E0C": "MikroTik", "18FD74": "MikroTik",
        "744D28": "Routerboard/MikroTik", "6C3B6B": "MikroTik", "B869F4": "MikroTik",
        "74ACB9": "Ubiquiti", "F09FC2": "Ubiquiti", "245A4C": "Ubiquiti", "788A20": "Ubiquiti",
        "802AA8": "Ubiquiti", "0418D6": "Ubiquiti", "687251": "Ubiquiti",
        "689A87": "Amazon (Echo)", "747548": "Amazon (Echo)", "F0272D": "Amazon",
        "44 65 0A": "Amazon", "A002DC": "Amazon", "38F73D": "Amazon (Echo)",
        "F4F5D8": "Google (Nest)", "6C AD F?": "Google", "A47733": "Google (Nest)",
        "1C F2 9A": "Google", "94EB2C": "Google", "F4F5E8": "Google (Nest)",
        "00095B0": "Netgear", "48A6B8": "Sonos", "5CAAFD": "Sonos", "B8E937": "Sonos",
        "347E5C": "Sonos", "949F3E": "Sonos", "78288B": "Sonos",
        "0024E4": "Withings", "0017 88 03": "Philips",
        "0090A9": "Western Digital", "0014EE": "Western Digital",
        "00089B": "ICP Electronics", "F0AD4E": "Globalscale",
        "B0BE76": "TP-Link", "D8 31 34": "Roku", "CC6DA0": "Roku", "B0A737": "Roku",
        "001A79": "Teledat", "001FD6": "Shenzhen",
        "000E8F": "Sercomm", "C03F0E": "Netgear",
        "001DD3": "Sagemcom", "0002CF": "Sagemcom",
        "0023F8": "Zyxel", "5CF4AB": "Zyxel", "B0B2DC": "Zyxel",
        "001349": "Zyxel", "404A03": "Zyxel", "E8 37 7A": "Zyxel",
        "0019CB": "Zyxel", "5067F0": "Zyxel",
        "00 1B 9E": "Sagemcom", "001E80": "Sagemcom",
    ].reduce(into: [String: String]()) { acc, pair in
        let key = pair.key.replacingOccurrences(of: " ", with: "").uppercased()
        guard key.count == 6, key.allSatisfy({ $0.isHexDigit }) else { return }
        acc[key] = pair.value
    }

    /// "3c:5a:37:aa:bb:cc" or "3C-5A-37-AA-BB-CC" → OUI prefix, uppercased, no separators.
    public static func oui(for bssid: String) -> String? {
        let clean = bssid.filter { $0.isHexDigit }.uppercased()
        guard clean.count >= 6 else { return nil }
        return String(clean.prefix(6))
    }

    /// Number of parsed registry entries (for tests and diagnostics).
    public static var registryCount: Int { registry.count }

    /// The full IEEE registry, parsed once on first use.
    private static let registry: [String: String] = {
        var map: [String: String] = [:]
        map.reserveCapacity(41_000)
        for line in VendorOUIData.rawTable.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let key = String(line[..<tab])
            let value = String(line[line.index(after: tab)...]).trimmingCharacters(in: .whitespaces)
            guard key.count == 6, !value.isEmpty else { continue }
            map[key] = value
        }
        return map
    }()

    /// Vendor by BSSID: the curated short names first, then the IEEE registry.
    public static func vendor(for bssid: String) -> String? {
        guard let oui = oui(for: bssid) else { return nil }
        if let curated = table[oui] { return curated }
        return registry[oui]
    }

    /// Vendor guessed from the network name, for BSSIDs the registry does not
    /// know (randomized MACs) or when macOS hides the BSSID. Returns nil when
    /// there is nothing honest to say.
    public static func vendor(forSSID ssid: String) -> String? {
        let name = ssid.lowercased()
        guard name.count >= 3 else { return nil }
        let patterns: [(String, String)] = [
            ("fritz", "AVM (FRITZ!Box)"),
            ("speedport", "Telekom (Speedport)"),
            ("telekom", "Telekom"),
            ("magenta", "Telekom (Magenta)"),
            ("vodafone", "Vodafone"),
            ("kabelbox", "Vodafone (Kabel)"),
            ("easybox", "Vodafone (Easybox)"),
            ("homebox", "O2 (HomeBox)"),
            ("o2-", "O2"),
            ("huawei", "Huawei"),
            ("tp-link", "TP-Link"),
            ("tplink", "TP-Link"),
            ("netgear", "Netgear"),
            ("d-link", "D-Link"),
            ("dlink", "D-Link"),
            ("linksys", "Linksys"),
            ("asus", "ASUS"),
            ("unifi", "Ubiquiti (UniFi)"),
            ("ubiquiti", "Ubiquiti"),
            ("synology", "Synology"),
            ("sonos", "Sonos"),
            ("repeater", "Repeater"),
        ]
        for (needle, vendor) in patterns where name.contains(needle) {
            return vendor
        }
        return nil
    }
}
