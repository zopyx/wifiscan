import SwiftUI
import AirScanCore

/// Shown once after the app version changes: a short summary of what landed in
/// this release. "Continue" records the version and never shows it again.
struct WhatsNewView: View {
    var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.snapshotMode) private var snapshot

    static let panelSize = CGSize(width: 420, height: 470)

    private struct Item: Identifiable {
        let id = UUID()
        let symbol: String
        let text: String
    }

    private static let items: [Item] = [
        Item(symbol: "speedometer",
             text: t("Rebuilt speed test with sustained measurement")),
        Item(symbol: "gauge.with.dots.needle.67percent",
             text: t("Calmer needle, a new tachometer dial and a fixed scale preference")),
        Item(symbol: "arrow.left.arrow.right",
             text: t("Before & After comparison with redacted export")),
        Item(symbol: "building.2",
             text: t("Vendor lookup for every SSID from the full IEEE registry")),
        Item(symbol: "rectangle.3.group",
             text: t("Group access points by name, with removable filter chips")),
        Item(symbol: "globe",
             text: t("Interface in 13 languages")),
        Item(symbol: "menubar.rectangle",
             text: t("Menu-bar item, alerts and redacted exports")),
    ]

    private var version: String { AppInfo.version }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .padding(.bottom, 14)

            Hairline()
                .padding(.horizontal, 22)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Self.items) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: item.symbol)
                            .scalableFont(12, .semibold)
                            .foregroundStyle(Palette.cyan)
                            .frame(width: 18)
                            .padding(.top, 1)
                        Text(item.text)
                            .scalableFont(12, .medium)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button(t("Continue")) {
                    model.dismissWhatsNew()
                    dismiss()
                }
                .buttonStyle(AccentButtonStyle(compact: true))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 18)
        }
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(AppBackground())
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Palette.cyan.opacity(0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: "sparkles")
                    .scalableFont(17, .semibold)
                    .foregroundStyle(Palette.cyan)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: t("What's new in %@"), version))
                    .scalableFont(17, .bold, design: .rounded)
                    .foregroundStyle(Palette.text)
                Text(AppInfo.name)
                    .scalableFont(11, .medium, design: .monospaced)
                    .foregroundStyle(Palette.textTertiary)
            }

            Spacer(minLength: 0)
        }
    }
}
