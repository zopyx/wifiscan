import SwiftUI
import AppKit
import AirScanCore

// MARK: - Inspector

/// Right-hand detail panel. Fixed 306 pt wide, dark, own subtle surface.
private enum HistoryWindow { case all, recent }

struct InspectorView: View {
    var model: AppModel
    @State private var historyWindow: HistoryWindow = .all
    @State private var showHistoryData = false


    private var network: WiFiNetwork? { model.selected }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()

            if let network {
                MaybeScroll {
                    VStack(alignment: .leading, spacing: 12) {
                        identity(network)
                        signalCard(network)
                        historyCard(network)
                        detailsCard(network)
                    }
                    .padding(.horizontal, 13)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                }

                copyBar(network)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(panelBackground)
    }

    // MARK: Chrome

    private var panelBackground: some View {
        ZStack {
            Palette.ink
            LinearGradient(
                colors: [Palette.wash(0.030), .clear],
                startPoint: .top,
                endPoint: .center
            )
            RadialGradient(
                colors: [Palette.cyan.opacity(0.055), .clear],
                center: UnitPoint(x: 0.86, y: -0.04),
                startRadius: 2,
                endRadius: 240
            )
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Inspector")
                .scalableFont(9.5, .semibold)
                .textCase(.uppercase)
                .kerning(1.1)
                .foregroundStyle(Palette.textTertiary)

            Spacer(minLength: 4)

            Button {
                model.inspectorVisible = false
            } label: {
                Image(systemName: "xmark")
                    .scalableFont(9, .bold)
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Palette.wash(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t("Hide inspector (⌘I)"))
        }
        .padding(.horizontal, 13)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Palette.cyan.opacity(0.08))
                    .frame(width: 66, height: 66)
                Circle()
                    .strokeBorder(Palette.cyan.opacity(0.18), lineWidth: 1)
                    .frame(width: 66, height: 66)
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .scalableFont(23, .light)
                    .foregroundStyle(Palette.cyan.opacity(0.9))
            }

            Text("No network selected")
                .scalableFont(14, .semibold, design: .rounded)
                .foregroundStyle(Palette.text)

            Text("Pick a row to inspect channel, security and signal history.")
                .scalableFont(11, .medium)
                .foregroundStyle(Palette.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 208)

