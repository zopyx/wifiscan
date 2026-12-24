import SwiftUI
import AppKit
import AirScanCore
import CoreWLAN

/// The About panel. Rendered standalone at `panelSize` by the snapshot tool, and
/// hosted in `Window(t("About AirScan"), id: "about")` with `.contentSize`
/// resizability, so the frame is explicit and the background is opaque.
struct AboutView: View {
    /// One definition for the view and the snapshot harness: the footer buttons
    /// were clipped when this lived in two places and only one of them was raised.
    static let panelSize = CGSize(width: 580, height: 732)

    @State private var copied = false

    /// 92 pt at 2× — drawn from the bundle when the app was built with an
    /// .icns, otherwise the in-app vector mark. Never touches NSApp.
    private let iconSize: CGFloat = 92

    var body: some View {
        VStack(spacing: 0) {
            hero
                .padding(.top, 20)

            Hairline()
                .padding(.horizontal, 28)
                .padding(.top, 14)

            stats
                .padding(.horizontal, 28)
                .padding(.top, 14)

            whatItDoes
                .padding(.horizontal, 28)
                .padding(.top, 11)

            privacyNote
                .padding(.horizontal, 28)
                .padding(.top, 10)

            Spacer(minLength: 6)

            legal
                .padding(.horizontal, 30)
                .padding(.top, 8)

            buttons
                .padding(.horizontal, 28)
                .padding(.top, 12)
                .padding(.bottom, 18)
        }
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(AppBackground())
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 0) {
            ZStack {
                // Ambient wash: transparent at the top and bottom edges so the
                // hero box never shows a clipping seam.
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.00),
                        .init(color: Palette.indigo.opacity(0.12), location: 0.30),
                        .init(color: Palette.cyan.opacity(0.09), location: 0.66),
                        .init(color: .clear, location: 1.00),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .accessibilityHidden(true)

                RadialGradient(
                    colors: [
                        Palette.cyan.opacity(0.34),
                        Palette.indigo.opacity(0.20),
                        Palette.indigo.opacity(0.00),
                    ],
                    center: .center,
                    startRadius: 4,
                    endRadius: 88
                )
                .frame(width: 236, height: 184)
                .accessibilityHidden(true)

                Circle()
                    .strokeBorder(Palette.cyan.opacity(0.09), lineWidth: 1)
                    .frame(width: 166, height: 166)
                    .accessibilityHidden(true)

                mark
            }
            .frame(maxWidth: .infinity)
            .frame(height: 184)

            Text(AppInfo.name)
                .scalableFont(28, .bold, design: .rounded)
                .foregroundStyle(Palette.text)

            Text("Version \(AppInfo.version) (\(AppInfo.build))")
                .scalableFont(10.5, .medium, design: .monospaced)
                .foregroundStyle(Palette.textTertiary)
                .padding(.top, 3)

            Text(AppInfo.buildStamp)
                .scalableFont(9.5, .regular, design: .monospaced)
                .foregroundStyle(Palette.textTertiary.opacity(0.9))
                .padding(.top, 1)

