import SwiftUI
import AirScanCore

struct SidebarView: View {
    var model: AppModel
    var onAbout: () -> Void

    @Environment(\.textScale) private var textScale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.horizontal, 16)
                .padding(.top, 40)
                .padding(.bottom, 18)

            nav
                .padding(.horizontal, 10)

            scanButton
                .padding(.horizontal, 12)
                .padding(.top, 12)

            Divider()
                .overlay(Palette.hairlineSoft)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

            glance
                .padding(.horizontal, 16)

            Spacer(minLength: 12)

            connectedCard
                .padding(.horizontal, 12)
                .padding(.bottom, 10)

            statusFooter
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

            aboutButton
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
        }
        .frame(width: Metrics.sidebarWidth * max(1, textScale))
        .background(
            ZStack {
                Rectangle().fill(Palette.ink.opacity(0.55))
                LinearGradient(
                    colors: [Palette.wash(0.055), Palette.wash(0.012)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        )
        .overlay(alignment: .trailing) {
            Hairline(vertical: true)
        }
    }

    // MARK: Brand

    private var brand: some View {
        HStack(spacing: 10) {
            AppMark(size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(AppInfo.name)
                    .scalableFont(19, .bold, design: .rounded)
                    .foregroundStyle(Palette.text)
                Text(t("Wi-Fi scanner"))
                    .scalableFont(12, .medium)
                    .foregroundStyle(Palette.textTertiary)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Navigation

    private var nav: some View {
        VStack(spacing: 3) {
            ForEach(AppSection.allCases) { section in
                NavRow(
                    section: section,
                    isSelected: model.section == section,
                    badge: badge(for: section)
                ) {
                    model.section = section
                    if section == .networks { model.selectFirstVisibleIfNeeded() }
                }
            }
        }
    }

    private func badge(for section: AppSection) -> String? {
        switch section {
        case .networks: return model.networks.isEmpty ? nil : "\(model.networks.count)"
        case .channels, .speedTest, .after: return nil
        }
    }

    // MARK: At a glance

    private var glance: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("At a glance"))
                .scalableFont(11, .semibold)
                .foregroundStyle(Palette.textTertiary)
                .textCase(.uppercase)
                .kerning(0.8)

            VStack(spacing: 6) {
                ForEach([WiFiBand.band24, .band5, .band6], id: \.self) { band in
                    bandRow(band)
                }
            }
        }
    }

    private func bandRow(_ band: WiFiBand) -> some View {
        let count = model.bandCounts[band] ?? 0
        let total = max(1, model.networks.count)
        return HStack(spacing: 8) {
            Text(band == .unknown ? "?" : band.short)
                .scalableFont(10.5, .bold, design: .rounded)
                .foregroundStyle(Palette.bandColor(band))
                .frame(width: 24, alignment: .leading)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.wash(0.07))
                    Capsule()
                        .fill(Palette.bandColor(band).opacity(0.85))
                        .frame(width: max(3, proxy.size.width * CGFloat(count) / CGFloat(total)))
                }
            }
            .frame(height: 5)

            Text("\(count)")
                .scalableFont(12, .semibold, design: .monospaced)
                .foregroundStyle(count > 0 ? Palette.textSecondary : Palette.textTertiary)
                .frame(width: 18, alignment: .trailing)
        }
        .frame(height: 14)
    }

    // MARK: Connected

    private var connectedCard: some View {
        let info = model.interface
        let connected = model.connectedNetwork
        let ssid = connected.map { t($0.displayName) } ?? info.ssid
        let rssi = connected?.rssi ?? info.rssi
        let channel = connected?.channel ?? info.channel
        let band = connected?.band ?? info.band
        let unresolved = info.name == "—"

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Circle()
                    .fill(unresolved ? Palette.textTertiary : (info.powerOn ? Palette.mint : Palette.rose))
                    .frame(width: 6, height: 6)
                Text(t(unresolved ? t("CHECKING WI-FI") : (info.powerOn ? t("CONNECTED") : t("WI-FI OFF"))))
                    .scalableFont(10, .bold)
                    .foregroundStyle(unresolved ? Palette.textTertiary : (info.powerOn ? Palette.mint : Palette.rose))
                    .kerning(0.9)
                Spacer(minLength: 0)
                if info.channel > 0 {
                    BandPill(band: band, compact: true)
                }
            }

            Text(ssid ?? (model.namesRedacted ? t("Name hidden") : (unresolved ? "—" : t("Not connected"))))
                .scalableFont(14.5, .semibold)
                .foregroundStyle(Palette.text)
                .lineLimit(1)

            HStack(spacing: 8) {
                SignalBars(rssi: rssi, height: 11)
                Text(signalText(rssi))
                    .scalableFont(12, .medium, design: .monospaced)
                    .foregroundStyle(Palette.textSecondary)
                Spacer(minLength: 0)
                Text(info.channel > 0 ? "ch \(channel)" : "—")
                    .scalableFont(12, .medium, design: .monospaced)
                    .foregroundStyle(Palette.textTertiary)
            }

            if info.transmitRate > 0 {
                Text("\(Int(info.transmitRate)) Mbps · \(info.phy ?? "—")")
                    .scalableFont(12, .medium)
                    .foregroundStyle(Palette.textTertiary)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.wash(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
    }

    // MARK: Scan

    /// Primary action of the whole app: sits right under the navigation, full
    /// width, gradient fill and glow so it reads as the one button to press.
    private var scanButton: some View {
        Button {
            Task { await model.scan() }
        } label: {
            HStack(spacing: 7) {
                if model.isScanning {
                    SpinnerView(size: 12, color: Palette.ink)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .scalableFont(13, .bold)
                }
                Text(t(model.isScanning ? t("Scanning…") : t("Scan now")))
                    .scalableFont(13.5, .bold, design: .rounded)
                Spacer(minLength: 0)
                Text("⌘R")
                    .scalableFont(11, .semibold)
                    .opacity(0.6)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.cyan, Palette.mint],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
            )
            .shadow(color: Palette.cyan.opacity(model.isScanning ? 0.15 : 0.35), radius: 10, x: 0, y: 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isScanning)
        .opacity(model.isScanning ? 0.78 : 1)
    }

    private var statusFooter: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(model.statusLine)
                .scalableFont(12, .medium)
                .foregroundStyle(Palette.textTertiary)
                .lineLimit(1)
            if let last = model.lastScan {
                Text("Scanned \(Self.timeFormatter.string(from: last))")
                    .scalableFont(12, .medium)
                    .foregroundStyle(Palette.textTertiary.opacity(0.75))
            }
        }
    }

    private var aboutButton: some View {
        Button(action: onAbout) {
            HStack(spacing: 7) {
                Image(systemName: "info.circle")
                    .scalableFont(12.5, .semibold)
                Text("About \(AppInfo.name)")
                    .scalableFont(12.5, .medium)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}

// MARK: - Nav row

private struct NavRow: View {
    var section: AppSection
    var isSelected: Bool
    var badge: String?
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: section.symbol)
                    .scalableFont(13.5, .semibold)
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? Palette.cyan : Palette.textSecondary)
                Text(t(section.title))
                    .scalableFont(14, isSelected ? .semibold : .medium)
                    .foregroundStyle(isSelected ? Palette.text : Palette.textSecondary)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .scalableFont(11.5, .semibold, design: .monospaced)
                        .foregroundStyle(isSelected ? Palette.cyan : Palette.textTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Palette.wash(isSelected ? 0.10 : 0.05)))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Palette.wash(0.085)
                          : (hovering ? Palette.wash(0.04) : Color.clear))
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Palette.accentGradient)
                        .frame(width: 2.5, height: 16)
                        .offset(x: -2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Spinner

struct SpinnerView: View {
    var size: CGFloat = 14
    var color: Color = Palette.cyan

    var body: some View {
        Circle()
            .trim(from: 0.12, to: 0.85)
            .stroke(color, style: StrokeStyle(lineWidth: max(1.5, size * 0.14), lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(-90))
    }
}

// MARK: - App mark

struct AppMark: View {
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.141, green: 0.243, blue: 0.588),
                             Color(red: 0.043, green: 0.478, blue: 0.573)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .strokeBorder(Palette.wash(0.20), lineWidth: 0.8)
            WifiGlyph()
                .stroke(Color.white, style: StrokeStyle(lineWidth: size * 0.062, lineCap: .round))
                .frame(width: size * 0.56, height: size * 0.44)
                .offset(y: size * 0.02)
        }
        .frame(width: size, height: size)
        .shadow(color: Palette.cyan.opacity(0.35), radius: size * 0.22, y: size * 0.06)
    }
}

