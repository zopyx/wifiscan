import Foundation

/// Window appearance. `system` follows macOS; the other two pin the app.
public enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// How signal strength is shown: raw dBm (engineer default) or a 0…100 %
/// quality value on the same curve the coloured bars use.
public enum SignalDisplay: String, CaseIterable, Identifiable, Sendable {
    case dBm
    case percent

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dBm: return "dBm"
        case .percent: return "%"
        }
    }

    /// The number shown for an RSSI reading.
    public func value(for rssi: Int) -> Int {
        switch self {
        case .dBm: return rssi
        case .percent: return SignalScale.quality(for: rssi)
        }
    }
}

/// How far the interface type is scaled. The app was built at 100 % and users
/// found the small labels hard to read, so the default is now one step larger.
public enum TextSizeSetting: String, CaseIterable, Identifiable, Sendable {
    case standard
    case large
    case larger
    case largest

    public static let `default`: TextSizeSetting = .large

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard: return "Standard"
        case .large: return "Large"
        case .larger: return "Larger"
        case .largest: return "Largest"
        }
    }

    /// Multiplier applied to every font size in the interface.
    public var scale: Double {
        switch self {
        case .standard: return 1.0
        case .large: return 1.15
        case .larger: return 1.3
        case .largest: return 1.5
        }
    }
}
