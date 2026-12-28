import SwiftUI
import AirScanCore

/// Compact overview of every keyboard shortcut the app installs in its menus.
/// Presented as a sheet from Help → Keyboard Shortcuts (⌘/).
struct ShortcutsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.snapshotMode) private var snapshot

    static let panelSize = CGSize(width: 460, height: 600)

    private struct Shortcut: Identifiable {
        let id = UUID()
        let keys: String
        let title: String
    }

    private static let shortcuts: [Shortcut] = [
        Shortcut(keys: "⌘R", title: t("Rescan")),
        Shortcut(keys: "⌘F", title: t("Search Networks")),
        Shortcut(keys: "⌘↓", title: t("Next Network")),
        Shortcut(keys: "⌘↑", title: t("Previous Network")),
        Shortcut(keys: "⌘+", title: t("Increase Text Size")),
        Shortcut(keys: "⌘−", title: t("Decrease Text Size")),
        Shortcut(keys: "⌘E", title: t("Export CSV…")),
        Shortcut(keys: "⇧⌘C", title: t("Clear Signal History…")),
        Shortcut(keys: "⌘I", title: t("Show Inspector")),
        Shortcut(keys: "⇧⌘T", title: t("Speed Test")),
        Shortcut(keys: "⇧⌘K", title: t("Show Channel Panel")),
        Shortcut(keys: "⇧⌘D", title: t("Enter Demo Mode")),
        Shortcut(keys: "⇧⌘A", title: t("About Wifi AirScan")),
        Shortcut(keys: "⌘?", title: t("Wifi AirScan Help")),
        Shortcut(keys: "⌘/", title: t("Keyboard Shortcuts")),
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 14)

            Hairline()
                .padding(.horizontal, 20)

            list
                .padding(.horizontal, 20)
                .padding(.vertical, 10)

            Spacer(minLength: 0)

            footer
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
        }
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(AppBackground())
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Palette.cyan.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: "keyboard")
                    .scalableFont(17, .semibold)
                    .foregroundStyle(Palette.cyan)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(t("Keyboard Shortcuts"))
                    .scalableFont(17, .bold, design: .rounded)
                    .foregroundStyle(Palette.text)
                Text(t("Every command with a key, at a glance."))
                    .scalableFont(11, .medium)
                    .foregroundStyle(Palette.textSecondary)
            }

            Spacer(minLength: 0)
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.shortcuts.enumerated()), id: \.element.id) { index, shortcut in
                row(shortcut)
                if index < Self.shortcuts.count - 1 {
                    Rectangle()
                        .fill(Palette.hairlineSoft)
                        .frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous)
                .fill(Palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
    }

    private func row(_ shortcut: Shortcut) -> some View {
        HStack(spacing: 12) {
            Text(shortcut.keys)
                .scalableFont(11.5, .semibold, design: .monospaced)
                .foregroundStyle(Palette.text)
                .frame(width: 74, alignment: .leading)
                .padding(.vertical, 3)
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Palette.surfaceStrong)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )

            Text(shortcut.title)
                .scalableFont(12, .medium)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            Button(t("Close")) { dismiss() }
                .buttonStyle(AccentButtonStyle(compact: true))
                .keyboardShortcut(.cancelAction)
        }
    }
}
