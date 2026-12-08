import SwiftUI
import AirScanCore

// MARK: - Palette

enum Palette {
    // Ink
    static let ink = Color(red: 0.043, green: 0.055, blue: 0.082)        // #0B0E15
    static let inkDeep = Color(red: 0.027, green: 0.035, blue: 0.055)    // #07090E
    static let inkRaised = Color(red: 0.078, green: 0.098, blue: 0.145)  // #141925

    // Text
    static let text = Color(red: 0.949, green: 0.965, blue: 0.988)
    static let textSecondary = Color(red: 0.639, green: 0.682, blue: 0.757)
    static let textTertiary = Color(red: 0.447, green: 0.490, blue: 0.565)

    // Accents
    static let cyan = Color(red: 0.133, green: 0.827, blue: 0.933)       // #22D3EE
    static let indigo = Color(red: 0.388, green: 0.400, blue: 0.945)     // #6366F1
    static let mint = Color(red: 0.204, green: 0.827, blue: 0.600)       // #34D399
    static let violet = Color(red: 0.655, green: 0.545, blue: 0.980)     // #A78BFA
    static let amber = Color(red: 0.984, green: 0.749, blue: 0.141)      // #FBBF24
    static let orange = Color(red: 0.984, green: 0.573, blue: 0.235)     // #FB923C
    static let rose = Color(red: 0.984, green: 0.443, blue: 0.522)       // #FB7185

    // Surfaces
    static let surface = Color.white.opacity(0.045)
    static let surfaceStrong = Color.white.opacity(0.075)
    static let surfaceHover = Color.white.opacity(0.065)
    static let hairline = Color.white.opacity(0.085)
    static let hairlineSoft = Color.white.opacity(0.05)

    static let accentGradient = LinearGradient(
        colors: [cyan, indigo],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let warmGradient = LinearGradient(
        colors: [mint, cyan],
        startPoint: .leading,
        endPoint: .trailing
    )

    static func bandColor(_ band: WiFiBand) -> Color {
        switch band {
        case .band24: return amber
        case .band5: return cyan
        case .band6: return violet
        case .unknown: return textTertiary
        }
    }

    static func signalColor(_ rssi: Int) -> Color {
        switch rssi {
        case (-55)...: return mint
        case -65 ..< -55: return Color(red: 0.639, green: 0.902, blue: 0.208) // lime
        case -75 ..< -65: return amber
        case -85 ..< -75: return orange
        default: return rose
        }
    }

    static func loadColor(_ load: Double) -> Color {
        switch load {
        case ..<0.35: return mint
        case ..<0.75: return amber
        case ..<1.4: return orange
        default: return rose
        }
    }
}

// MARK: - Metrics

enum Metrics {
    static let sidebarWidth: CGFloat = 238
    static let inspectorWidth: CGFloat = 306
    static let rowHeight: CGFloat = 54
    static let corner: CGFloat = 14
    static let cornerSmall: CGFloat = 9

    static let columnSignal: CGFloat = 74
    static let columnBand: CGFloat = 46
    static let columnChannel: CGFloat = 88
    static let columnSecurity: CGFloat = 140
    static let columnQuality: CGFloat = 74
}

// MARK: - Typography

extension Font {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static let rowTitle = Font.system(size: 13.5, weight: .semibold)
    static let rowSubtitle = Font.system(size: 11, weight: .medium)
    static let columnHeader = Font.system(size: 10, weight: .semibold)
    static let caption = Font.system(size: 11, weight: .medium)
    static let sectionTitle = Font.system(size: 12, weight: .semibold)
}

// MARK: - Background

struct AppBackground: View {
    var body: some View {
        ZStack {
            Palette.inkDeep
            LinearGradient(
                colors: [Color(red: 0.055, green: 0.078, blue: 0.129),
                         Palette.inkDeep,
                         Color(red: 0.031, green: 0.043, blue: 0.071)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Palette.indigo.opacity(0.30), .clear],
                center: UnitPoint(x: 0.14, y: -0.08),
                startRadius: 20,
                endRadius: 620
            )
            RadialGradient(
                colors: [Palette.cyan.opacity(0.16), .clear],
                center: UnitPoint(x: 0.92, y: 0.05),
                startRadius: 10,
                endRadius: 520
            )
            RadialGradient(
                colors: [Palette.violet.opacity(0.12), .clear],
                center: UnitPoint(x: 0.65, y: 1.05),
                startRadius: 10,
                endRadius: 480
            )
        }
        .ignoresSafeArea()
    }
}

/// A hairline that reads as a real divider in both directions.
struct Hairline: View {
    var vertical: Bool = false
    var body: some View {
        Rectangle()
            .fill(Palette.hairline)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

// MARK: - Cards

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 14
    var corner: CGFloat = Metrics.corner
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.065), Color.white.opacity(0.028)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
    }
}

// MARK: - Snapshot mode