            if let name = model.lastSelectedName {
                lastSeenNote(name: name)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 18)
    }

    /// Explains why the inspector emptied out after a scan: the selected
    /// access point was not in the last sweep.
    private func lastSeenNote(name: String) -> some View {
        VStack(spacing: 2) {
            Text(t("Not seen in the last scan"))
                .scalableFont(10.5, .semibold)
                .foregroundStyle(Palette.textSecondary)
            Text(name)
                .scalableFont(11.5, .semibold)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("\(t("last seen")) \(lastSeenText)")
                .scalableFont(9.5, .medium, design: .monospaced)
                .foregroundStyle(Palette.textTertiary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: 220)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Palette.wash(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Palette.hairlineSoft, lineWidth: 1)
        )
    }

    private var lastSeenText: String {
        let date = model.lastSelectedLastSeen ?? Date()
        return Self.stampFormatter.string(from: date)
    }

    @MainActor
    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    // MARK: Identity

    private func identity(_ network: WiFiNetwork) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(t(network.displayName))
                .scalableFont(16, .semibold, design: .rounded)
                .foregroundStyle(network.isHidden ? Palette.textSecondary : Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)

            HStack(spacing: 6) {
                BandPill(band: network.band)

                if network.id == model.connectedID {
                    ConnectedChip()
                }

                if network.isHidden {
                    Text("HIDDEN")
                        .scalableFont(8.5, .bold)
                        .kerning(0.4)
                        .foregroundStyle(Palette.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Palette.amber.opacity(0.12)))
                        .overlay(Capsule().strokeBorder(Palette.amber.opacity(0.22), lineWidth: 0.8))
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 5) {
                Text(network.vendor ?? (network.nameUnavailable ? t("Name withheld by macOS") : t("Unknown vendor")))
                    .lineLimit(1)
                if !network.phy.isEmpty {
                    Text("·")
                    Text("802.11\(network.phy)")
                        .monospacedDigit()
                }
            }
            .scalableFont(10.5, .medium)
            .foregroundStyle(Palette.textTertiary)
        }
    }

    // MARK: Signal

    private func signalCard(_ network: WiFiNetwork) -> some View {
        let tint = Palette.signalColor(network.rssi)

        return GlassCard(padding: 13) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(signalValue(network.rssi))
                                .scalableFont(34, .bold, design: .rounded)
                                .monospacedDigit()
                                .foregroundStyle(tint)
                            Text(signalUnit(network.rssi))
                                .scalableFont(11, .semibold)
                                .foregroundStyle(Palette.textSecondary)
                        }
                        Text(t(network.signalLabel))
                            .scalableFont(11, .semibold)
                            .foregroundStyle(tint.opacity(0.92))
                    }

                    Spacer(minLength: 0)

                    VStack(alignment: .trailing, spacing: 6) {
                        SignalBars(rssi: network.rssi, height: 22)
                        Text("\(network.signalBars) of 4")
                            .scalableFont(9, .medium, design: .monospaced)
                            .foregroundStyle(Palette.textTertiary)
                    }
                    .padding(.top, 2)
                }

                HStack(spacing: 8) {
                    Text("Quality")
                        .scalableFont(9.5, .semibold)
                        .foregroundStyle(Palette.textTertiary)
                    QualityBar(fraction: CGFloat(network.signalQuality) / 100, tint: tint)
                    Text("\(network.signalQuality)%")
                        .scalableFont(10, .semibold, design: .monospaced)
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 31, alignment: .trailing)
                }

                HStack(spacing: 5) {
                    Image(systemName: "waveform.path.ecg")
                        .scalableFont(8.5, .semibold)
                    Text(network.snr.map { "\($0) dB SNR" } ?? t("SNR unavailable"))
                    Spacer(minLength: 0)
                    if network.noise < 0 {
                        Text("noise \(network.noise) dBm")
                    }
                }
                .scalableFont(9.5, .medium, design: .monospaced)
                .foregroundStyle(Palette.textTertiary)
            }
        }
    }

    // MARK: History

    private func trendText(_ summary: SignalSummary.Result) -> String {
        let window = summary.windowSeconds >= 120
            ? "\(Int((summary.windowSeconds / 60).rounded())) min"
            : "\(Int(summary.windowSeconds.rounded())) s"
        let verb: String
        let delta: String
        switch summary.trend {
        case .fell(let db): verb = t("Signal fell"); delta = "\(db) dB"
        case .rose(let db): verb = t("Signal rose"); delta = "\(db) dB"
        case .steady: verb = t("Signal steady"); delta = ""
        }
        let tail = "\(t("over the last")) \(window)"
        return delta.isEmpty ? "\(verb) (\(tail))" : "\(verb) \(delta) (\(tail))"
    }

    private func trendTint(_ trend: SignalSummary.Trend) -> Color {
        switch trend {
        case .fell: return Palette.amber
        case .rose: return Palette.mint
        case .steady: return Palette.textTertiary
        }
    }

    private func shownSamples(_ samples: [SignalSample]) -> [SignalSample] {
        guard historyWindow == .recent, let last = samples.map(\.time).max() else { return samples }
        let cutoff = last.addingTimeInterval(-120)
        let filtered = samples.filter { $0.time >= cutoff }
        return filtered.count >= 2 ? filtered : samples
    }

    /// Keyboard- and VoiceOver-readable view of the same samples the sparkline draws.
    private func historyDataTable(_ samples: [SignalSample]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(samples.reversed()) { sample in
                    HStack(spacing: 8) {
                        Text(Self.stampFormatter.string(from: sample.time))
                        Text("\(sample.rssi) dBm")
                            .foregroundStyle(Palette.signalColor(sample.rssi))
                        Spacer(minLength: 0)
                        if sample.noise < 0 {
                            Text("noise \(sample.noise)")
                                .foregroundStyle(Palette.textTertiary)
                        }
                    }
                    .scalableFont(9.5, .medium, design: .monospaced)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }

    private func miniChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scalableFont(9, .semibold)
                .foregroundStyle(selected ? Palette.ink : Palette.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(selected ? Palette.cyan : Palette.wash(0.06))
                )
                .overlay(Capsule().strokeBorder(selected ? Palette.wash(0.25) : Palette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func historyCard(_ network: WiFiNetwork) -> some View {
        let samples = model.history.samples(for: network.id)

        return GlassCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Signal history")
                        .scalableFont(9.5, .semibold)
                        .textCase(.uppercase)
                        .kerning(0.8)
                        .foregroundStyle(Palette.textTertiary)
                    Spacer(minLength: 0)
                    Text(historySummary(samples))
                        .scalableFont(9, .medium, design: .monospaced)
                        .foregroundStyle(Palette.textTertiary.opacity(0.9))
                }

                if samples.count >= 2 {
                    let shown = shownSamples(samples)
                    HStack(spacing: 6) {
                        miniChip(t("All"), selected: historyWindow == .all) { historyWindow = .all }
                        miniChip(t("Last 2 min"), selected: historyWindow == .recent) { historyWindow = .recent }
                        Spacer(minLength: 0)
                        miniChip(showHistoryData ? t("Show chart") : t("Show data"), selected: showHistoryData) {
                            showHistoryData.toggle()
                        }
                    }
                    if showHistoryData {
                        historyDataTable(shown)
                            .frame(height: 86)
                    } else {
                        InspectorSparkline(samples: shown)
                            .frame(height: 86)
                        HStack {
                            Text(Self.stampFormatter.string(from: shown.first?.time ?? Date()))
                            Spacer()
                            Text(Self.stampFormatter.string(from: shown.last?.time ?? Date()))
                        }
                        .scalableFont(8.5, .medium, design: .monospaced)
                        .foregroundStyle(Palette.textTertiary)
                    }

                    if let record = model.history.record(for: network.id) {
                        if let summary = SignalSummary.summarize(record.samples) {
                            Text(trendText(summary))
                                .scalableFont(10.5, .semibold)
                                .foregroundStyle(trendTint(summary.trend))
                        }
                        historyStats(record)
                    }
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "waveform.path.ecg")
                            .scalableFont(15, .light)
                            .foregroundStyle(Palette.textTertiary.opacity(0.75))
                        Text("History builds up as the scans repeat")
                            .scalableFont(10.5, .medium)
                            .foregroundStyle(Palette.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 86)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Palette.wash(0.018))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                Palette.hairlineSoft,
                                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                            )
                    )
                }
            }
        }
    }

    private func historyStats(_ record: NetworkRecord) -> some View {
        HStack(spacing: 0) {
            statCell(t("Avg"), rssiValue(record.averageRSSI), tint: Palette.signalColor(record.averageRSSI))
            statDivider
            statCell(t("Low"), rssiValue(record.minRSSI), tint: Palette.textSecondary)
            statDivider
            statCell(t("High"), rssiValue(record.maxRSSI), tint: Palette.textSecondary)
        }
        .padding(.top, 3)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Palette.wash(0.055))
            .frame(width: 1, height: 17)
    }

    private func statCell(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(spacing: 1) {
            Text(label)
                .scalableFont(8, .semibold)
                .textCase(.uppercase)
                .kerning(0.5)
                .foregroundStyle(Palette.textTertiary.opacity(0.85))
            Text(value)
                .scalableFont(10, .semibold, design: .monospaced)
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity)
    }

    private func rssiValue(_ value: Int) -> String {
        "\(value < 0 ? "−" : "")\(abs(value))"
    }

    private func historySummary(_ samples: [SignalSample]) -> String {
        guard let first = samples.first, let last = samples.last else { return "no samples" }
        if samples.count == 1 { return "1 sample" }
        let span = max(0, last.time.timeIntervalSince(first.time))
        return "\(samples.count) samples · \(spanText(span))"
    }

    private func spanText(_ seconds: TimeInterval) -> String {
        if seconds < 90 { return "\(Int(seconds.rounded()))s" }
        if seconds < 5_400 { return "\(Int((seconds / 60).rounded())) min" }
        return String(format: "%.1f h", seconds / 3_600)
    }

    // MARK: Details

    private func detailsCard(_ network: WiFiNetwork) -> some View {
        let record = model.history.record(for: network.id)
        let rows: [(String, String, Text.TruncationMode)] = [
            (t("Channel"), channelText(network), .tail),
            (t("Frequency"), network.band != .unknown && network.channel > 0 ? network.frequencyLabel : "—", .tail),
            (t("Width"), network.widthMHz > 0 ? network.widthLabel : "—", .tail),
            (t("Security"), network.security.label, .tail),
            (t("PHY"), network.phy.isEmpty ? "—" : "802.11\(network.phy)", .tail),
            (t("BSSID"), network.bssid ?? "—", .middle),
            (t("Vendor"), network.vendor ?? t("Unknown vendor"), .tail),
            (t("Beacon"), network.beaconInterval > 0 ? "\(network.beaconInterval) ms" : "—", .tail),
            (t("Country"), network.countryCode ?? "—", .tail),
            (t("First seen"), record.map { relativeTime($0.firstSeen) } ?? "—", .tail),
            (t("Last seen"), record.map { relativeTime($0.lastSeen) } ?? "—", .tail),
            (t("Scans"), record.map { "\($0.scans)" } ?? "—", .tail),
        ]

        return GlassCard(padding: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Details")
                    .scalableFont(9.5, .semibold)
                    .textCase(.uppercase)
                    .kerning(0.8)
                    .foregroundStyle(Palette.textTertiary)
                    .padding(.bottom, 7)

                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    InspectorDetailRow(label: row.0, value: row.1, truncation: row.2)
                    if index < rows.count - 1 {
                        Rectangle()
                            .fill(Palette.wash(0.04))
                            .frame(height: 1)
                    }
                }
            }
        }
    }

    // MARK: Copy bar

    private func copyBar(_ network: WiFiNetwork) -> some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 8) {
                Button {
                    copy(network.displayName, toast: t("Copied name to the clipboard"))
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.doc")
                            .scalableFont(9.5, .semibold)
                        Text("Copy name")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle(tint: Palette.textSecondary, horizontal: 6, vertical: 5))

                Button {
                    guard let bssid = network.bssid else { return }
                    copy(bssid, toast: t("Copied BSSID to the clipboard"))
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "number")
                            .scalableFont(9.5, .semibold)
                        Text("Copy BSSID")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle(
                    tint: network.bssid == nil ? Palette.textTertiary.opacity(0.7) : Palette.textSecondary,
                    horizontal: 6,
                    vertical: 5
                ))
                .disabled(network.bssid == nil)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
        }
        .background(Palette.wash(0.02))
    }

    private func copy(_ value: String, toast: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        model.showToast(toast)
    }

    // MARK: Formatting

    private func rssiText(_ rssi: Int) -> String {
        guard rssi < 0 else { return "—" }
        return "−\(abs(rssi))"
    }

    private func channelText(_ network: WiFiNetwork) -> String {
        guard network.channel > 0 else { return "—" }
        guard network.band != .unknown else { return "\(network.channel)" }
        return "\(network.channel) · \(network.band.title)"
    }

    private func relativeTime(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        switch seconds {
        case ..<5: return t("just now")
        case ..<60: return String(format: t("%@ ago"), "\(seconds) s")
        case ..<3_600: return String(format: t("%@ ago"), "\(seconds / 60) \(t("min"))")
        case ..<86_400: return String(format: t("%@ ago"), "\(seconds / 3_600) \(t("h"))")
        default: return String(format: t("%@ ago"), "\(seconds / 86_400) \(t("d"))")
        }
    }
}

