import SwiftUI
import AppKit
import AirScanCore

/// 'Before & After' page: save a baseline of the current connection, move or
/// reconfigure, rescan, and see per-metric changes with flags for comparisons
/// that are not apples to apples (different access point, channel or server).
struct BeforeAfterView: View {
    var model: AppModel

    private var current: SurveyBaseline? { model.baselineCurrentSnapshot() }
    private var comparison: BaselineComparison? { model.baselineComparison }

    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            ContentHeader(
                title: t("Before & After"),
                subtitle: subtitle,
                showsActions: false,
                model: model
            )

            Divider().overlay(Palette.hairlineSoft)

            MaybeScroll {
                VStack(alignment: .leading, spacing: 14) {
                    if let baseline = model.baseline {
                        baselineCard(baseline)
                        if let current, let comparison {
                            flagBanners(baseline: baseline, current: current, comparison: comparison)
                            comparisonCard(baseline: baseline, current: current, comparison: comparison)
                            speedNote
                            actionRow(hasCurrent: true)
                        } else {
                            notConnectedCard
                            speedNote
                            actionRow(hasCurrent: false)
                        }
                    } else {
                        emptyState
                    }
                }
                .padding(20)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private var subtitle: String {
        if let baseline = model.baseline {
            return "\(t("Baseline saved")) \(Self.stampFormatter.string(from: baseline.savedAt))"
        }
        return t("Save a baseline, then compare after moving or changing a setting")
    }

    // MARK: Empty state

    private var emptyState: some View {
        let canSave = current != nil
        return GlassCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Palette.cyan.opacity(0.10))
                            .frame(width: 54, height: 54)
                        Circle()
                            .strokeBorder(Palette.cyan.opacity(0.25), lineWidth: 1)
                            .frame(width: 54, height: 54)
                        Image(systemName: "arrow.left.arrow.right.circle")
                            .scalableFont(23, .light)
                            .foregroundStyle(Palette.cyan)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("Save a baseline for this connection"))
                            .scalableFont(17, .semibold, design: .rounded)
                            .foregroundStyle(Palette.text)
                        Text(t("Move the Mac, change a router setting, or switch access points. Then rescan and compare signal, channel overlap, throughput and latency against this snapshot."))
                            .scalableFont(12, .medium)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        model.saveBaseline()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "bookmark")
                            Text(t("Save baseline"))
                        }
                    }
                    .buttonStyle(AccentButtonStyle())
                    .disabled(!canSave)

                    if !canSave {
                        Text(t("Connect to a Wi-Fi network to save a baseline."))
                            .scalableFont(11, .medium)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }
            }
        }
    }

    // MARK: Baseline card

    private func baselineCard(_ baseline: SurveyBaseline) -> some View {
        GlassCard(padding: 15) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 7) {
                    Image(systemName: "bookmark.fill")
                        .scalableFont(10.5, .semibold)
                        .foregroundStyle(Palette.cyan)
                    Text(t("Baseline"))
                        .scalableFont(10.5, .semibold)
                        .foregroundStyle(Palette.textTertiary)
                        .textCase(.uppercase)
                        .kerning(0.7)
                    Spacer(minLength: 8)
                    Text(Self.stampFormatter.string(from: baseline.savedAt))
                        .scalableFont(11, .medium)
                        .foregroundStyle(Palette.textTertiary)
                }

                HStack(alignment: .top, spacing: 14) {
                    FactCell(
                        title: t("Network"),
                        value: baseline.connectedSSID ?? t("Hidden network"),
                        detail: "ch \(baseline.channel) · \(baseline.band.title) · \(baseline.widthMHz) MHz"
                    )
                    FactCell(
                        title: t("Signal"),
                        value: "\(baseline.rssi) dBm",
                        detail: "\(t("Noise")) \(baseline.noise) dBm",
                        tint: Palette.signalColor(baseline.rssi)
                    )
                    FactCell(
                        title: t("Overlap"),
                        value: "\(baseline.overlappingCount) \(baseline.overlappingCount == 1 ? t("network") : t("networks"))",
                        detail: baseline.strongestOverlapRSSI.map { "\(t("strongest")) \($0) dBm" }
                    )
                    FactCell(
                        title: t("Channel load"),
                        value: baseline.channelLoad.map { String(format: "%.2f", $0) } ?? "—",
                        detail: baseline.channelLoad.map { t(Palette.loadLabel($0)) }
                    )
                }

                if hasSpeedData(baseline) {
                    Divider().overlay(Palette.hairlineSoft)
                    HStack(alignment: .top, spacing: 14) {
                        FactCell(title: t("Download"), value: mbps(baseline.speedDownloadMbps))
                        FactCell(title: t("Upload"), value: mbps(baseline.speedUploadMbps))
                        FactCell(
                            title: t("Latency"),
                            value: latency(baseline.speedLatencyIdleMs),
                            detail: baseline.speedLatencyLoadedMs.map { "\(t("loaded")) \(latency($0))" }
                        )
                        FactCell(title: t("Server"), value: baseline.speedServerName ?? "—")
                    }
                }
            }
        }
    }

    // MARK: Flags

    @ViewBuilder
    private func flagBanners(baseline: SurveyBaseline, current: SurveyBaseline, comparison: BaselineComparison) -> some View {
        let flags = comparison.flags
        if flags.hasAny {
            VStack(alignment: .leading, spacing: 8) {
                if flags.accessPointChanged {
                    FlagBanner(
                        icon: "wifi.exclamationmark",
                        title: t("Access point changed — comparison is between different networks"),
                        detail: "\(baseline.connectedSSID ?? t("Hidden network")) → \(current.connectedSSID ?? t("Hidden network"))"
                    )
                }
                if flags.channelChanged {
                    FlagBanner(
                        icon: "waveform.path",
                        title: t("Channel changed — the access point moved to another channel"),
                        detail: "ch \(baseline.channel) → ch \(current.channel) · \(baseline.band.title) → \(current.band.title)"
                    )
                }
                if flags.serverChanged {
                    FlagBanner(
                        icon: "server.rack",
                        title: t("Speed test server changed — throughput numbers may not be comparable"),
                        detail: "\(baseline.speedServerName ?? "—") → \(current.speedServerName ?? "—")"
                    )
                }
            }
        }
    }

    // MARK: Comparison card

    private func comparisonCard(baseline: SurveyBaseline,
                                current: SurveyBaseline,
                                comparison: BaselineComparison) -> some View {
        let rows = metricRows(baseline: baseline, current: current, comparison: comparison)
        let showsSpeed = hasSpeedData(baseline) || hasSpeedData(current)
        return GlassCard(padding: 15) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .scalableFont(10.5, .semibold)
                        .foregroundStyle(Palette.cyan)
                    Text(t("Now"))
                        .scalableFont(10.5, .semibold)
                        .foregroundStyle(Palette.textTertiary)
                        .textCase(.uppercase)
                        .kerning(0.7)
                    Spacer(minLength: 8)
                    if let last = model.lastScan {
                        Text("\(t("Scanned")) \(Self.timeFormatter.string(from: last))")
                            .scalableFont(11, .medium, design: .monospaced)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }

                HStack(spacing: 8) {
                    Text(t("Metric"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(t("Before"))
                        .frame(width: 108, alignment: .trailing)
                    Text(t("After"))
                        .frame(width: 108, alignment: .trailing)
                    Text("Δ")
                        .frame(width: 130, alignment: .trailing)
                }
                .scalableFont(9.5, .semibold)
                .foregroundStyle(Palette.textTertiary)
                .textCase(.uppercase)
                .kerning(0.6)

                Divider().overlay(Palette.hairlineSoft)

                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        metricRowView(row)
                            .padding(.vertical, 6)
                        if index < rows.count - 1 {
                            Divider().overlay(Palette.hairlineSoft.opacity(0.6))
                        }
                    }
                }

                if !showsSpeed {
                    HStack(spacing: 5) {
                        Image(systemName: "info.circle")
                            .scalableFont(10, .semibold)
                        Text(t("No speed test yet — retest to compare throughput and latency."))
                            .scalableFont(10.5, .medium)
                    }
                    .foregroundStyle(Palette.textTertiary)
                    .padding(.top, 2)
                }
            }
        }
    }

    private func metricRowView(_ row: MetricRow) -> some View {
        HStack(spacing: 8) {
            Text(row.title)
                .scalableFont(12, .semibold)
                .foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.before)
                .scalableFont(12, .medium, design: .monospaced)
                .foregroundStyle(Palette.textSecondary)
                .frame(width: 108, alignment: .trailing)
                .lineLimit(1)
            Text(row.after)
                .scalableFont(12, .semibold, design: .monospaced)
                .foregroundStyle(Palette.text)
                .frame(width: 108, alignment: .trailing)
                .lineLimit(1)
            HStack(spacing: 4) {
                if let symbol = row.symbol {
                    Image(systemName: symbol)
                        .scalableFont(9, .bold)
                }
                Text(row.delta)
                    .scalableFont(11.5, .semibold, design: .monospaced)
            }
            .foregroundStyle(deltaColor(row.direction))
            .frame(width: 130, alignment: .trailing)
            .lineLimit(1)
        }
    }

    private func deltaColor(_ direction: BaselineComparison.ChangeDirection?) -> Color {
        switch direction {
        case .improved: return Palette.mint
        case .worse: return Palette.rose
        default: return Palette.textTertiary
        }
    }

    // MARK: Metric rows

    private struct MetricRow: Identifiable {
        let id: String
        let title: String
        let before: String
        let after: String
        let delta: String
        let direction: BaselineComparison.ChangeDirection?
        let symbol: String?
    }

    private func metricRows(baseline: SurveyBaseline,
                            current: SurveyBaseline,
                            comparison: BaselineComparison) -> [MetricRow] {
        var rows: [MetricRow] = []

        rows.append(MetricRow(
            id: "signal",
            title: t("Signal"),
            before: "\(baseline.rssi) dBm",
            after: "\(current.rssi) dBm",
            delta: "\(signedInt(comparison.deltas.rssiDelta)) dB",
            direction: comparison.rssiChange,
            symbol: symbol(forDelta: comparison.deltas.rssiDelta.map(Double.init))
        ))

        rows.append(MetricRow(
            id: "overlap",
            title: t("Overlap"),
            before: "\(baseline.overlappingCount)",
            after: "\(current.overlappingCount)",
            delta: signedInt(comparison.deltas.overlappingDelta),
            direction: comparison.overlapChange,
            symbol: symbol(forDelta: comparison.deltas.overlappingDelta.map(Double.init))
        ))

        if baseline.strongestOverlapRSSI != nil || current.strongestOverlapRSSI != nil {
            rows.append(MetricRow(
                id: "strongest-overlap",
                title: t("Strongest overlap"),
                before: baseline.strongestOverlapRSSI.map { "\($0) dBm" } ?? "—",
                after: current.strongestOverlapRSSI.map { "\($0) dBm" } ?? "—",
                delta: comparison.deltas.strongestOverlapDelta.map { "\(signedInt($0)) dB" } ?? "—",
                direction: comparison.strongestOverlapChange,
                symbol: symbol(forDelta: comparison.deltas.strongestOverlapDelta.map(Double.init))
            ))
        }

        if let beforeLoad = baseline.channelLoad, let afterLoad = current.channelLoad {
            let delta = afterLoad - beforeLoad
            let direction: BaselineComparison.ChangeDirection
            if abs(delta) < 0.005 {
                direction = .unchanged
            } else {
                direction = delta < 0 ? .improved : .worse
            }
            rows.append(MetricRow(
                id: "load",
                title: t("Channel load"),
                before: String(format: "%.2f", beforeLoad),
                after: String(format: "%.2f", afterLoad),
                delta: String(format: "%+.2f", delta),
                direction: direction,
                symbol: symbol(forDelta: delta)
            ))
        } else if baseline.channelLoad != nil || current.channelLoad != nil {
            rows.append(MetricRow(
                id: "load",
                title: t("Channel load"),
                before: baseline.channelLoad.map { String(format: "%.2f", $0) } ?? "—",
                after: current.channelLoad.map { String(format: "%.2f", $0) } ?? "—",
                delta: "—",
                direction: nil,
                symbol: nil
            ))
        }

        if let before = baseline.speedDownloadMbps, let after = current.speedDownloadMbps {
            rows.append(MetricRow(
                id: "download",
                title: t("Download"),
                before: mbps(before),
                after: mbps(after),
                delta: "\(signedDouble(after - before, digits: 1)) Mbps",
                direction: comparison.downloadChange,
                symbol: symbol(forDelta: after - before)
            ))
        } else if baseline.speedDownloadMbps != nil || current.speedDownloadMbps != nil {
            rows.append(MetricRow(
                id: "download",
                title: t("Download"),
                before: mbps(baseline.speedDownloadMbps),
                after: mbps(current.speedDownloadMbps),
                delta: "—",
                direction: nil,
                symbol: nil
            ))
        }

        if let before = baseline.speedUploadMbps, let after = current.speedUploadMbps {
            rows.append(MetricRow(
                id: "upload",
                title: t("Upload"),
                before: mbps(before),
                after: mbps(after),
                delta: "\(signedDouble(after - before, digits: 1)) Mbps",
                direction: comparison.uploadChange,
                symbol: symbol(forDelta: after - before)
            ))
        } else if baseline.speedUploadMbps != nil || current.speedUploadMbps != nil {
            rows.append(MetricRow(
                id: "upload",
                title: t("Upload"),
                before: mbps(baseline.speedUploadMbps),
                after: mbps(current.speedUploadMbps),
                delta: "—",
                direction: nil,
                symbol: nil
            ))
        }

        if let before = baseline.speedLatencyIdleMs, let after = current.speedLatencyIdleMs {
            rows.append(MetricRow(
                id: "latency-idle",
                title: t("Latency idle"),
                before: latency(before),
                after: latency(after),
                delta: "\(signedDouble(after - before, digits: 1)) ms",
                direction: comparison.latencyIdleChange,
                symbol: symbol(forDelta: after - before)
            ))
        } else if baseline.speedLatencyIdleMs != nil || current.speedLatencyIdleMs != nil {
            rows.append(MetricRow(
                id: "latency-idle",
                title: t("Latency idle"),
                before: latency(baseline.speedLatencyIdleMs),
                after: latency(current.speedLatencyIdleMs),
                delta: "—",
                direction: nil,
                symbol: nil
            ))
        }

        if let before = baseline.speedLatencyLoadedMs, let after = current.speedLatencyLoadedMs {
            rows.append(MetricRow(
                id: "latency-loaded",
                title: t("Latency under load"),
                before: latency(before),
                after: latency(after),
                delta: "\(signedDouble(after - before, digits: 1)) ms",
                direction: comparison.latencyLoadedChange,
                symbol: symbol(forDelta: after - before)
            ))
        } else if baseline.speedLatencyLoadedMs != nil || current.speedLatencyLoadedMs != nil {
            rows.append(MetricRow(
                id: "latency-loaded",
                title: t("Latency under load"),
                before: latency(baseline.speedLatencyLoadedMs),
                after: latency(current.speedLatencyLoadedMs),
                delta: "—",
                direction: nil,
                symbol: nil
            ))
        }

        return rows
    }

    // MARK: Not connected

    private var notConnectedCard: some View {
        GlassCard(padding: 15) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Palette.amber.opacity(0.12)).frame(width: 34, height: 34)
                    Image(systemName: "wifi.slash")
                        .scalableFont(14, .semibold)
                        .foregroundStyle(Palette.amber)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("Not connected"))
                        .scalableFont(13, .semibold)
                        .foregroundStyle(Palette.text)
                    Text(t("Join a Wi-Fi network and rescan to compare against your baseline."))
                        .scalableFont(11, .medium)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Speed test note and actions

    private var speedNote: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle")
                    .scalableFont(10, .semibold)
                    .foregroundStyle(Palette.textTertiary)
                    .padding(.top, 1)
                Text(t("The test does not start automatically — start it on the Speed test page. The same server and settings are preselected."))
                    .scalableFont(10.5, .medium)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let result = model.speedResult {
                Text("\(t("Last test")): \(result.server.display) · \(String(format: "%.1f", result.downloadMbps)) Mbps ↓ · \(String(format: "%.1f", result.uploadMbps)) Mbps ↑")
                    .scalableFont(10, .medium, design: .monospaced)
                    .foregroundStyle(Palette.textTertiary)
            }
            if model.speedInterrupted {
                Text(t("The last speed test was interrupted before it finished."))
                    .scalableFont(10, .semibold)
                    .foregroundStyle(Palette.amber)
            }
        }
    }

    private func actionRow(hasCurrent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    Task { await model.scan() }
                } label: {
                    HStack(spacing: 6) {
                        if model.isScanning {
                            SpinnerView(size: 11, color: Color(red: 0.02, green: 0.05, blue: 0.09))
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .scalableFont(11, .bold)
                        }
                        Text(t(model.isScanning ? "Scanning…" : "Rescan"))
                    }
                }
                .buttonStyle(AccentButtonStyle(compact: true))
                .disabled(model.isScanning)

                Button {
                    model.section = .speedTest
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "speedometer")
                        Text(t("Retest with same server and settings"))
                    }
                }
                .buttonStyle(GhostButtonStyle(tint: Palette.cyan))
                .help(t("Opens the Speed test page with the current server and settings; nothing runs until you press Start"))

                Spacer(minLength: 8)
            }

            HStack(spacing: 8) {
                Button {
                    model.saveBaseline()
                } label: {
                    Text(t("Save new baseline"))
                }
                .buttonStyle(GhostButtonStyle())

                Button {
                    model.clearBaseline()
                } label: {
                    Text(t("Clear baseline"))
                }
                .buttonStyle(GhostButtonStyle(tint: Palette.rose))

                Spacer(minLength: 8)

                Button {
                    model.exportBaselineSummary()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.arrow.up")
                        Text(t("Export summary…"))
                    }
                }
                .buttonStyle(GhostButtonStyle())
                .disabled(!hasCurrent)
                .help(t("Export a redacted summary of the comparison"))
            }
        }
        .padding(.top, 2)
    }

    // MARK: Formatting helpers

    private func hasSpeedData(_ baseline: SurveyBaseline) -> Bool {
        baseline.speedDownloadMbps != nil || baseline.speedUploadMbps != nil
            || baseline.speedLatencyIdleMs != nil || baseline.speedLatencyLoadedMs != nil
            || baseline.speedServerName != nil
    }

    private func mbps(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f Mbps", value)
    }

    private func latency(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f ms", value)
    }

    private func signedInt(_ value: Int?) -> String {
        guard let value else { return "—" }
        return value > 0 ? "+\(value)" : "\(value)"
    }

    private func signedDouble(_ value: Double, digits: Int = 1) -> String {
        String(format: "%+.\(digits)f", value)
    }

    private func symbol(forDelta delta: Double?) -> String? {
        guard let delta, delta.isFinite else { return nil }
        if abs(delta) < 0.05 { return "equal" }
        return delta > 0 ? "arrow.up" : "arrow.down"
    }
}

