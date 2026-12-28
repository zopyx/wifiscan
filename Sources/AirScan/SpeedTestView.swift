import SwiftUI
import AirScanCore

/// Number with the user's decimal separator (comma in German) and no grouping,
/// for speeds and latencies on the speed test page and its dial.
private func speedNumber(_ value: Double, digits: Int) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale.current
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = digits
    formatter.maximumFractionDigits = digits
    formatter.usesGroupingSeparator = false
    return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.\(digits)f", value)
}

/// Speed test page: a sampling engine in the background, a needle and a live chart
/// in front, plus the options that actually change what is measured — server,
/// duration, parallel streams and direction.
struct SpeedTestView: View {
    /// Snapshot seam: a fixed result and a fixed reading series, no network call.
    var preview: SpeedTestResult? = nil
    var previewUpdates: [SpeedTestUpdate] = []
    /// Backing store so results and options survive leaving the page.
    var model: AppModel? = nil

    @State private var options = SpeedTestOptions()
    @State private var current = SpeedTestUpdate.idle
    @State private var updates: [SpeedTestUpdate] = []
    @State private var result: SpeedTestResult?
    @State private var server: SpeedTestServer?
    @State private var failure: String?
    @State private var running = false
    @State private var job: Task<Void, Never>?
    @State private var showOptions: Bool
    @State private var picker: PickerKind?
    @State private var customURL = ""
    @State private var customError: String?
    @State private var mlabServers: [MLabServer] = []
    @Environment(\.snapshotMode) private var snapshot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(preview: SpeedTestResult? = nil,
         previewUpdates: [SpeedTestUpdate] = [],
         showsOptions: Bool = false,
         showsServerMenu: Bool = false,
         previewMLabServers: [MLabServer] = [],
         model: AppModel? = nil,
         previewRunning: SpeedTestUpdate? = nil) {
        self.preview = preview
        self.previewUpdates = previewUpdates
        self.model = model
        _options = State(initialValue: model?.speedOptions ?? SpeedTestOptions())
        _result = State(initialValue: model?.speedResult)
        _server = State(initialValue: model?.speedResult?.server)
        _showOptions = State(initialValue: showsOptions)
        _picker = State(initialValue: showsServerMenu ? .server : nil)
        _mlabServers = State(initialValue: previewMLabServers)
        if let previewRunning {
            _current = State(initialValue: previewRunning)
            _running = State(initialValue: true)
        }
    }

    private var shownResult: SpeedTestResult? { preview ?? result }
    private var series: [SpeedTestUpdate] { preview != nil ? previewUpdates : updates }

    private var shownStage: SpeedTestStage {
        if preview != nil { return .finished }
        if result != nil, !running { return .finished }
        return current.stage
    }

    private var shownServer: SpeedTestServer? { preview?.server ?? server }

    /// While a direction runs the needle follows the smoothed rate; at rest it shows
    /// the average that was actually achieved.
    private var needleValue: Double {
        if let preview { return preview.downloadMbps }
        if running, current.stage == .download || current.stage == .upload {
            return current.smoothedMbps
        }
        return result?.downloadMbps ?? (current.stage == .upload ? current.averageMbps : 0)
    }

    private var peakValue: Double {
        max(shownResult?.downloadPeakMbps ?? 0,
            series.map(\.peakMbps).max() ?? 0,
            needleValue)
    }

    /// The dial's ceiling comes from Preferences, fixed before a test starts —
    /// never from the running peak, so the scale cannot jump mid-run and the
    /// needle reads the same in every test.
    private var gaugeScale: Double {
        AppSettings.shared.speedGaugeScale.mbps
    }

    private var gaugeLabel: String {
        switch shownStage {
        case .upload: return t("Upload")
        case .download: return t("Download")
        case .finished: return t("Average")
        case .latency, .connecting: return t("Connecting")
        case .idle: return "Mbps"
        }
    }

    var body: some View {
        ZStack {
            AppBackground()

            VStack(alignment: .leading, spacing: 14) {
                header
                    // VStack paints in declaration order: without this the gauge and
                    // the stat cards are drawn over the provider menu.
                    .zIndex(2)
                if running { progressBar }
                HStack(alignment: .top, spacing: 20) {
                    gauge
                    metrics
                }
                chart
                if !running, let entries = model?.speedHistory.entries, !entries.isEmpty {
                    recentResults(entries)
                }
                if showOptions { optionsPanel }
                Spacer(minLength: 0)
                if !showOptions { notes }
                footer
            }
            .padding(.horizontal, 26)
            .padding(.top, 18)
            .padding(.bottom, 18)
        }
        .onDisappear {
            guard running else { return }
            job?.cancel()
            job = nil
            running = false
            model?.speedInterrupted = true
        }
        .onChange(of: options) { _, updated in
            model?.speedOptions = updated
        }
    }