// MARK: - Connected chip

private struct ConnectedChip: View {
    var body: some View {
        HStack(spacing: 3.5) {
            Circle()
                .fill(Palette.mint)
                .frame(width: 4.5, height: 4.5)
            Text("Connected")
                .scalableFont(9, .bold)
        }
        .foregroundStyle(Palette.mint)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(Palette.mint.opacity(0.12)))
        .overlay(Capsule().strokeBorder(Palette.mint.opacity(0.26), lineWidth: 0.8))
        .fixedSize()
    }
}

// MARK: - Quality bar

private struct QualityBar: View {
    var fraction: CGFloat
    var tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.wash(0.10))
                Capsule()
                    .fill(LinearGradient(
                        colors: [tint, Palette.mint],
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                    .frame(width: max(5, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 6)
    }
}

// MARK: - Detail row

private struct InspectorDetailRow: View {
    var label: String
    var value: String
    var truncation: Text.TruncationMode = .tail

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .scalableFont(10.5, .medium)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 6)
            Text(value)
                .scalableFont(10.5, .medium, design: .monospaced)
                .monospacedDigit()
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(truncation)
        }
        .frame(height: 18)
    }
}

// MARK: - Sparkline

/// Canvas-only chart: ImageRenderer-safe, no AppKit controls involved.
private struct InspectorSparkline: View {
    var samples: [SignalSample]

