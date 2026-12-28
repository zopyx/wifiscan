import SwiftUI
import AirScanCore

/// Menu-bar live readout of the connected access point. Polls `CWInterface`
/// directly (no scan) every five seconds, so it costs nothing noticeable.
@MainActor
@Observable
final class MenuBarMonitor {
    static let shared = MenuBarMonitor()

    private let reader: ConnectionReading = CoreWLANConnectionReader()
    private var task: Task<Void, Never>?
    var snapshot: ConnectionSnapshot?

    var labelText: String {
        guard let snapshot else { return "Wifi AirScan" }
        guard snapshot.powerOn else { return t("Wi-Fi off") }
        return "\(signalText(snapshot.rssi)) · \(snapshot.channel)"
    }

    func setEnabled(_ enabled: Bool) {
        if enabled { start() } else { stop() }
    }

    func start() {
        guard task == nil else { return }
        snapshot = reader.current()
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                self.snapshot = self.reader.current()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        snapshot = nil
    }
}

struct MenuBarLabel: View {
    var monitor: MenuBarMonitor

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: monitor.snapshot?.powerOn == false ? "wifi.slash" : "wifi")
            Text(monitor.labelText)
                .monospacedDigit()
        }
        .accessibilityLabel(Text(monitor.snapshot?.ssid ?? monitor.labelText))
    }
}

/// Dropdown under the menu-bar item: the live numbers and the three actions
/// that make sense without opening the window.
struct MenuBarPanel: View {
    var model: AppModel

    var body: some View {
        let monitor = MenuBarMonitor.shared
        VStack(alignment: .leading, spacing: 5) {
            if let snap = monitor.snapshot, snap.powerOn {
                Text(snap.ssid ?? t("Name hidden"))
                    .font(.system(size: 12, weight: .semibold))
                Text("\(signalText(snap.rssi)) · \(t("Channel")) \(snap.channel) · \(snap.widthMHz) MHz")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("SNR \(snap.snr) dB · \(snap.band.short) · \(snap.phy ?? "—")")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text(t("No Wi-Fi connection"))
                    .font(.system(size: 12, weight: .medium))
            }

            Divider()

            Button(t("Rescan")) {
                Task { await model.scan() }
            }
            .keyboardShortcut("r")

            Button(t("Open current connection")) {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
                model.section = .networks
            }

            Button(t("Open Speedtest")) {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
                model.section = .speedTest
            }

            Divider()

            Button(t("Quit")) {
                NSApp.terminate(nil)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(minWidth: 240, alignment: .leading)
    }
}