    // MARK: Progress

    private var progressPhaseTitle: String {
        switch current.stage {
        case .download: return t("Download")
        case .upload: return t("Upload")
        case .latency: return t("Latency")
        default: return t("Connecting")
        }
    }

    /// Prominent phase progress directly under the header while a test runs.
    /// Replaces the tiny "x.x of y s" line that sat at the bottom of the gauge.
    private var progressBar: some View {
        let fraction = min(1, max(0, current.fraction))
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(progressPhaseTitle)
                    .scalableFont(11, .semibold)
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 0)
                if current.duration > 0 {
                    Text(progressText)
                        .scalableFont(10.5, .medium, design: .monospaced)
                        .foregroundStyle(Palette.textTertiary)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Palette.wash(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.cyan, Palette.violet],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * CGFloat(fraction)))
                }
            }
            .frame(height: 9)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(progressPhaseTitle) \(Int(fraction * 100)) %")
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(t("Speedtest"))
                    .scalableFont(24, .bold, design: .rounded)
                    .foregroundStyle(Palette.text)
                Text(shownServer?.display ?? "Not measured yet — \(Int(options.duration)) s per direction · \(options.parallelDownload) streams")
                    .scalableFont(11, .medium)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                if picker == .server {
                    picker = nil
                } else {
                    picker = .server
                    loadMLabServers()
                }
            } label: {
                chip(symbol: "server.rack", title: options.backend.name, detail: "server")
            }
            .buttonStyle(.plain)
            .disabled(running)
            .overlay(alignment: .topTrailing) { serverMenu }

            Button {
                showOptions.toggle()
                picker = nil
            } label: {
                chip(symbol: "slider.horizontal.3", title: t("Options"), detail: showOptions ? "shown" : "hidden")
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var serverMenu: some View {
        if picker == .server {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SpeedTestBackend.catalog) { candidate in
                    row(title: candidate.name, detail: candidate.location, selected: candidate == options.backend) {
                        options.backend = candidate
                        picker = nil
                    }
                }
                if !mlabServers.isEmpty {
                    divider
                    Text(t("M-LAB SERVERS"))
                        .scalableFont(9, .semibold, design: .monospaced)
                        .kerning(0.7)
                        .foregroundStyle(Palette.textTertiary)
                        .padding(.horizontal, 9)
                        .padding(.top, 2)
                    ForEach(mlabServers) { candidate in
                        row(title: "M-Lab · \(candidate.server.location.isEmpty ? candidate.machine : candidate.server.location)",
                            detail: mlabDetail(candidate),
                            selected: options.backend.pinnedServer == candidate) {
                            options.backend = .mlab(server: candidate)
                            picker = nil
                        }
                    }
                }
                divider
                customServerField
                HStack(spacing: 6) {
                    Button(t("Use custom server")) { applyCustomServer() }
                        .buttonStyle(GhostButtonStyle(tint: Palette.mint))
                    if let customError {
                        Text(customError)
                            .scalableFont(9.5, .medium, design: .monospaced)
                            .foregroundStyle(Palette.rose)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .padding(5)
            .frame(width: 300, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.inkRaised))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 18, y: 8)
            .offset(y: 34)
            .zIndex(10)
        }
    }

    /// A real `TextField` in the app; in snapshot mode a drawn stand-in, because
    /// AppKit-backed fields rasterise as yellow blocks.
    @ViewBuilder
    private var customServerField: some View {
        if snapshot {
            Text("https://speed.example.org/backend")
                .scalableFont(11, .medium, design: .monospaced)
                .foregroundStyle(Palette.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.surface))
        } else {
            TextField("https://speed.example.org/backend", text: $customURL)
                .textFieldStyle(.plain)
                .scalableFont(11, .medium, design: .monospaced)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.surface))
                .onSubmit { applyCustomServer() }
        }
    }

    /// "CH · ndt-mlab2-zrh03" — enough to tell two servers in one city apart.
    private func mlabDetail(_ candidate: MLabServer) -> String {
        let host = candidate.machine.split(separator: ".").first.map(String.init) ?? ""
        let country = candidate.server.country ?? ""
        return country.isEmpty ? host : "\(country) · \(host)"
    }

    /// Locate is fetched when the menu opens, not at launch: no request happens
    /// unless the user is actually choosing a server.
    private func loadMLabServers() {
        guard mlabServers.isEmpty, preview == nil else { return }
        Task { @MainActor in
            guard let data = try? await URLSessionLink().fetch(MLab.locateURL) else { return }
            mlabServers = MLab.parseAll(data)
        }
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairlineSoft).frame(height: 1).padding(.vertical, 3)
    }

    private func row(title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: selected ? "checkmark" : "circle")
                    .scalableFont(8.5, .bold)
                    .foregroundStyle(selected ? Palette.mint : Palette.textTertiary.opacity(0.5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).scalableFont(11, .semibold).foregroundStyle(Palette.text)
                    Text(detail).scalableFont(9, .medium, design: .monospaced).foregroundStyle(Palette.textTertiary)
                }
                Spacer(minLength: 10)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(selected ? Palette.surfaceHover : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func chip(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .scalableFont(10.5, .bold)
                .foregroundStyle(Palette.textTertiary)
            Text(title)
                .scalableFont(12, .semibold)
                .foregroundStyle(Palette.text)
            Text(detail)
                .scalableFont(10.5, .medium, design: .monospaced)
                .foregroundStyle(Palette.textTertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.surfaceStrong))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    // MARK: Gauge

    private var gauge: some View {
        TachoGauge(value: needleValue,
                   peak: peakValue,
                   scale: gaugeScale,
                   label: gaugeLabel,
                   upload: shownStage == .upload)
            .frame(width: 352, height: 292)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: needleValue)
    }

    // MARK: Primary action

    /// Sits directly under the stat cards, full column width: the one control
    /// people reach for must not hide at the bottom of the page.
    private var actionButton: some View {
        Button {
            running ? stop() : start()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: running ? "stop.fill" : "bolt.fill")
                    .scalableFont(13, .bold)
                Text(t(running ? t("Stop") : (shownResult == nil ? t("Start test") : t("Run again"))))
                    .scalableFont(14, .bold, design: .rounded)
            }
            .foregroundStyle(running ? Color.white : Palette.ink)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(running ? AnyShapeStyle(Palette.rose) : AnyShapeStyle(Palette.accentGradient))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Palette.wash(0.25), lineWidth: 1)
            )
            .shadow(color: (running ? Palette.rose : Palette.cyan).opacity(0.35), radius: 10, y: 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.defaultAction)
        .disabled(preview != nil)
        .opacity(preview != nil ? 0.6 : 1)
    }

    // MARK: Metrics

    private var metrics: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                stat(t("Download"), value: downloadValue, unit: "Mbps",
                     detail: "peak \(format(downloadPeak))", tint: Palette.cyan)
                stat(t("Upload"), value: uploadValue, unit: "Mbps",
                     detail: "peak \(format(uploadPeak))", tint: Palette.violet)
            }
            HStack(spacing: 10) {
                stat(t("Latency"), value: idleLatencyValue, unit: "ms",
                     detail: latencyDetail, tint: Palette.mint)
                stat(t("Under load"), value: loadedLatencyValue, unit: "ms",
                     detail: loadedDetail, tint: Palette.amber)
                    .help(t("Round-trip time while the line is saturated; the rise over idle latency is bufferbloat."))
            }
            actionButton
            if let failure {
                Text(failure)
                    .scalableFont(11.5, .medium)
                    .foregroundStyle(Palette.rose)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let shownResult {
                Text(summary(shownResult))
                    .scalableFont(10.5, .regular, design: .monospaced)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("\(options.parallelDownload) downloads and \(options.parallelUpload) uploads in parallel, \(Int(options.duration)) s each. A separate probe measures how much latency the load adds.")
                    .scalableFont(11.5, .medium)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model?.speedInterrupted == true, !running {
                Text(t("The test was interrupted when you left the page — Run again repeats the same server and settings."))
                    .scalableFont(10.5, .medium)
                    .foregroundStyle(Palette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(t("Wi-Fi link rate is the radio ceiling; this test measures internet throughput to the selected server."))
                .scalableFont(10, .regular)
                .foregroundStyle(Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stat(_ label: String, value: String, unit: String, detail: String, tint: Color) -> some View {
        GlassCard(padding: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .scalableFont(11, .semibold)
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.5)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .scalableFont(26, .bold, design: .rounded)
                        .foregroundStyle(tint)
                        .monospacedDigit()
                    Text(unit)
                        .scalableFont(11, .medium, design: .monospaced)
                        .foregroundStyle(Palette.textTertiary)
                    Spacer(minLength: 4)
                    Text(detail)
                        .scalableFont(10.5, .medium, design: .monospaced)
                        .foregroundStyle(Palette.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Values

    /// The M-Lab backend is single-connection by design; say so instead of promising
    /// parallel streams it will not open.
    private var explanation: String {
        if options.backend.kind == .ndt7 {
            return "M-Lab NDT7 uses one connection per direction, \(Int(options.duration)) s each, and reports latency under load from the server's own TCP measurements."
        }
        return "\(options.parallelDownload) downloads and \(options.parallelUpload) uploads in parallel, \(Int(options.duration)) s each. A separate probe measures how much latency the load adds."
    }

    private var downloadValue: String {
        if let shownResult { return format(shownResult.downloadMbps) }
        guard current.stage == .download || current.stage == .upload else { return "—" }
        return format(current.stage == .download ? current.averageMbps : (result?.downloadMbps ?? current.averageMbps))
    }

    private var uploadValue: String {
        if let shownResult { return format(shownResult.uploadMbps) }
        guard current.stage == .upload else { return "—" }
        return format(current.averageMbps)
    }

    private var downloadPeak: Double {
        shownResult?.downloadPeakMbps ?? (current.stage == .download ? current.peakMbps : 0)
    }

    private var uploadPeak: Double {
        shownResult?.uploadPeakMbps ?? (current.stage == .upload ? current.peakMbps : 0)
    }

    private var idleLatencyValue: String {
        if let shownResult { return format(shownResult.latencyIdleMs) }
        if let value = current.idleLatencyMs { return format(value) }
        return "—"
    }

    private var latencyDetail: String {
        if let shownResult { return "jitter \(format(shownResult.jitterMs)) ms" }
        return "median of \(options.latencyProbes) probes"
    }

    private var loadedLatencyValue: String {
        if let shownResult, let loaded = shownResult.latencyLoadedMs { return format(loaded) }
        if let loaded = current.loadedLatencyMs { return format(loaded) }
        return "—"
    }

    private var loadedDetail: String {
        if let shownResult, let bloat = shownResult.bufferbloatMs {
            return "bufferbloat +\(format(bloat)) ms"
        }
        return "probed during the load"
    }

    private func summary(_ result: SpeedTestResult) -> String {
        let stamp = result.measuredAt.formatted(date: .omitted, time: .standard)
        let streams = "\(result.parallelStreams) streams"
        let stability = "stability \(Int(result.stabilityPercent))%"
        return "\(result.downloadBytes / 1_000_000) MB down · \(result.uploadBytes / 1_000_000) MB up · \(streams) · \(stability) · \(stamp)"
    }

    // MARK: Recent results

    private static let recentDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd.MM. HH:mm"
        return formatter
    }()

    /// The last five finished tests, kept compact directly under the chart so the
    /// page still fits without scrolling. Nothing at all without a model (preview
    /// renders) or before the first test.
    private func recentResults(_ entries: [SpeedTestResult]) -> some View {
        let shown = Array(entries.prefix(5))
        return GlassCard(padding: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(t("Recent results"))
                        .scalableFont(10.5, .semibold)
                        .foregroundStyle(Palette.textTertiary)
                        .textCase(.uppercase)
                        .kerning(0.5)
                    Spacer(minLength: 6)
                    Button(t("Export Speedtest History…")) {
                        model?.exportSpeedHistory()
                    }
                    .buttonStyle(GhostButtonStyle(tint: Palette.mint, horizontal: 8, vertical: 2))
                }
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, entry in
                        recentRow(entry)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 118, alignment: .top)
        .clipped()
    }

    private func recentRow(_ entry: SpeedTestResult) -> some View {
        HStack(spacing: 10) {
            Text(Self.recentDateFormatter.string(from: entry.measuredAt))
                .scalableFont(10, .medium, design: .monospaced)
                .foregroundStyle(Palette.textTertiary)
                .fixedSize(horizontal: true, vertical: false)
            Text(entry.server.name.isEmpty ? "—" : entry.server.name)
                .scalableFont(10.5, .semibold)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("↓ \(format(entry.downloadMbps)) Mbps")
                .scalableFont(10, .semibold, design: .monospaced)
                .foregroundStyle(Palette.cyan)
                .monospacedDigit()
            Text("↑ \(format(entry.uploadMbps)) Mbps")
                .scalableFont(10, .semibold, design: .monospaced)
                .foregroundStyle(Palette.violet)
                .monospacedDigit()
            Text("\(format(entry.latencyIdleMs)) ms")
                .scalableFont(10, .medium, design: .monospaced)
                .foregroundStyle(Palette.mint)
                .monospacedDigit()
                .frame(width: 58, alignment: .trailing)
        }
    }

    // MARK: Chart

    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            chartPanel(title: t("Download"), color: Palette.cyan,
                       points: Array(series.filter { $0.stage == .download }.suffix(600)))
            chartPanel(title: t("Upload"), color: Palette.violet,
                       points: Array(series.filter { $0.stage == .upload }.suffix(600)))
        }
    }

    /// One graph per direction: download and upload run in separate phases with
    /// different magnitudes, so a shared axis squashed the upload trace.
    private func chartPanel(title: String, color: Color, points: [SpeedTestUpdate]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                legendDot(color: color, label: title)
                Spacer()
                Text(points.isEmpty
                     ? t("No readings yet")
                     : "\(t("Peak")) \(speedNumber(points.map(\.smoothedMbps).max() ?? 0, digits: 1)) Mbps")
                    .scalableFont(9.5, .semibold, design: .monospaced)
                    .foregroundStyle(Palette.textTertiary)
            }
            .padding(.horizontal, 2)
            Canvas { context, size in
                drawChart(context: context, size: size, points: points, tint: color)
            }
            .frame(height: 86)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairlineSoft, lineWidth: 1))
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .scalableFont(9.5, .medium, design: .monospaced)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private func drawChart(context: GraphicsContext, size: CGSize, points: [SpeedTestUpdate], tint: Color) {
        guard points.count > 1 else { return }
        let peak = max(points.map(\.smoothedMbps).max() ?? 1, 1)
        let inset: CGFloat = 8
        let width = size.width - inset * 2
        let height = size.height - inset * 2

        func position(_ index: Int) -> CGPoint {
            let x = inset + width * CGFloat(index) / CGFloat(points.count - 1)
            let y = size.height - inset - height * CGFloat(points[index].smoothedMbps / peak)
            return CGPoint(x: x, y: y)
        }

        var area = Path()
        area.move(to: CGPoint(x: inset, y: size.height - inset))
        for index in points.indices { area.addLine(to: position(index)) }
        area.addLine(to: CGPoint(x: inset + width, y: size.height - inset))
        area.closeSubpath()
        context.fill(area, with: .linearGradient(
            Gradient(colors: [tint.opacity(0.30), tint.opacity(0.02)]),
            startPoint: CGPoint(x: 0, y: inset), endPoint: CGPoint(x: 0, y: size.height - inset)))

        var line = Path()
        line.move(to: position(0))
        for index in points.indices.dropFirst() { line.addLine(to: position(index)) }
        context.stroke(line, with: .color(tint), lineWidth: 1.8)

        let last = position(points.count - 1)
        context.fill(Path(ellipseIn: CGRect(x: last.x - 2.2, y: last.y - 2.2, width: 4.4, height: 4.4)),
                     with: .color(tint))
    }

    // MARK: Options

    private var optionsPanel: some View {
        GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                optionRow(t("Duration")) {
                    ForEach([5.0, 10, 20], id: \.self) { seconds in
                        optionChip("\(Int(seconds)) s", selected: options.duration == seconds) {
                            options.duration = seconds
                        }
                    }
                }
                optionRow(t("Parallel streams")) {
                    ForEach([1, 2, 4, 6, 8], id: \.self) { count in
                        optionChip("\(count)", selected: options.parallelDownload == count) {
                            options.parallelDownload = count
                            options.parallelUpload = max(1, count / 2)
                        }
                    }
                }
                optionRow(t("Direction")) {
                    ForEach(SpeedTestDirection.allCases) { direction in
                        optionChip(direction.title, selected: options.direction == direction) {
                            options.direction = direction
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(running)
        .opacity(running ? 0.55 : 1)
    }

    private func optionRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title)
                .scalableFont(11.5, .semibold)
                .foregroundStyle(Palette.textTertiary)
                .frame(width: 118, alignment: .leading)
            HStack(spacing: 6) { content() }
            Spacer(minLength: 0)
        }
    }

    private func optionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scalableFont(12, .semibold)
                .foregroundStyle(selected ? Palette.ink : Palette.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Palette.cyan : Palette.surfaceStrong))
        }
        .buttonStyle(.plain)
    }

    /// Explains the numbers the way a user will actually use them.
    private var notes: some View {
        HStack(alignment: .top, spacing: 10) {
            note(symbol: "waveform.path", tint: Palette.mint, title: t("Latency vs under load"),
                 body: "Idle is the server round trip. The second figure is measured while the line is saturated — the difference is bufferbloat, the lag calls and games feel.")
            note(symbol: "arrow.down", tint: Palette.cyan, title: t("Parallel streams"),
                 body: "One TCP connection rarely fills a modern line; the test opens several at once. Raise the count in Options to see whether a slow result was a per-connection cap.")
            note(symbol: "server.rack", tint: Palette.violet, title: t("Server"),
                 body: "Pick a different endpoint in the header to separate a slow line from a slow route, or enter your own HTTPS LibreSpeed server.")
        }
    }

    private func note(symbol: String, tint: Color, title: String, body: String) -> some View {
        GlassCard(padding: 11) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .scalableFont(10, .bold)
                        .foregroundStyle(tint)
                    Text(title)
                        .scalableFont(11, .semibold)
                        .foregroundStyle(Palette.textSecondary)
                }
                Text(body)
                    .scalableFont(10.5, .regular)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                if running {
                    ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 12, height: 12)
                }
                Text(statusText)
                    .scalableFont(12, .semibold)
                    .foregroundStyle(running ? Palette.textSecondary : Palette.textTertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "lock.shield").scalableFont(10, .bold)
                    Text(t("Only the selected server is contacted, and only while the test runs. Results are kept on this Mac."))
                        .scalableFont(10, .medium, design: .monospaced)
                }
                if options.backend.kind == .ndt7 {
                    Text(t("M-Lab publishes test results and your client IP address."))
                        .scalableFont(10, .semibold, design: .monospaced)
                        .foregroundStyle(Palette.amber)
                }
            }
            .foregroundStyle(Palette.textTertiary)
        }
    }

    private var statusText: String {
        switch shownStage {
        case .idle: return t("Ready")
        case .connecting: return "Contacting \(options.backend.name)…"
        case .latency: return t("Measuring latency…")
        case .download: return t("Download")
        case .upload: return t("Upload")
        case .finished: return t("Done")
        }
    }

    private var progressText: String {
        "\(speedNumber(current.elapsed, digits: 1)) of \(speedNumber(current.duration, digits: 0)) s"
    }

    private func format(_ value: Double) -> String {
        speedNumber(value, digits: value >= 100 ? 0 : 1)
    }

    // MARK: Actions

    private func applyCustomServer() {
        guard let url = URL(string: customURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            customError = "not a URL"
            return
        }
        guard let backend = SpeedTestBackend.custom(url) else {
            customError = "needs https://"
            return
        }
        options.backend = backend
        customError = nil
        picker = nil
    }

    private func start() {
        guard !running else { return }
        running = true
        failure = nil
        result = nil
        model?.speedInterrupted = false
        updates = []
        current = .idle
        server = nil

        let plan = options
        job = Task { @MainActor in
            let engine = SpeedTestEngine()
            do {
                for try await event in engine.run(plan) {
                    switch event {
                    case .server(let found):
                        server = found
                    case .update(let update):
                        apply(update)
                    case .finished(let measured):
                        result = measured
                        server = measured.server
                        model?.speedResult = measured
                        model?.speedOptions = plan
                        model?.recordSpeedTest(measured)
                        current = SpeedTestUpdate(stage: .finished, elapsed: plan.duration,
                                                  duration: plan.duration, instantMbps: 0,
                                                  smoothedMbps: measured.downloadMbps,
                                                  averageMbps: measured.downloadMbps,
                                                  peakMbps: measured.downloadPeakMbps,
                                                  loadedLatencyMs: measured.latencyLoadedMs,
                                                  idleLatencyMs: measured.latencyIdleMs,
                                                  bytes: measured.downloadBytes)
                    }
                }
            } catch is CancellationError {
                // Stopped by the user: keep whatever was measured.
            } catch {
                failure = message(for: error)
            }
            running = false
        }
    }

    private func apply(_ update: SpeedTestUpdate) {
        current = update
        if update.stage == .download || update.stage == .upload {
            updates.append(update)
            if updates.count > 900 { updates.removeFirst(updates.count - 900) }
        }
    }

    private func stop() {
        job?.cancel()
        job = nil
        running = false
    }

    private func message(for error: Error) -> String {
        if let speedError = error as? SpeedTestError {
            switch speedError {
            case .badStatus(let code):
                return "The server answered \(code). Try another server in the header."
            case .noTraffic:
                return t("No data moved — the server is reachable but returned nothing.")
            case .noServer:
                return t("M-Lab's locate service returned no usable server. Try another provider.")
            }
        }
        let text = (error as NSError).localizedDescription
        return text.isEmpty ? t("The test could not finish.") : text
    }
}