/// Three arcs plus a dot — the Wi-Fi mark, drawn as a path so it scales exactly.
///
/// The arcs are cubic Béziers, not `addArc`: SwiftUI's `clockwise` flag flips
/// with the y-down coordinate space, and picking the wrong side sweeps 264°
/// instead of 96° — which renders as a filled blob at small sizes.
struct WifiGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.maxY)
        let radii: [CGFloat] = [rect.width * 0.48, rect.width * 0.32, rect.width * 0.17]

        let start = 222.0 * Double.pi / 180
        let end = 318.0 * Double.pi / 180
        let k = 4.0 / 3.0 * tan((end - start) / 4)

        for radius in radii {
            let r = Double(radius)
            let p1 = CGPoint(x: Double(center.x) + r * cos(start), y: Double(center.y) + r * sin(start))
            let p2 = CGPoint(x: Double(center.x) + r * cos(end), y: Double(center.y) + r * sin(end))
            let c1 = CGPoint(x: Double(p1.x) - k * r * sin(start), y: Double(p1.y) + k * r * cos(start))
            let c2 = CGPoint(x: Double(p2.x) + k * r * sin(end), y: Double(p2.y) - k * r * cos(end))
            path.move(to: p1)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }

        let dotRadius = max(1.2, rect.width * 0.044)
        path.addEllipse(in: CGRect(
            x: center.x - dotRadius,
            y: center.y - dotRadius * 2.1,
            width: dotRadius * 2,
            height: dotRadius * 2
        ))
        return path
    }
}
