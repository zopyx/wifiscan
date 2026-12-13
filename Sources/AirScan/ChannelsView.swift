import SwiftUI
import AirScanCore

struct ChannelsView: View {
    var model: AppModel

    private var band: WiFiBand { model.channelsBand }

    /// One engine for the toolbar pill and the card: they disagreed when each
    /// computed its own answer (the pill called a DFS channel the quietest).
    private var advice: ChannelAdvice? {
        let current = model.interface.band == band ? model.interface.channel : nil
        return ChannelAnalysis.advice(for: model.networks, band: band, currentChannel: current)
    }

    var body: some View {
        VStack(spacing: 0) {
            ContentHeader(
                title: "Channels",
                subtitle: subtitle,
                showsActions: false,
                model: model
            )

            bandPicker
                .padding(.horizontal, 20)
                .padding(.bottom, 10)

            Divider().overlay(Palette.hairlineSoft)

            MaybeScroll {
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 14) {
                        chartCard
                        loadCard
                    }
                    VStack(spacing: 14) {
                        recommendationCard
                        factsCard
                    }
                    .frame(width: 254)
                }
                .padding(20)
            }
        }
        .onAppear { model.ensureChannelBand() }
    }

    // MARK: Data

    private var subtitle: String {
        let count = model.networks.filter { $0.band == band }.count
        return "\(count) network\(count == 1 ? "" : "s") on \(band.title)"
    }

    private func bandCounts(_ band: WiFiBand) -> Int {
        model.networks.filter { $0.band == band }.count
    }

    private var bars: [ChannelBar] { ChannelAnalysis.bars(for: model.networks, band: band) }

    private var windowText: String {
        guard let window = ChannelAnalysis.frequencyWindow(for: band) else { return "" }
        return String(format: "%.0f–%.0f MHz", window.lowerBound, window.upperBound)
    }

    // MARK: Band picker

    private var bandPicker: some View {
        HStack(spacing: 6) {
            ForEach([WiFiBand.band24, .band5, .band6], id: \.self) { candidate in
                FilterChip(
                    title: candidate.title,
                    isOn: band == candidate,
                    tint: Palette.bandColor(candidate)
                ) {
                    withAnimation(.easeOut(duration: 0.18)) { model.channelsBand = candidate }
                }
            }
            Spacer(minLength: 8)
            if let advice = advice {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("Quietest here: channel \(advice.channel)")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(Palette.mint)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Palette.mint.opacity(0.12)))
                .overlay(Capsule().strokeBorder(Palette.mint.opacity(0.28), lineWidth: 1))
            }
        }
    }

    // MARK: Chart

    private var chartCard: some View {
        GlassCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("Channel occupancy")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.text)
                    Text("bar width = channel width · height = signal · \(windowText)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Palette.textTertiary)
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        ForEach([(-50, "strong"), (-62, "good"), (-72, "fair"), (-84, "weak")], id: \.0) { value, label in
                            HStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(Palette.signalColor(value))
                                    .frame(width: 8, height: 8)
                                Text(label)
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(Palette.textTertiary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 6)

                if bars.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "antenna.radiowaves.left.and.right.slash")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(Palette.textTertiary)
                        Text("No access points on \(band.title)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 372)
                } else {
                    ChannelChart(bars: bars, band: band)
                        .frame(height: 372)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                }
            }
        }
    }

    // MARK: Load strip

    private var loadCard: some View {
        let scores = ChannelAnalysis.scores(for: model.networks, band: band)
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Congestion per channel")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.text)
                    Spacer()
                    Text("weighted by signal and width")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Palette.textTertiary)
                }

                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(displayChannels(scores), id: \.channel) { score in
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.white.opacity(0.05))
                                    .frame(height: 56)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Palette.loadColor(score.load).opacity(0.85))
                                    .frame(height: max(2, 56 * CGFloat(min(1, score.load))))
                            }
                            .frame(maxWidth: .infinity)
                            Text("\(score.channel)")
                                .font(.mono(8.5, .medium))
                                .foregroundStyle(score.networkCount > 0 ? Palette.textSecondary : Palette.textTertiary.opacity(0.6))
                        }
                    }
                }
                .frame(height: 76)
            }
        }
    }

    /// 2.4 GHz shows 1…13; the wide bands are thinned so labels stay legible.
    private func displayChannels(_ scores: [ChannelScore]) -> [ChannelScore] {
        switch band {
        case .band24:
            return scores
        default:
            return scores.enumerated().compactMap { index, score in
                index % 2 == 0 ? score : nil
            }
        }
    }

    // MARK: Recommendation

    private var recommendationCard: some View {
        let advice = advice
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.mint)
                    Text("Recommendation")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.text)
                    Spacer()
                }

                if let advice {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(advice.channel)")
                            .font(.display(30, .bold))
                            .foregroundStyle(Palette.mint)
                        Text("channel")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.textTertiary)
                        Spacer(minLength: 4)
                        Text("\(advice.widthMHz) MHz")
                            .font(.mono(9.5, .semibold))
                            .foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Palette.surfaceStrong)
                            )
                        if advice.needsDFS {
                            Text("DFS")
                                .font(.mono(9.5, .semibold))
                                .foregroundStyle(Palette.amber)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Palette.amber.opacity(0.14))
                                )
                        }
                    }
                    Text(recommendationSentence(advice))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Nothing to compare in this band.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Palette.textTertiary)
                }

                Divider().overlay(Palette.hairlineSoft)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Band plan")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Palette.textTertiary)
                        .textCase(.uppercase)
                        .kerning(0.6)
                    ForEach([WiFiBand.band24, .band5, .band6], id: \.self) { candidate in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Palette.bandColor(candidate))
                                .frame(width: 5, height: 5)
                            Text(candidate.title)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(band == candidate ? Palette.text : Palette.textSecondary)
                            Spacer()
                            Text("\(model.networks.filter { $0.band == candidate }.count)")
                                .font(.mono(10, .semibold))
                                .foregroundStyle(Palette.textSecondary)
                        }
                    }
                }
            }
        }
    }

    /// The big number already says which channel, so the prose is the reason, not
    /// a repeat of the verdict — except when the answer is "stay where you are".
    private func recommendationSentence(_ advice: ChannelAdvice) -> String {
        if advice.headline.hasPrefix("You are already") {
            return advice.headline + " " + advice.detail
        }
        return advice.detail
    }

    // MARK: Facts

    private var factsCard: some View {
        let strongest = model.networks.filter { $0.band == band }.max { $0.rssi < $1.rssi }
        let widest = model.networks.filter { $0.band == band }.max { $0.widthMHz < $1.widthMHz }
        let open = model.networks.filter { $0.band == band && !$0.security.isSecure }.count
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("This band")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)

                factRow("Access points", "\(model.networks.filter { $0.band == band }.count)")
                factRow("Strongest", strongest.map { "\($0.displayName) · \($0.rssi) dBm" } ?? "—")
                factRow("Widest block", widest.map { "\($0.widthMHz) MHz on ch \($0.channel)" } ?? "—")
                factRow("Open networks", open > 0 ? "\(open) — unencrypted" : "none")
                factRow("Hidden", "\(model.networks.filter { $0.band == band && $0.isHidden }.count)")
            }
        }
    }

    private func factRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Palette.textTertiary)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