    private let leadingGutter: CGFloat = 24
    private let trailingGutter: CGFloat = 2
    private let verticalInset: CGFloat = 7

    var body: some View {
        Canvas { context, size in
            let plot = CGRect(
                x: leadingGutter,
                y: verticalInset,
                width: max(1, size.width - leadingGutter - trailingGutter),
                height: max(1, size.height - verticalInset * 2)
            )
            guard plot.width > 8, plot.height > 8 else { return }

            let values = samples.map { Double($0.rssi) }
            guard let rawMin = values.min(), let rawMax = values.max() else { return }

            var low = rawMin
            var high = rawMax
            if high - low < 8 {
                let mid = (high + low) / 2
                low = mid - 4
                high = mid + 4
            }
            low -= 2.5
            high += 2.5

            let noise = samples.compactMap { $0.noise < 0 ? Double($0.noise) : nil }.min()
            var noiseOffScale = false
            if let noise {
                if noise >= low - 26 {
                    low = min(low, noise - 2)
                } else {
                    noiseOffScale = true
                }
            }

            func y(_ value: Double) -> CGFloat {
                let clamped = min(high, max(low, value))
                let fraction = (clamped - low) / (high - low)
                return plot.minY + CGFloat(1 - fraction) * plot.height
            }

            func x(_ index: Int) -> CGFloat {
                guard samples.count > 1 else { return plot.midX }
                return plot.minX + CGFloat(index) / CGFloat(samples.count - 1) * plot.width
            }

            // Level guides at the real extremes
            for level in [rawMax, rawMin] {
                var guide = Path()
                guide.move(to: CGPoint(x: plot.minX, y: y(level)))
                guide.addLine(to: CGPoint(x: plot.maxX, y: y(level)))
                context.stroke(
                    guide,
                    with: .color(Palette.wash(0.055)),
                    style: StrokeStyle(lineWidth: 1, dash: [2, 3])
                )
            }

            // Noise floor
            if let noise {
                let noiseY = noiseOffScale ? plot.maxY - 0.5 : y(noise)
                var floor = Path()
                floor.move(to: CGPoint(x: plot.minX, y: noiseY))
                floor.addLine(to: CGPoint(x: plot.maxX, y: noiseY))
                context.stroke(
                    floor,
                    with: .color(Palette.wash(0.20)),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                )

                // Canvas needs a real Text, not a modified view; chart annotation
                // labels stay at their fixed size.
                let floorLabel = Text("noise −\(Int(abs(noise)))")
                    .font(.mono(7.5, .medium))
                    .foregroundColor(Palette.wash(0.30))
                context.draw(
                    floorLabel,
                    at: CGPoint(x: plot.maxX - 2, y: noiseY - 5),
                    anchor: .bottomTrailing
                )
            }

            // Area
            var area = Path()
            area.move(to: CGPoint(x: plot.minX, y: plot.maxY))
            for (index, value) in values.enumerated() {
                area.addLine(to: CGPoint(x: x(index), y: y(value)))
            }
            area.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
            area.closeSubpath()

            context.fill(area, with: .linearGradient(
                Gradient(colors: [Palette.cyan.opacity(0.35), Palette.cyan.opacity(0.02)]),
                startPoint: CGPoint(x: 0, y: plot.minY),
                endPoint: CGPoint(x: 0, y: plot.maxY)
            ))

            // Line
            var line = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: x(index), y: y(value))
                if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            context.stroke(
                line,
                with: .linearGradient(
                    Gradient(colors: [Palette.cyan, Palette.mint]),
                    startPoint: CGPoint(x: plot.minX, y: 0),
                    endPoint: CGPoint(x: plot.maxX, y: 0)
                ),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )

            // Head marker
            if let last = values.last {
                let head = CGPoint(x: plot.maxX, y: y(last))
                context.fill(
                    Path(ellipseIn: CGRect(x: head.x - 5, y: head.y - 5, width: 10, height: 10)),
                    with: .color(Palette.mint.opacity(0.18))
                )
                context.fill(
                    Path(ellipseIn: CGRect(x: head.x - 2.5, y: head.y - 2.5, width: 5, height: 5)),
                    with: .color(Palette.mint)
                )
            }

            // dBm gutter labels
            for level in [rawMax, rawMin] {
                let label = Text(axisLabel(level))
                    .font(.mono(8, .medium))
                    .foregroundColor(Palette.wash(0.38))
                context.draw(
                    label,
                    at: CGPoint(x: plot.minX - 5, y: y(level)),
                    anchor: .trailing
                )
            }
        }
    }

    private func axisLabel(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded < 0 ? "−\(abs(rounded))" : "\(rounded)"
    }
}
