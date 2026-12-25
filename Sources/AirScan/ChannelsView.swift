import SwiftUI
import AirScanCore

struct ChannelsView: View {
    var model: AppModel

    private var band: WiFiBand { model.channelsBand }

    /// One engine for the toolbar pill and the card: they disagreed when each
    /// computed its own answer (the pill called a DFS channel the quietest).
    private var advice: ChannelAdvice? {
        ChannelAnalysis.advice(for: model.networks, band: band, currentChannel: connectedChannelForBand)
    }

    /// Channel of the network this Mac is joined to when it is in the selected
    /// band. The connected AP's own scanned channel wins; the interface channel
    /// is the fallback when the scan table does not contain that AP.
    private var connectedChannelForBand: Int? {
        if let net = model.connectedNetwork, net.band == band, net.channel > 0 {
            return net.channel
        }
        if model.interface.band == band, model.interface.channel > 0 {
            return model.interface.channel
        }
        return nil
    }

    private var connectedBand: WiFiBand? {
        if let net = model.connectedNetwork { return net.band }
        return model.interface.band == .unknown ? nil : model.interface.band
    }

    private var connectedOnOtherBand: Bool {
        guard connectedChannelForBand == nil, let connectedBand else { return false }
        return connectedBand != .unknown && connectedBand != band
    }

    var body: some View {
        VStack(spacing: 0) {
            ContentHeader(
                title: t("Channels"),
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
                        .scalableFont(9.5, .bold)
                    Text("Quietest here: channel \(advice.channel)")
                        .scalableFont(10.5, .semibold)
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
                        .scalableFont(12.5, .semibold)
                        .foregroundStyle(Palette.text)
                    Text("bar width = channel width · height = signal · \(windowText)")
                        .scalableFont(10, .medium)
                        .foregroundStyle(Palette.textTertiary)
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        ForEach([(-50, "strong"), (-62, "good"), (-72, "fair"), (-84, "weak")], id: \.0) { value, label in
                            HStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(Palette.signalColor(value))
                                    .frame(width: 8, height: 8)
                                Text(label)
                                    .scalableFont(9, .medium)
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
                            .scalableFont(20, .light)
                            .foregroundStyle(Palette.textTertiary)
                        Text("No access points on \(band.title)")
                            .scalableFont(11, .medium)
                            .foregroundStyle(Palette.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 372)
                } else {
                    ChannelChart(
                        bars: bars,
                        band: band,
                        connectedChannel: connectedChannelForBand,
                        connectedBarID: model.connectedID,
                        youLabel: t("You"),
                        onSelectChannel: { channel in selectStrongest(on: channel) }
                    )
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
                        .scalableFont(12, .semibold)
                        .foregroundStyle(Palette.text)
                    Spacer()
                    Text("weighted by signal and width")
                        .scalableFont(9.5, .medium)
                        .foregroundStyle(Palette.textTertiary)
                }

                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(displayChannels(scores), id: \.channel) { score in
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Palette.wash(0.05))
                                    .frame(height: 56)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Palette.loadColor(score.load).opacity(0.85))
                                    .frame(height: max(2, 56 * CGFloat(min(1, score.load))))
                            }
                            .frame(maxWidth: .infinity)
                            Text("\(score.channel)")
                                .scalableFont(8.5, score.channel == connectedChannelForBand ? .bold : .medium, design: .monospaced)
                                .foregroundStyle(score.channel == connectedChannelForBand
                                                 ? Palette.cyan
                                                 : (score.networkCount > 0 ? Palette.textSecondary : Palette.textTertiary.opacity(0.6)))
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
                        .scalableFont(11, .semibold)
                        .foregroundStyle(Palette.mint)
                    Text("Recommendation")
                        .scalableFont(11, .semibold)
                        .foregroundStyle(Palette.text)
                    Spacer()
                }