enum PickerKind: String, Hashable {
    case server
}

// MARK: - Tachometer

/// Needle, arc and tick marks drawn with `Path` so it rasterises in `ImageRenderer`
/// (AppKit-backed gauges come out as blank blocks in the snapshot harness).
///
/// The drawing is split into small functions on purpose: one long `Canvas` closure
/// inside a `ZStack` inside a `body` blows the type checker's budget on CI.
struct TachoGauge: View {
    var value: Double
    var peak: Double
    var scale: Double
    var label: String
    var upload: Bool = false

    private var fraction: Double { scale > 0 ? Self.position(value / scale) : 0 }
    private var peakFraction: Double { Self.position(peak / scale) }

    /// Value → position on the arc. A power curve lays the scale out like a
    /// reference speed-test dial: 0 at the start, small rates near the left,
    /// the top of the range near the right end — readable at 25 Mbps and at 2.5 Gbps.
    static func position(_ ratio: Double) -> Double {
        pow(min(1, max(0, ratio)), 0.33)
    }

    var body: some View {
        ZStack {
            Canvas { context, size in
                draw(context: context, size: size)
            }
            readout
        }
    }

    private var readout: some View {
        VStack(spacing: 2) {
            Text(label.uppercased())
                .scalableFont(8.5, .semibold, design: .monospaced)
                .kerning(0.8)
                .foregroundStyle(Palette.textTertiary)
            Text(displayValue)
                .scalableFont(40, .bold, design: .rounded)
                .foregroundStyle(Palette.text)
                .monospacedDigit()
            Text("Mbps")
                .scalableFont(9, .medium, design: .monospaced)
                .foregroundStyle(Palette.textTertiary)
        }
        // The pivot sits at 55 % of the height; the readout belongs in the open
        // wedge below it, not on the pivot.
        .offset(y: 88)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(displayValue) Mbps")
    }