// MARK: - Pieces

private struct FactCell: View {
    var title: String
    var value: String
    var detail: String?
    var tint: Color = Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .scalableFont(9.5, .semibold)
                .foregroundStyle(Palette.textTertiary)
                .textCase(.uppercase)
                .kerning(0.6)
                .lineLimit(1)
            Text(value)
                .scalableFont(13.5, .semibold, design: .rounded)
                .foregroundStyle(tint)
                .lineLimit(1)
            if let detail {
                Text(detail)
                    .scalableFont(10.5, .medium)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FlagBanner: View {
    var icon: String
    var title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .scalableFont(12.5, .semibold)
                .foregroundStyle(Palette.amber)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .scalableFont(11.5, .semibold)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .scalableFont(10.5, .medium, design: .monospaced)
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Palette.amber.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Palette.amber.opacity(0.25), lineWidth: 1)
        )
    }
}

// MARK: - Header affordance

/// Compact button in the Networks page header that jumps to the Before & After
/// page. Reads 'Save baseline' until a baseline exists, then 'Before & After'.
struct BeforeAfterButton: View {
    var model: AppModel

    var body: some View {
        Button {
            model.section = .after
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.left.arrow.right.circle")
                    .scalableFont(10.5, .semibold)
                Text(model.baseline == nil ? t("Save baseline") : t("Before & After"))
                    .scalableFont(10.5, .semibold)
            }
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Palette.wash(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(t("Compare the current connection with a saved baseline"))
    }
}

private extension Palette {
    static func loadLabel(_ load: Double) -> String {
        switch load {
        case ..<0.35: return "quiet"
        case ..<0.75: return "moderate"
        case ..<1.4: return "busy"
        default: return "very busy"
        }
    }
}