                if let advice {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(advice.channel)")
                            .scalableFont(30, .bold, design: .rounded)
                            .foregroundStyle(Palette.mint)
                        Text("channel")
                            .scalableFont(11, .medium)
                            .foregroundStyle(Palette.textTertiary)
                        Spacer(minLength: 4)
                        Text("\(advice.widthMHz) MHz")
                            .scalableFont(9.5, .semibold, design: .monospaced)
                            .foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Palette.surfaceStrong)
                            )
                        if advice.needsDFS {
                            Text(t("DFS"))
                                .help(t("DFS channels share spectrum with radar and may force your access point to switch at any time."))
                                .scalableFont(9.5, .semibold, design: .monospaced)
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
                        .scalableFont(10.5, .medium)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    comparisonBlock(advice: advice)
                } else {
                    Text("Nothing to compare in this band.")
                        .scalableFont(10.5, .medium)
                        .foregroundStyle(Palette.textTertiary)
                }

                Divider().overlay(Palette.hairlineSoft)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Band plan")
                        .scalableFont(9.5, .semibold)
                        .foregroundStyle(Palette.textTertiary)
                        .textCase(.uppercase)
                        .kerning(0.6)
                    ForEach([WiFiBand.band24, .band5, .band6], id: \.self) { candidate in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Palette.bandColor(candidate))
                                .frame(width: 5, height: 5)
                            Text(candidate.title)
                                .scalableFont(10.5, .medium)
                                .foregroundStyle(band == candidate ? Palette.text : Palette.textSecondary)
                            Spacer()
                            Text("\(model.networks.filter { $0.band == candidate }.count)")
                                .scalableFont(10, .semibold, design: .monospaced)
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
        if advice.headline.hasPrefix(t("You are already")) {
            return advice.headline + " " + advice.detail
        }
        return advice.detail
    }

    @ViewBuilder
    private func comparisonBlock(advice: ChannelAdvice) -> some View {
        if let current = connectedChannelForBand {
            VStack(alignment: .leading, spacing: 4) {
                Text(t("Compare with my channel"))
                    .scalableFont(9.5, .semibold)
                    .foregroundStyle(Palette.textTertiary)
                Text(comparisonLine(current: current, advice: advice))
                    .scalableFont(9.5, .medium, design: .monospaced)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Palette.wash(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Palette.cyan.opacity(0.22), lineWidth: 1)
            )
        } else if connectedOnOtherBand {
            Text(t("Connected on another band — switch the band tab to compare."))
                .scalableFont(10, .medium)
                .foregroundStyle(Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func comparisonLine(current: Int, advice: ChannelAdvice) -> String {
        let currentText = "\(t("Your channel")) \(current) · \(overlapSummary(channel: current))"
        let bestText = "\(t("Channel")) \(advice.channel) · \(overlapSummary(channel: advice.channel))"
        return "\(currentText)  →  \(bestText)"
    }

    private func overlapSummary(channel: Int) -> String {
        let scores = ChannelAnalysis.scores(for: model.networks, band: band)
        let count = scores.first { $0.channel == channel }?.networkCount ?? overlappingCount(channel: channel)
        guard count > 0 else { return t("none detected") }
        let strongest = ChannelAnalysis.strongestOverlap(channel: channel, band: band, networks: model.networks)
        if let strongest {
            return "\(count) \(t("overlapping")) · \(t("strongest")) −\(abs(strongest)) dBm"
        }
        return "\(count) \(t("overlapping"))"
    }

    private func overlappingCount(channel: Int) -> Int {
        let probe = ChannelMath.frequencyMHz(channel: channel, band: band)
        return model.networks.filter { net in
            guard net.band == band else { return false }
            let block = ChannelMath.block(center: net.channel, width: net.widthMHz, band: band)
            return probe >= block.low && probe <= block.high
        }.count
    }

    /// Tapping a channel column jumps to its loudest access point on the
    /// Networks page so the inspector opens on it. Columns with nothing on
    /// them are inert.
    private func selectStrongest(on channel: Int) {
        let exact = model.networks.filter { $0.band == band && $0.channel == channel }
        let probe = ChannelMath.frequencyMHz(channel: channel, band: band)
        let covering = model.networks.filter { net in
            guard net.band == band else { return false }
            let block = ChannelMath.block(center: net.channel, width: net.widthMHz, band: band)
            return probe >= block.low && probe <= block.high
        }
        let pool = exact.isEmpty ? covering : exact
        guard let strongest = pool.max(by: { $0.rssi < $1.rssi }) else { return }
        model.select(strongest)
        model.section = .networks
    }

    // MARK: Facts

    private var factsCard: some View {
        let strongest = model.networks.filter { $0.band == band }.max { $0.rssi < $1.rssi }
        let widest = model.networks.filter { $0.band == band }.max { $0.widthMHz < $1.widthMHz }
        let open = model.networks.filter { $0.band == band && !$0.security.isSecure }.count
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("This band")
                    .scalableFont(9.5, .semibold)
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)

                factRow(t("Access points"), "\(model.networks.filter { $0.band == band }.count)")
                factRow(t("Strongest"),
                        strongest.map { "\(t($0.displayName)) · \($0.rssi) dBm" } ?? "—",
                        badge: strongest?.id == model.connectedID ? t("Connected") : nil)
                factRow(t("Widest block"), widest.map { "\($0.widthMHz) MHz on ch \($0.channel)" } ?? "—")
                factRow(t("Open networks"), open > 0 ? "\(open) — unencrypted" : "none")
                factRow(t("Hidden"), "\(model.networks.filter { $0.band == band && $0.isHidden }.count)")
            }
        }
    }

    private func factRow(_ label: String, _ value: String, badge: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .scalableFont(10.5, .medium)
                .foregroundStyle(Palette.textTertiary)
            Spacer(minLength: 4)
            if let badge {
                Text(badge)
                    .scalableFont(8.5, .bold)
                    .foregroundStyle(Palette.cyan)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Palette.cyan.opacity(0.14)))
                    .overlay(Capsule().strokeBorder(Palette.cyan.opacity(0.32), lineWidth: 1))
            }
            Text(value)
                .scalableFont(10.5, .semibold)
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
    var connectedChannel: Int? = nil
    var connectedBarID: String? = nil
    var youLabel: String = "You"
    var onSelectChannel: ((Int) -> Void)? = nil

    private let topRSSI: Double = -28
    private let bottomRSSI: Double = -96
    private let insets = EdgeInsets(top: 16, leading: 30, bottom: 34, trailing: 10)

    var body: some View {
        GeometryReader { proxy in
        Canvas { context, size in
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

            // Connected channel column: tint behind everything, outline above bars
            var connectedColumn: CGRect?
            if let connectedChannel {
                let f = ChannelMath.frequencyMHz(channel: connectedChannel, band: band)
                if f >= window.lowerBound, f <= window.upperBound {
                    let halfMHz: Double = band == .band24 ? 2.5 : 10
                    let left = x(max(window.lowerBound, f - halfMHz))
                    let right = x(min(window.upperBound, f + halfMHz))
                    let rect = CGRect(x: left, y: insets.top, width: max(2, right - left), height: plotHeight)
                    connectedColumn = rect
                    let columnPath = Path(roundedRect: rect, cornerRadius: 3, style: .continuous)
                    context.fill(columnPath, with: .color(Palette.cyan.opacity(0.10)))

                    let centerX = x(f)
                    let pillWidth = CGFloat(youLabel.count) * 5.2 + 9
                    let pillRect = CGRect(x: centerX - pillWidth / 2, y: insets.top - 14, width: pillWidth, height: 12)
                    let pill = Path(roundedRect: pillRect, cornerRadius: 4, style: .continuous)
                    context.fill(pill, with: .color(Palette.cyan.opacity(0.20)))
                    context.stroke(pill, with: .color(Palette.cyan.opacity(0.58)), lineWidth: 0.8)
                    context.draw(
                        Text(youLabel)
                            .font(.mono(8, .bold))
                            .foregroundColor(Palette.cyan),
                        at: CGPoint(x: centerX, y: pillRect.midY),
                        anchor: .center
                    )
                }
            }

            // Horizontal grid + dBm labels
            for rssi in stride(from: -30, through: -90, by: -15) {
                var line = Path()
                line.move(to: CGPoint(x: insets.leading, y: y(rssi)))
                line.addLine(to: CGPoint(x: size.width - insets.trailing, y: y(rssi)))
                context.stroke(line, with: .color(Palette.wash(rssi == -90 ? 0.16 : 0.07)), lineWidth: 1)
                let label = Text("\(rssi)")
                    .font(.mono(8, .medium))
                    .foregroundColor(Palette.wash(0.34))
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
                context.stroke(line, with: .color(Palette.wash(0.05)), lineWidth: 1)

                if gx - lastLabelX > 22 || lastLabelX < 0 {
                    let label = Text("\(channel)")
                        .font(.mono(8, .semibold))
                        .foregroundColor(Palette.wash(0.38))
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
                if let connectedBarID, bar.id == connectedBarID {
                    context.stroke(rounded, with: .color(Palette.cyan.opacity(0.95)), lineWidth: 1.6)
                }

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
                            .font(.mono(7.5, .semibold))
                            .foregroundColor(Color(red: 0.03, green: 0.05, blue: 0.09).opacity(0.85)),
                        at: CGPoint(x: rect.midX, y: rect.minY + 4),
                        anchor: .top
                    )
                }
            }

            // Outline the connected channel column above the bars
            if let connectedColumn {
                let outline = Path(roundedRect: connectedColumn, cornerRadius: 3, style: .continuous)
                context.stroke(outline, with: .color(Palette.cyan.opacity(0.55)), lineWidth: 1)
            }

            // Axis baseline
            var base = Path()
            base.move(to: CGPoint(x: insets.leading, y: insets.top + plotHeight))
            base.addLine(to: CGPoint(x: size.width - insets.trailing, y: insets.top + plotHeight))
            context.stroke(base, with: .color(Palette.wash(0.12)), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture()
                .onEnded { value in
                    guard let onSelectChannel,
                          let channel = channel(at: value.location, size: proxy.size) else { return }
                    onSelectChannel(channel)
                }
        )
        }
    }

    /// Nearest primary channel to a tap location inside the plot area.
    private func channel(at point: CGPoint, size: CGSize) -> Int? {
        let plotWidth = size.width - insets.leading - insets.trailing
        guard plotWidth > 10,
              point.x >= insets.leading,
              point.x <= size.width - insets.trailing else { return nil }
        let window = frequencyWindow()
        let span = window.upperBound - window.lowerBound
        guard span > 0 else { return nil }
        let fraction = Double((point.x - insets.leading) / plotWidth)
        let f = window.lowerBound + fraction * span
        let channels = ChannelAnalysis.primariesInBand(band).filter {
            let cf = ChannelMath.frequencyMHz(channel: $0, band: band)
            return cf >= window.lowerBound && cf <= window.upperBound
        }
        return channels.min { a, b in
            abs(ChannelMath.frequencyMHz(channel: a, band: band) - f)
                < abs(ChannelMath.frequencyMHz(channel: b, band: band) - f)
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