// MARK: - Channel chart

struct ChannelChart: View {
    var bars: [ChannelBar]
    var band: WiFiBand

    private let topRSSI: Double = -28
    private let bottomRSSI: Double = -96

    var body: some View {
        Canvas { context, size in
            let insets = EdgeInsets(top: 16, leading: 30, bottom: 34, trailing: 10)
            let plotWidth = size.width - insets.leading - insets.trailing
            let plotHeight = size.height - insets.top - insets.bottom
            guard plotWidth > 10, plotHeight > 10 else { return }

            let window = frequencyWindow()
            let span = window.upperBound - window.lowerBound
            func x(_ f: Double) -> CGFloat {
                insets.leading + CGFloat((f - window.lowerBound) / span) * plotWidth
            }
            func y(_ rssi: Int) -> CGFloat {
                let clamped = min(topRSSI, max(bottomRSSI, Double(rssi)))
                let fraction = (clamped - bottomRSSI) / (topRSSI - bottomRSSI)
                return insets.top + CGFloat(1 - fraction) * plotHeight
            }

            // Horizontal grid + dBm labels
            for rssi in stride(from: -30, through: -90, by: -15) {
                var line = Path()
                line.move(to: CGPoint(x: insets.leading, y: y(rssi)))
                line.addLine(to: CGPoint(x: size.width - insets.trailing, y: y(rssi)))
                context.stroke(line, with: .color(.white.opacity(rssi == -90 ? 0.16 : 0.07)), lineWidth: 1)
                let label = Text("\(rssi)")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.34))
                context.draw(label, at: CGPoint(x: insets.leading - 5, y: y(rssi)), anchor: .trailing)
            }