private struct SnapshotModeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var snapshotMode: Bool {
        get { self[SnapshotModeKey.self] }
        set { self[SnapshotModeKey.self] = newValue }
    }
}

/// ScrollView in the app, plain stack while rendering to PNG.
struct MaybeScroll<Content: View>: View {
    @Environment(\.snapshotMode) private var snapshot
    var axes: Axis.Set = .vertical
    @ViewBuilder var content: Content

    var body: some View {
        if snapshot {
            // A plain stack, because ImageRenderer draws nothing inside a
            // ScrollView. The caller caps how many rows it feeds in.
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        } else {
            ScrollView(axes) { content }
                .scrollIndicators(.never)
        }
    }
}

private struct SnapshotRowLimitKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

extension EnvironmentValues {
    /// While rendering, lists are truncated to what a real window shows instead
    /// of overflowing the frame.
    var snapshotRowLimit: Int? {
        get { self[SnapshotRowLimitKey.self] }
        set { self[SnapshotRowLimitKey.self] = newValue }
    }
}

// MARK: - Button styles

struct GhostButtonStyle: ButtonStyle {
    var tint: Color = Palette.text
    var horizontal: CGFloat = 10
    var vertical: CGFloat = 6

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, horizontal)
            .padding(.vertical, vertical)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
    }
}

struct AccentButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(Color(red: 0.02, green: 0.05, blue: 0.09))
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 10)
            .background(
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .fill(Palette.accentGradient)
                    .opacity(configuration.isPressed ? 0.82 : 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
            )
            .shadow(color: Palette.cyan.opacity(configuration.isPressed ? 0.15 : 0.30), radius: 12, y: 4)
            .contentShape(Rectangle())
    }
}

// MARK: - Micro components

struct SignalBars: View {
    var rssi: Int
    var bars = 4
    var height: CGFloat = 16
    var lit: Int { SignalScale.bars(for: rssi) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<bars, id: \.self) { index in
                let isLit = index < lit
                RoundedRectangle(cornerRadius: 1.4, style: .continuous)
                    .fill(isLit ? Palette.signalColor(rssi) : Color.white.opacity(0.13))
                    .frame(width: 4, height: height * barHeight(index))
            }
        }
        .frame(height: height, alignment: .bottom)
    }

    private func barHeight(_ index: Int) -> CGFloat {
        let steps: [CGFloat] = [0.38, 0.56, 0.78, 1.0]
        return steps[min(index, steps.count - 1)]
    }
}

struct BandPill: View {
    var band: WiFiBand
    var compact = false

    var body: some View {
        let color = Palette.bandColor(band)
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(band == .unknown ? "?" : band.short)
                .font(.system(size: compact ? 9.5 : 10.5, weight: .bold, design: .rounded))
        }
        .foregroundStyle(color)
        .padding(.horizontal, compact ? 5 : 7)
        .padding(.vertical, compact ? 2 : 3)
        .background(
            Capsule().fill(color.opacity(0.14))
        )
        .overlay(Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.8))
        .fixedSize()
    }
}

struct SecurityChip: View {
    var security: WiFiSecurity
    var truncates = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
            Text(security.label)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.12)))
        .overlay(Capsule().strokeBorder(color.opacity(0.22), lineWidth: 0.8))
        .fixedSize(horizontal: !truncates, vertical: true)
    }

    private var icon: String {
        switch security.group {
        case .open: return "lock.open"
        case .owe: return "lock.open.rotation"
        case .wep: return "exclamationmark.lock"
        case .enterprise: return "building.2"
        default: return "lock.fill"
        }
    }

    private var color: Color {
        switch security.group {
        case .open: return Palette.rose
        case .owe: return Palette.amber
        case .wep: return Palette.amber
        case .enterprise: return Palette.violet
        default: return Palette.textSecondary
        }
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var detail: String?
    var systemImage: String
    var tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Circle().fill(tint.opacity(0.14)))
                .overlay(Circle().strokeBorder(tint.opacity(0.22), lineWidth: 0.8))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)
                Text(value)
                    .font(.display(15, .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Palette.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.hairlineSoft, lineWidth: 1)
        )
    }
}

/// Chip used for band / quick filters. Rasterises cleanly, unlike a Picker.
struct FilterChip: View {
    var title: String
    var isOn: Bool
    var tint: Color = Palette.cyan
    var systemImage: String?
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { chip }.buttonStyle(.plain)
        } else {
            chip
        }
    }

    private var chip: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 9.5, weight: .bold))
            }
            Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(isOn ? Color(red: 0.03, green: 0.06, blue: 0.10) : Palette.textSecondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .fixedSize(horizontal: true, vertical: false)
        .background(
            Capsule().fill(isOn ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.055)))
        )
        .overlay(
            Capsule().strokeBorder(isOn ? Color.white.opacity(0.28) : Palette.hairline, lineWidth: 1)
        )
        .contentShape(Capsule())
    }
}