    private let startAngle: Double = 135
    private let sweep: Double = 270

    var accent: Color { upload ? Palette.violet : Palette.cyan }
    var accentEnd: Color { upload ? Palette.indigo : Palette.mint }

    private func draw(context: GraphicsContext, size: CGSize) {
        let side: CGFloat = min(size.width, size.height * 1.22)
        let centre = CGPoint(x: size.width / 2, y: size.height * 0.55)
        let radius: CGFloat = side * 0.40
        let thickness: CGFloat = side * 0.078

        drawTrack(context: context, centre: centre, radius: radius, thickness: thickness)
        drawFill(context: context, centre: centre, radius: radius, thickness: thickness)
        drawTicks(context: context, centre: centre, radius: radius, thickness: thickness)
        drawPeak(context: context, centre: centre, radius: radius, thickness: thickness)
        drawNeedle(context: context, centre: centre, radius: radius)
    }

    private func drawTrack(context: GraphicsContext, centre: CGPoint, radius: CGFloat, thickness: CGFloat) {
        var track = Path()
        track.addArc(center: centre, radius: radius,
                     startAngle: .degrees(startAngle),
                     endAngle: .degrees(startAngle + sweep), clockwise: false)
        context.stroke(track, with: .color(Palette.wash(0.07)),
                       style: StrokeStyle(lineWidth: thickness, lineCap: .round))
    }