            Text(t("A native Wi-Fi scanner for macOS"))
                .scalableFont(12.5, .medium)
                .foregroundStyle(Palette.textSecondary)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var mark: some View {
        if let image = bundledIcon {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: iconSize, height: iconSize)
                .shadow(color: Palette.cyan.opacity(0.28), radius: 18, y: 5)
                .accessibilityLabel("AirScan app icon")
        } else {
            AppMark(size: iconSize)
                .accessibilityLabel("AirScan app icon")
        }
    }

    private var bundledIcon: NSImage? {
        guard let url = Bundle.main.url(forResource: "AirScan", withExtension: "icns") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }

    // MARK: - Stats

    private var stats: some View {
        HStack(spacing: 10) {
            StatTile(
                title: t("Platform"),
                value: platform.version,
                detail: platform.build.isEmpty ? nil : "Build \(platform.build)",
                systemImage: "desktopcomputer",
                tint: Palette.indigo
            )
            StatTile(
                title: t("Wi-Fi interface"),
                value: interfaceName,
                detail: interfaceDetail,
                systemImage: "wifi",
                tint: Palette.cyan
            )
            StatTile(
                title: t("Scan engine"),
                value: t("CoreWLAN"),
                detail: t("Native API"),
                systemImage: "dot.radiowaves.left.and.right",
                tint: Palette.mint
            )
        }
    }

    private var platform: (version: String, build: String) {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let version = "macOS \(v.majorVersion).\(v.minorVersion)"
        let raw = ProcessInfo.processInfo.operatingSystemVersionString
        var build = ""
        if let range = raw.range(of: "Build ") {
            build = raw[range.upperBound...]
                .trimmingCharacters(in: CharacterSet(charactersIn: ") "))
        }
        return (version, build)
    }

    private var interfaceName: String {
        CWWiFiClient.shared().interface()?.interfaceName ?? "en0"
    }

    private var interfaceDetail: String {
        guard let iface = CWWiFiClient.shared().interface() else { return t("Unavailable") }
        if let ssid = iface.ssid(), !ssid.isEmpty { return t("Associated") }
        return iface.powerOn() ? t("Active") : t("Off")
    }

    // MARK: - What it does

    private var whatItDoes: some View {
        GlassCard(padding: 14, corner: Metrics.corner) {
            VStack(alignment: .leading, spacing: 0) {
                Text(t("What it does"))
                    .scalableFont(10, .semibold)
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)
                    .padding(.bottom, 10)

                featureRow(
                    icon: "dot.radiowaves.left.and.right",
                    tint: Palette.cyan,
                    lead: t("Live scan"),
                    text: "Every access point in range — SSID, BSSID, channel, width, security, PHY and signal."
                )
                featureRow(
                    icon: "line.3.horizontal.decrease.circle",
                    tint: Palette.violet,
                    lead: t("Focus"),
                    text: "Filter by name, frequency window, band, security, signal floor or channel."
                )
                featureRow(
                    icon: "chart.bar.xaxis",
                    tint: Palette.mint,
                    lead: t("Congestion"),
                    text: t("Channel overcrowding per band, with a recommended channel.")
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func featureRow(icon: String, tint: Color, lead: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .scalableFont(10.5, .bold)
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(Circle().fill(tint.opacity(0.13)))
                .overlay(Circle().strokeBorder(tint.opacity(0.20), lineWidth: 0.8))

            // Drawn as one attributed string so the two weights can scale together;
            // Text + Text concatenation does not accept view modifiers.
            (Text(lead).font(.display(12, .semibold)).foregroundColor(Palette.text)
             + Text("  ")
             + Text(text).font(.system(size: 12, weight: .regular)).foregroundColor(Palette.textSecondary))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.textScale, 1)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Privacy + legal

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "lock.shield")
                .scalableFont(10, .semibold)
                .foregroundStyle(Palette.textTertiary)
                .padding(.top, 1)

            Text("Network names are only visible when macOS grants Location access. No analytics, no tracking. The speed test you start yourself is the only connection the app makes.")
                .scalableFont(10.5)
                .foregroundStyle(Palette.textTertiary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var legal: some View {
        VStack(spacing: 4) {
            links

            Text("Independent utility by Andreas Jung · zopyx. Not affiliated with Apple Inc., WiFi Scan Lite or any other product.")
                .scalableFont(9.5)
                .foregroundStyle(Palette.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("© 2026 Andreas Jung")
                .scalableFont(9.5, .regular, design: .monospaced)
                .foregroundStyle(Palette.textTertiary.opacity(0.85))
        }
        .frame(maxWidth: .infinity)
    }

    private var links: some View {
        HStack(spacing: 8) {
            linkChip("andreas-jung.com", "https://andreas-jung.com", symbol: "person.crop.circle")
            Text("·")
                .scalableFont(9.5, .regular, design: .monospaced)
                .foregroundStyle(Palette.textTertiary.opacity(0.6))
            linkChip("github.com/zopyx/wifiscan", "https://github.com/zopyx/wifiscan",
                     symbol: "chevron.left.forwardslash.chevron.right")
        }
    }

    private func linkChip(_ title: String, _ url: String, symbol: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .scalableFont(8.5, .semibold)
                Text(title)
                    .scalableFont(9.5, .medium, design: .monospaced)
            }
            .foregroundStyle(Palette.cyan.opacity(0.9))
        }
        .buttonStyle(.plain)
        .help(url)
    }

    // MARK: - Buttons

    private var buttons: some View {
        HStack(spacing: 10) {
            Button {
                copyDiagnostics()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .scalableFont(10.5, .bold)
                    Text(copied ? t("Copied") : t("Copy diagnostics"))
                }
            }
            .buttonStyle(GhostButtonStyle(tint: copied ? Palette.mint : Palette.textSecondary))
            .accessibilityLabel(t("Copy diagnostics"))

            Spacer(minLength: 0)

            Button(t("Done")) {
                NSApp?.keyWindow?.close()
            }
            .buttonStyle(AccentButtonStyle(compact: true))
            .keyboardShortcut(.defaultAction)
        }
    }

    private func copyDiagnostics() {
        let text = """
        AirScan \(AppInfo.version) (\(AppInfo.build))
        macOS \(platform.version) \(platform.build.isEmpty ? "" : "(\(platform.build))")
        Wi-Fi interface: \(interfaceName)
        CoreWLAN: available (framework \(AppInfo.coreWLANVersion))
        Scan permission: granted per app; Location gates network names
        """

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}
