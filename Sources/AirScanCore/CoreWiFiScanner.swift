import Foundation
import CoreWLAN

public enum ScanError: LocalizedError, Sendable {
    case noWiFiInterface
    case wifiPoweredOff
    case scanFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noWiFiInterface:
            return "No Wi-Fi interface found on this Mac."
        case .wifiPoweredOff:
            return "Wi-Fi is turned off. Turn it on in Control Center and scan again."
        case .scanFailed(let message):
            return "The Wi-Fi scan failed: \(message)"
        }
    }
}

public protocol WiFiScanning: Sendable {
    func scan() async throws -> ScanResult
}

/// CoreWLAN-backed scanner. Scanning needs no privilege; the *names* of nearby
/// networks are only released to a process that holds Location authorisation,
/// which is why `ScanResult.namesRedacted` exists.
public final class CoreWiFiScanner: WiFiScanning, @unchecked Sendable {
    private let queue = DispatchQueue(label: "de.zopyx.airscan.corewlan", qos: .userInitiated)

    public init() {}

    public func scan() async throws -> ScanResult {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ScanResult, Error>) in
            queue.async {
                do {
                    continuation.resume(returning: try Self.scanSync())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func scanSync() throws -> ScanResult {
        let client = CWWiFiClient.shared()
        guard let iface = client.interface() else { throw ScanError.noWiFiInterface }
        guard iface.powerOn() else { throw ScanError.wifiPoweredOff }

        let started = Date()
        let found: Set<CWNetwork>
        do {
            found = try iface.scanForNetworks(withSSID: nil, includeHidden: true)
        } catch {
            throw ScanError.scanFailed(error.localizedDescription)
        }

        let mapped = found
            .map { map($0) }
            .sorted { $0.rssi > $1.rssi }
            .enumerated()
            .map { index, network -> WiFiNetwork in
                var copy = network
                if (copy.bssid ?? "").isEmpty {
                    copy.id = copy.ssid.isEmpty
                        ? "unnamed\u{1F}\(copy.band.rawValue)\u{1F}\(copy.channel)\u{1F}\(index)"
                        : "\(copy.ssid)\u{1F}\(copy.band.rawValue)\u{1F}\(copy.channel)"
                }
                return copy
            }

        let namesRedacted = !mapped.isEmpty && mapped.allSatisfy { ($0.bssid ?? "").isEmpty }
        return ScanResult(
            networks: mapped,
            interface: interfaceInfo(iface),
            duration: Date().timeIntervalSince(started),
            namesRedacted: namesRedacted
        )
    }

    // MARK: Mapping

    private static func interfaceInfo(_ iface: CWInterface) -> InterfaceInfo {
        let channel = iface.wlanChannel()
        let band = WiFiBand(channelBandRawValue: channel?.channelBand.rawValue ?? 0)
        return InterfaceInfo(
            name: iface.interfaceName ?? "en0",
            powerOn: iface.powerOn(),
            ssid: iface.ssid(),
            bssid: iface.bssid(),
            rssi: iface.rssiValue(),
            noise: iface.noiseMeasurement(),
            channel: channel?.channelNumber ?? 0,
            band: band,
            widthMHz: widthMHz(channel?.channelWidth.rawValue ?? 0),
            transmitRate: iface.transmitRate(),
            countryCode: iface.countryCode(),
            phy: iface.activePHYMode().swiftName,
            hardwareAddress: iface.hardwareAddress()
        )
    }

    private static func map(_ net: CWNetwork) -> WiFiNetwork {
        let channel = net.wlanChannel
        let band = WiFiBand(channelBandRawValue: channel?.channelBand.rawValue ?? 0)
        let width = widthMHz(channel?.channelWidth.rawValue ?? 0)
        let phyModes = phyModes(for: net)
        return WiFiNetwork(
            ssid: net.ssid ?? "",
            bssid: net.bssid,
            rssi: net.rssiValue,
            noise: net.noiseMeasurement,
            channel: channel?.channelNumber ?? 0,
            widthMHz: width,
            band: band,
            security: security(for: net),
            phy: phyModes.label,
            supports6GHz: phyModes.supports6,
            beaconInterval: net.beaconInterval,
            countryCode: net.countryCode,
            isIBSS: net.ibss,
            seenAt: Date()
        )
    }

    private static func widthMHz(_ raw: Int) -> Int {
        switch raw {
        case 1: return 20
        case 2: return 40
        case 3: return 80
        case 4: return 160
        default: return 20
        }
    }

    private static func supports(_ net: CWNetwork, _ raw: Int) -> Bool {
        guard let value = CWSecurity(rawValue: raw) else { return false }
        return net.supportsSecurity(value)
    }

    private static func supportsPHY(_ net: CWNetwork, _ raw: Int) -> Bool {
        guard let value = CWPHYMode(rawValue: raw) else { return false }
        return net.supportsPHYMode(value)
    }

    private struct PHYDescription {
        var label: String
        var supports6: Bool
    }

    /// Highest supported mode plus the "does this radio do 6 GHz" flag (802.11ax/be).
    private static func phyModes(for net: CWNetwork) -> PHYDescription {
        let be = supportsPHY(net, 7)
        let ax = supportsPHY(net, 6)
        let ac = supportsPHY(net, 5)
        let n  = supportsPHY(net, 4)
        if be { return PHYDescription(label: "be", supports6: true) }
        if ax { return PHYDescription(label: "ax", supports6: true) }
        if ac { return PHYDescription(label: "ac", supports6: false) }
        if n  { return PHYDescription(label: "n", supports6: false) }
        if supportsPHY(net, 3) { return PHYDescription(label: "g", supports6: false) }
        if supportsPHY(net, 2) { return PHYDescription(label: "b", supports6: false) }
        if supportsPHY(net, 1) { return PHYDescription(label: "a", supports6: false) }
        return PHYDescription(label: "—", supports6: false)
    }

    private static func security(for net: CWNetwork) -> WiFiSecurity {
        func has(_ raw: Int) -> Bool { supports(net, raw) }

        let wpa3Personal = has(11)
        let wpa3Transition = has(13)
        let wpa3Enterprise = has(12)
        let wpa2Enterprise = has(9) || has(10)
        let wpaEnterprise = has(7) || has(8)
        let wpa3 = wpa3Personal || wpa3Transition || wpa3Enterprise
        let wpa2 = has(4) || has(5) || has(8) || has(9) || has(10) || wpa3Transition
        let wpa = has(2) || has(3) || has(7) || has(8)
        let owe = has(14) || has(15)
        let wep = has(1)

        if wpa3Enterprise || wpa2Enterprise || wpaEnterprise {
            var parts: [String] = []
            if wpa3Enterprise { parts.append("WPA3") }
            if wpa2Enterprise { parts.append("WPA2") }
            if wpaEnterprise { parts.append("WPA") }
            return WiFiSecurity(group: .enterprise, label: parts.joined(separator: "/") + " Enterprise")
        }
        if owe && !wpa3 && !wpa2 {
            return WiFiSecurity(group: .owe, label: has(15) ? "OWE Transition" : "OWE")
        }
        if wpa3 || wpa2 || wpa {
            var parts: [String] = []
            if wpa3 { parts.append("WPA3") }
            if wpa2 { parts.append("WPA2") }
            if wpa { parts.append("WPA") }
            return WiFiSecurity(group: wpa3 ? .wpa3 : (wpa2 ? .wpa2 : .wpa),
                                label: parts.joined(separator: "/") + " Personal")
        }
        if wep { return WiFiSecurity(group: .wep, label: "WEP") }
        return .openNetwork
    }
}

extension CWPHYMode {
    /// Raw values, not enum cases: `CWPHYMode.mode11be` only exists in newer SDKs,
    /// so naming the cases would make the package uncompilable on an older Xcode.
    /// Unknown values (a newer chip on an older SDK) simply fall through.
    var swiftName: String {
        switch rawValue {
        case 1: return "a"
        case 2: return "b"
        case 3: return "g"
        case 4: return "n"
        case 5: return "ac"
        case 6: return "ax"
        case 7: return "be"
        default: return "—"
        }
    }
}

/// Deterministic scanner used by demo mode, previews and snapshot rendering.
public struct DemoScanner: WiFiScanning {
    public init() {}

    public func scan() async throws -> ScanResult {
        ScanResult(
            networks: Fixtures.timestampedNetworks(),
            interface: Fixtures.demoInterface,
            duration: 0.42,
            namesRedacted: false
        )
    }
}