    private func drawFill(context: GraphicsContext, centre: CGPoint, radius: CGFloat, thickness: CGFloat) {
        guard fraction > 0.001 else { return }
        let endAngle = startAngle + sweep * fraction
        var filled = Path()
        filled.addArc(center: centre, radius: radius,
                      startAngle: .degrees(startAngle),
                      endAngle: .degrees(endAngle), clockwise: false)
        let start = point(centre: centre, radius: radius, degrees: startAngle)
        let end = point(centre: centre, radius: radius, degrees: endAngle)
        let shading = Gradient(colors: [accent, accentEnd])

        // Soft glow under the value arc, like a lit gauge band.
        var glow = context
        glow.addFilter(.blur(radius: 10))
        glow.stroke(filled, with: .color(accent.opacity(0.45)),
                    style: StrokeStyle(lineWidth: thickness, lineCap: .round))
        context.stroke(filled, with: .linearGradient(shading, startPoint: start, endPoint: end),
                       style: StrokeStyle(lineWidth: thickness, lineCap: .round))
    }

    /// Reference tick set: dense where people measure, coarse at the top.
    private var tickValues: [Double] {
        let preset: [Double] = [0, 5, 10, 25, 50, 100, 250, 500, 750,
                                1000, 1500, 2000, 2500, 3000, 4000, 5000, 7500, 10000]
        // Everything reasonably below the top, then the top itself: keeps the last
        // two labels apart instead of crowding them at the end of the arc.
        var ticks = preset.filter { $0 <= scale * 0.78 }
        ticks.append(scale)
        return ticks
    }

