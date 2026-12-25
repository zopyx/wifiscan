import Foundation

public enum CSVExporter {
    public static let header = [
        "SSID", "BSSID", "Vendor", "RSSI (dBm)", "Quality (%)", "Noise (dBm)", "SNR (dB)",
        "Band", "Channel", "Frequency (MHz)", "Width (MHz)", "Security", "PHY", "Hidden",
        "Country", "First seen", "Last seen",
    ]

    public static func string(for networks: [WiFiNetwork], history: SignalHistory? = nil) -> String {
        let stamp = ISO8601DateFormatter()
        var lines = [header.map(escape).joined(separator: ",")]
        for net in networks {
            let record = history?.record(for: net.id)
            let fields: [String] = [
                net.displayName,
                net.bssid ?? "",
                net.vendor ?? "",
                String(net.rssi),
                String(net.signalQuality),
                net.noise == 0 ? "" : String(net.noise),
                net.snr.map(String.init) ?? "",
                net.band.title,
                String(net.channel),
                String(format: "%.0f", net.frequencyMHz),
                String(net.widthMHz),
                net.security.label,
                "802.11\(net.phy)",
                net.isHidden ? "yes" : "no",
                net.countryCode ?? "",
                record.map { stamp.string(from: $0.firstSeen) } ?? stamp.string(from: net.seenAt),
                record.map { stamp.string(from: $0.lastSeen) } ?? stamp.string(from: net.seenAt),
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// RFC 4180 field escaping.
    /// The same table with network names and BSSIDs replaced by aliases, for
    /// sharing a scan without exposing neighbours' identifiers.
    public static func redactedString(for networks: [WiFiNetwork]) -> String {
        var aliases: [String: String] = [:]
        func alias(for ssid: String) -> String {
            if let existing = aliases[ssid] { return existing }
            let name = "Network \(aliases.count + 1)"
            aliases[ssid] = name
            return name
        }
        let masked = networks.map { network -> WiFiNetwork in
            var copy = network
            copy.ssid = alias(for: network.ssid)
            copy.bssid = "xx:xx:xx:xx:xx:xx"
            return copy
        }
        return string(for: masked, history: nil)
    }

    public static func escape(_ value: String) -> String {
        // `contains("\r")` misses CRLF: Swift treats "\r\n" as one Character.
        let needsQuoting = value.contains(",")
            || value.contains("\"")
            || value.unicodeScalars.contains { $0 == "\n" || $0 == "\r" }
        guard needsQuoting else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func defaultFilename(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "AirScan-\(formatter.string(from: date)).csv"
    }
}