            // Channel gridlines + numbers
            let channels = ChannelAnalysis.primariesInBand(band)
            var lastLabelX: CGFloat = -100
            for channel in channels {
                let f = ChannelMath.frequencyMHz(channel: channel, band: band)
                guard f >= window.lowerBound, f <= window.upperBound else { continue }
                let gx = x(f)
                var line = Path()
                line.move(to: CGPoint(x: gx, y: insets.top))
                line.addLine(to: CGPoint(x: gx, y: insets.top + plotHeight))
                context.stroke(line, with: .color(.white.opacity(0.05)), lineWidth: 1)

                if gx - lastLabelX > 22 || lastLabelX < 0 {
                    let label = Text("\(channel)")
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.38))
                    context.draw(label, at: CGPoint(x: gx, y: size.height - 8), anchor: .center)
                    lastLabelX = gx
                }
            }

            // Access point bars
            for bar in bars {
                let left = x(bar.lowMHz) + 1
                let right = x(bar.highMHz) - 1
                let width = max(3, right - left)
                let top = y(bar.rssi)
                let rect = CGRect(x: left, y: top, width: width, height: insets.top + plotHeight - top)
                let rounded = Path(roundedRect: rect, cornerRadius: min(5, width / 3), style: .continuous)

                let color = Palette.signalColor(bar.rssi)
                context.fill(rounded, with: .linearGradient(
                    Gradient(colors: [color.opacity(0.92), color.opacity(0.34)]),
                    startPoint: CGPoint(x: 0, y: rect.minY),
                    endPoint: CGPoint(x: 0, y: rect.maxY)
                ))
                context.stroke(rounded, with: .color(color.opacity(0.55)), lineWidth: 0.8)

                // SSID inside the bar when there is room
                if width > 46 {
                    let available = width - 10
                    let maxChars = max(3, Int(available / 4.4))
                    var name = bar.ssid
                    if name.count > maxChars {
                        name = String(name.prefix(max(1, maxChars - 1))) + "…"
                    }
                    var labelContext = context
                    labelContext.clip(to: rounded)
                    labelContext.draw(
                        Text(name)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundColor(Color(red: 0.03, green: 0.05, blue: 0.09).opacity(0.9)),
                        at: CGPoint(x: rect.minX + 5, y: rect.minY + 4),
                        anchor: .topLeading
                    )
                } else if width > 16 {
                    var labelContext = context
                    labelContext.clip(to: rounded)
                    labelContext.draw(
                        Text("\(bar.rssi)")
                            .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color(red: 0.03, green: 0.05, blue: 0.09).opacity(0.85)),
                        at: CGPoint(x: rect.midX, y: rect.minY + 4),
                        anchor: .top
                    )
                }
            }

            // Axis baseline
            var base = Path()
            base.move(to: CGPoint(x: insets.leading, y: insets.top + plotHeight))
            base.addLine(to: CGPoint(x: size.width - insets.trailing, y: insets.top + plotHeight))
            context.stroke(base, with: .color(.white.opacity(0.12)), lineWidth: 1)
        }
    }

    private func frequencyWindow() -> ClosedRange<Double> {
        let base = ChannelAnalysis.frequencyWindow(for: band)
        let lowered = (bars.map(\.lowMHz).min() ?? base?.lowerBound ?? 2400) - 8
        let raised = (bars.map(\.highMHz).max() ?? base?.upperBound ?? 2500) + 8
        guard let base else { return lowered...raised }
        return min(base.lowerBound, lowered)...max(base.upperBound, raised)
    }
}