    private func drawTicks(context: GraphicsContext, centre: CGPoint, radius: CGFloat, thickness: CGFloat) {
        let labelRadius = radius - thickness * 0.5 - 15
        for tick in tickValues {
            let degrees = startAngle + sweep * Self.position(tick / scale)
            // Small inner tick mark
            var mark = Path()
            mark.move(to: point(centre: centre, radius: radius - thickness * 0.5, degrees: degrees))
            mark.addLine(to: point(centre: centre, radius: radius - thickness * 0.5 - 4, degrees: degrees))
            context.stroke(mark, with: .color(Palette.wash(0.35)),
                           style: StrokeStyle(lineWidth: 1.2, lineCap: .round))

            let text = Text(scaleLabel(tick))
                .font(.mono(10, .semibold))
                .foregroundColor(Palette.wash(0.82))
            context.draw(text, at: point(centre: centre, radius: labelRadius, degrees: degrees), anchor: .center)
        }
    }

    private func drawPeak(context: GraphicsContext, centre: CGPoint, radius: CGFloat, thickness: CGFloat) {
        guard peakFraction > 0.01 else { return }
        let degrees = startAngle + sweep * peakFraction
        let dotRadius = thickness * 0.5 + 8
        let dot = CGRect(x: centre.x + dotRadius * cos(degrees * .pi / 180) - 2.5,
                         y: centre.y + dotRadius * sin(degrees * .pi / 180) - 2.5,
                         width: 5, height: 5)
        context.fill(Path(ellipseIn: dot), with: .color(Palette.amber))
    }

