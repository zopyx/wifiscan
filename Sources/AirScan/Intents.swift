import AppIntents
import AirScanCore

/// "Scan Wi-Fi" in Shortcuts: returns the same JSON as `AirScan --json`.
struct ScanWiFiIntent: AppIntent {
    static let title: LocalizedStringResource = "Scan Wi-Fi"
    static let description = IntentDescription("Scans nearby Wi-Fi networks and returns signal, channel and security as JSON.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let result = try await CoreWiFiScanner().scan()
        return .result(value: CLIReport.json(for: result))
    }
}

struct AirScanShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ScanWiFiIntent(),
            phrases: ["Scan Wi-Fi with \(.applicationName)"],
            shortTitle: "Scan Wi-Fi",
            systemImageName: "wifi"
        )
    }
}