    private func drawNeedle(context: GraphicsContext, centre: CGPoint, radius: CGFloat) {
        let degrees = startAngle + sweep * fraction
        let radians = degrees * .pi / 180
        let nx = CGFloat(-sin(radians))
        let ny = CGFloat(cos(radians))

        // Tapered wedge: widest near the pivot, thin at the tip, short tail behind.
        let tip = point(centre: centre, radius: radius * 0.80, degrees: degrees)
        let pivot = point(centre: centre, radius: 0, degrees: degrees)
        let tail = point(centre: centre, radius: -radius * 0.14, degrees: degrees)
        let tipHalf: CGFloat = 0.9
        let shoulderHalf: CGFloat = 5.6
        let tailHalf: CGFloat = 4.2

        var wedge = Path()
        wedge.move(to: CGPoint(x: tip.x + nx * tipHalf, y: tip.y + ny * tipHalf))
        wedge.addLine(to: CGPoint(x: pivot.x + nx * shoulderHalf, y: pivot.y + ny * shoulderHalf))
        wedge.addLine(to: CGPoint(x: tail.x + nx * tailHalf, y: tail.y + ny * tailHalf))
        wedge.addLine(to: CGPoint(x: tail.x - nx * tailHalf, y: tail.y - ny * tailHalf))
        wedge.addLine(to: CGPoint(x: pivot.x - nx * shoulderHalf, y: pivot.y - ny * shoulderHalf))
        wedge.addLine(to: CGPoint(x: tip.x - nx * tipHalf, y: tip.y - ny * tipHalf))
        wedge.closeSubpath()

        var shadowed = context
        shadowed.addFilter(.shadow(color: .black.opacity(0.5), radius: 6, x: 0, y: 3))
        let needleShading = Gradient(colors: [Palette.wash(0.55), Palette.wash(0.98)])
        shadowed.fill(wedge, with: .linearGradient(needleShading, startPoint: pivot, endPoint: tip))

        let hub = CGRect(x: centre.x - 4.5, y: centre.y - 4.5, width: 9, height: 9)
        context.fill(Path(ellipseIn: hub), with: .color(Palette.wash(0.9)))
    }

    private func point(centre: CGPoint, radius: CGFloat, degrees: Double) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: centre.x + radius * cos(radians), y: centre.y + radius * sin(radians))
    }

    private var displayValue: String {
        speedNumber(value, digits: value >= 100 ? 0 : 1)
    }

    private func scaleLabel(_ number: Double) -> String {
        guard number >= 1000 else { return speedNumber(number, digits: 0) }
        let thousands = number / 1000
        if thousands == thousands.rounded() {
            return speedNumber(thousands, digits: 0) + "k"
        }
        return speedNumber(thousands, digits: 1) + "k"
    }
}

extension SpeedTestResult {
    /// Fixed numbers for the snapshot harness and the docs screenshots.
    static let sample = SpeedTestResult(
        server: SpeedTestServer(name: "Cloudflare", location: "Frankfurt", colo: "FRA", country: "DE"),
        direction: .both,
        durationSeconds: 10,
        parallelStreams: 6,
        downloadMbps: 486.2,
        uploadMbps: 38.7,
        downloadPeakMbps: 521.0,
        uploadPeakMbps: 44.2,
        downloadBytes: 608_000_000,
        uploadBytes: 48_000_000,
        latencyIdleMs: 11.8,
        latencyLoadedMs: 24.6,
        jitterMs: 1.4,
        stabilityPercent: 94,
        measuredAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    /// A fixed reading series: a download ramp that settles, then a lower upload.
    static let sampleUpdates: [SpeedTestUpdate] = {
        var series: [SpeedTestUpdate] = []
        for index in 0..<100 {
            let ramp = min(1.0, Double(index) / 12)
            let wobble = 0.97 + 0.05 * sin(Double(index) / 2.6)
            let value = (486 * ramp * wobble * 10).rounded() / 10
            series.append(SpeedTestUpdate(stage: .download, elapsed: Double(index) * 0.1, duration: 10,
                                          instantMbps: value, smoothedMbps: value,
                                          averageMbps: (486 * ramp * 10).rounded() / 10, peakMbps: 521,
                                          loadedLatencyMs: 24.6, idleLatencyMs: 11.8,
                                          bytes: Int64(index) * 6_000_000))
        }
        for index in 0..<40 {
            let ramp = min(1.0, Double(index) / 5)
            let value = (38.7 * ramp * 10).rounded() / 10
            series.append(SpeedTestUpdate(stage: .upload, elapsed: Double(index) * 0.1, duration: 6,
                                          instantMbps: value, smoothedMbps: value,
                                          averageMbps: value, peakMbps: 44.2,
                                          loadedLatencyMs: 24.6, idleLatencyMs: 11.8,
                                          bytes: Int64(index) * 1_000_000))
        }
        return series
    }()
}
