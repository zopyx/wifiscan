import SwiftUI
import AirScanCore

/// Download/upload/latency against a public speed test backend.
///
/// The only part of AirScan that talks to a server, so it runs for a fixed span
/// the user chooses, streams a reading every 200 ms into a tachometer, and names
/// the server it measured against.
struct SpeedTestView: View {
    /// Snapshot seam: fixed numbers render the finished state without a network call.
    var preview: SpeedTestResult? = nil
    var previewSamples: [SpeedSample] = []

    @State private var backend: SpeedTestBackend = .cloudflare
    @State private var duration: Double = 15
    @State private var phase: SpeedTestPhase = .idle
    @State private var server: SpeedTestServer?
    @State private var samples: [SpeedSample] = []
    @State private var result: SpeedTestResult?
    @State private var failure: String?
    @State private var running = false
    @State private var job: Task<Void, Never>?
    @State private var picker: PickerKind?

    private var shownResult: SpeedTestResult? { preview ?? result }
    private var shownSamples: [SpeedSample] { preview != nil ? previewSamples : samples }
    private var shownPhase: SpeedTestPhase { preview != nil ? .done : phase }
    private var shownServer: SpeedTestServer? { preview?.server ?? server }

    /// The needle follows the active phase; when idle or finished it rests on the
    /// number the user cares about, the download average.
    private var needleValue: Double {
        if let last = shownSamples.last, shownPhase == .download || shownPhase == .upload {
            return last.mbps
        }
        return shownResult?.downloadMbps ?? shownSamples.last?.mbps ?? 0
    }

    private var peakValue: Double {
        max(shownResult?.downloadPeakMbps ?? 0,
            shownSamples.map(\.peak).max() ?? 0,
            needleValue)
    }

    private var gaugeScale: Double {
        let needed = max(peakValue, 10) * 1.15
        for candidate in [25.0, 50, 100, 250, 500, 1000, 2000, 5000, 10000] where candidate >= needed {
            return candidate
        }
        return 10000
    }

    private var gaugeLabel: String {
        switch shownPhase {
        case .upload: return "Upload"
        case .download: return "Download"
        case .done: return "Download average"
        case .latency, .connecting: return "Connecting"
        case .idle: return "Mbps"
        }
    }

    var body: some View {
        ZStack {
            AppBackground()

            VStack(alignment: .leading, spacing: 16) {
                header
                HStack(alignment: .top, spacing: 22) {
                    gauge
                    side
                }
                Spacer(minLength: 0)
                notes
                footer
            }
            .padding(.horizontal, 26)
            .padding(.top, 18)
            .padding(.bottom, 20)
        }
        .environment(\.colorScheme, .dark)
        .onDisappear { job?.cancel() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Speed test")
                    .font(.display(24, .bold))
                    .foregroundStyle(Palette.text)
                Text(shownServer?.display ?? "Not measured yet — pick a server and start")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            serverPicker
            durationPicker
        }
    }

    private var serverPicker: some View {
        // Not a `Menu`: AppKit-backed controls rasterise as yellow blocks in the
        // snapshot harness, so the list is drawn with Text rows instead.
        Button {
            picker = picker == .server ? nil : .server
        } label: {
            chip(symbol: "server.rack", title: backend.name, detail: backend.location)
        }
        .buttonStyle(.plain)
        .disabled(running)
        .help("Choose the speed test server")
        .overlay(alignment: .topTrailing) {
            if picker == .server {
                optionList(SpeedTestBackend.catalog.map { ($0.id, $0.name, $0.location, $0 == backend) }) { id in
                    if let found = SpeedTestBackend.backend(id: id) { backend = found }
                    picker = nil
                }
            }
        }
    }

    private var durationPicker: some View {
        Button {
            picker = picker == .duration ? nil : .duration
        } label: {
            chip(symbol: "timer", title: "\(Int(duration)) s", detail: "per direction")
        }
        .buttonStyle(.plain)
        .disabled(running)
        .help("How long each direction is measured")
        .overlay(alignment: .topTrailing) {
            if picker == .duration {
                optionList([8.0, 15, 30].map { (String(Int($0)), "\(Int($0)) seconds", "per direction", $0 == duration) }) { id in
                    if let value = Double(id) { duration = value }
                    picker = nil
                }
            }
        }
    }

    /// Rows of a dropped-down list, drawn rather than handed to AppKit.
    private func optionList(_ options: [(id: String, title: String, detail: String, selected: Bool)],
                            onPick: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(options, id: \.id) { option in
                Button {
                    onPick(option.id)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: option.selected ? "checkmark" : "circle")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(option.selected ? Palette.mint : Palette.textTertiary.opacity(0.5))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.text)
                            if option.detail != "per direction" {
                                Text(option.detail)
                                    .font(.mono(9, .medium))
                                    .foregroundStyle(Palette.textTertiary)
                            }
                        }
                        Spacer(minLength: 10)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(minWidth: 214, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(option.selected ? Palette.surfaceHover : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Palette.ink.opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        .offset(y: 34)
        .zIndex(10)
    }

    private func chip(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Palette.textTertiary)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.text)
            Text(detail)
                .font(.mono(9.5, .medium))
                .foregroundStyle(Palette.textTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Palette.surfaceStrong)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
    }

    // MARK: Gauge

    private var gauge: some View {
        TachoGauge(value: needleValue,
                   peak: peakValue,
                   scale: gaugeScale,
                   label: gaugeLabel,
                   phase: shownPhase)
            .frame(width: 330, height: 268)
    }

    // MARK: Side column

    private var side: some View {
        VStack(alignment: .leading, spacing: 12) {
            statRow("Download", value: shownResult.map { format($0.downloadMbps) } ?? live(.download), unit: "Mbps",
                    detail: shownResult.map { "peak \(format($0.downloadPeakMbps))" } ?? peakDetail(.download),
                    tint: Palette.cyan)
            statRow("Upload", value: shownResult.map { format($0.uploadMbps) } ?? live(.upload), unit: "Mbps",
                    detail: shownResult.map { "peak \(format($0.uploadPeakMbps))" } ?? peakDetail(.upload),
                    tint: Palette.violet)
            statRow("Latency", value: shownResult.map { format($0.latencyMs) } ?? "—", unit: "ms",
                    detail: shownResult == nil ? "fastest of five probes" : "against \(shownServer?.colo ?? "the edge")",
                    tint: Palette.mint)

            sparkline

            if let failure {
                Text(failure)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Palette.rose)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let shownResult {
                Text(summary(shownResult))
                    .font(.mono(9.5, .regular))
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Each direction runs for \(Int(duration)) s so the line settles and the reading stops climbing. Nothing about you is sent.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: 420, alignment: .leading)
    }

    private func statRow(_ label: String, value: String, unit: String,
                         detail: String, tint: Color) -> some View {
        GlassCard(padding: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.5)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(value)
                        .font(.display(26, .bold))
                        .foregroundStyle(tint)
                        .contentTransition(.numericText())
                        .monospacedDigit()
                    Text(unit)
                        .font(.mono(9.5, .medium))
                        .foregroundStyle(Palette.textTertiary)
                    Spacer(minLength: 4)
                    Text(detail)
                        .font(.mono(9.5, .medium))
                        .foregroundStyle(Palette.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sparkline: some View {
        let points = shownSamples.suffix(80).map(\.mbps)
        return Canvas { context, size in
            guard points.count > 1 else { return }
            let peak = max(points.max() ?? 1, 1)
            var path = Path()
            for (index, value) in points.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(max(1, points.count - 1))
                let y = size.height - (size.height * CGFloat(value / peak))
                if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(Palette.cyan.opacity(0.85)), lineWidth: 1.5)
        }
        .frame(height: 34)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Palette.surface)
        )
        .overlay(alignment: .topLeading) {
            Text(shownSamples.isEmpty ? "live readings appear here" : "last \(min(80, shownSamples.count)) readings")
                .font(.mono(8.5, .medium))
                .foregroundStyle(Palette.textTertiary.opacity(0.8))
                .padding(5)
        }
    }

    /// Explains the three numbers the way the user will actually use them.
    private var notes: some View {
        HStack(alignment: .top, spacing: 10) {
            note(symbol: "waveform.path", tint: Palette.mint, title: "Latency",
                 body: "Round trip to the server. Above ~50 ms, calls and games feel it before throughput does.")
            note(symbol: "arrow.down", tint: Palette.cyan, title: "Download",
                 body: "Sustained over \(Int(duration)) s, so TCP ramp-up is excluded and the figure stops climbing.")
            note(symbol: "server.rack", tint: Palette.violet, title: "Server",
                 body: "Switch the server in the header to separate a slow line from a slow route to one network.")
        }
    }

    private func note(symbol: String, tint: Color, title: String, body: String) -> some View {
        GlassCard(padding: 11) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.textSecondary)
                }
                Text(body)
                    .font(.system(size: 9.5, weight: .regular))
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                running ? stop() : start()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: running ? "stop.fill" : "bolt.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(running ? "Stop" : (shownResult == nil ? "Start test" : "Run again"))
                }
            }
            .buttonStyle(AccentButtonStyle(compact: true))
            .keyboardShortcut(.defaultAction)
            .disabled(preview != nil)

            HStack(spacing: 6) {
                if running {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.7)
                        .frame(width: 12, height: 12)
                }
                Text(statusText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(running ? Palette.textSecondary : Palette.textTertiary)
            }

            Spacer()

            HStack(spacing: 5) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 9, weight: .bold))
                Text("Opt-in · nothing stored")
                    .font(.mono(9.5, .medium))
            }
            .foregroundStyle(Palette.textTertiary)
        }
    }

    private var statusText: String {
        switch shownPhase {
        case .idle: return "Ready"
        case .connecting: return "Contacting \(backend.name)…"
        case .latency: return "Measuring latency…"
        case .download: return "Download · \(elapsedText)"
        case .upload: return "Upload · \(elapsedText)"
        case .done: return "Done"
        }
    }

    private var elapsedText: String {
        guard let last = shownSamples.last else { return "0.0 s" }
        return String(format: "%.1f s of %.0f", last.elapsed, duration)
    }

    private func live(_ phase: SpeedTestPhase) -> String {
        guard shownPhase == phase, let last = shownSamples.last else { return "—" }
        return format(last.mbps)
    }

    private func peakDetail(_ phase: SpeedTestPhase) -> String {
        guard shownPhase == phase, let last = shownSamples.last else { return "instantaneous / average" }
        return "peak \(format(last.peak)) · avg \(format(last.average))"
    }

    private func summary(_ result: SpeedTestResult) -> String {
        let stamp = result.measuredAt.formatted(date: .omitted, time: .standard)
        let down = result.downloadBytes / 1_000_000
        let up = result.uploadBytes / 1_000_000
        return "\(down) MB down · \(up) MB up · measured \(stamp)"
    }

    // MARK: Run

    private func start() {
        guard !running else { return }
        running = true
        failure = nil
        result = nil
        samples = []
        server = nil
        phase = .connecting

        let plan = SpeedTestPlan(backend: backend,
                                 downloadSeconds: duration,
                                 uploadSeconds: max(6, duration * 0.7))

        job = Task { @MainActor in
            let runner = SpeedTestRunner(transport: URLSessionTransport(), plan: plan)
            let (events, continuation) = AsyncThrowingStream<SpeedTestEvent, Error>.makeStream()

            let work = Task.detached(priority: .userInitiated) {
                do {
                    _ = try await runner.run { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            do {
                for try await event in events { apply(event) }
            } catch is CancellationError {
                // Stopped by the user: keep whatever was measured.
            } catch {
                failure = message(for: error)
                if phase != .done { phase = .idle }
            }
            work.cancel()
            running = false
        }
    }

    private func stop() {
        job?.cancel()
        job = nil
        running = false
        if result == nil { phase = .idle }
    }

    private func apply(_ event: SpeedTestEvent) {
        switch event {
        case .phase(let next):
            phase = next
        case .server(let found):
            server = found
        case .sample(let sample):
            samples.append(sample)
            if samples.count > 400 { samples.removeFirst(samples.count - 400) }
        case .result(let measured):
            result = measured
            server = measured.server
            phase = .done
        }
    }

    private func message(for error: Error) -> String {
        if let speedError = error as? SpeedTestError {
            switch speedError {
            case .badStatus(let code):
                return "The server answered \(code). Try another server in the menu."
            case .noTraffic:
                return "No data moved — the server is reachable but returned nothing."
            }
        }
        let text = (error as NSError).localizedDescription
        return text.isEmpty ? "The test could not finish." : text
    }

    private func format(_ value: Double) -> String {
        value >= 100 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }
}

enum PickerKind: String, Hashable {
    case server
    case duration
}

// MARK: - Tachometer

/// Needle, arc and tick marks drawn with `Path` so it rasterises in `ImageRenderer`
/// (AppKit-backed gauges come out as blank blocks in the snapshot harness).
struct TachoGauge: View {
    var value: Double
    var peak: Double
    var scale: Double
    var label: String
    var phase: SpeedTestPhase

    private let startAngle: Double = 135
    private let sweep: Double = 270

    private var fraction: Double {
        guard scale > 0 else { return 0 }
        return min(1, max(0, value / scale))
    }

    private var peakFraction: Double {
        min(1, max(0, peak / scale))
    }

    var body: some View {
        ZStack {
            Canvas { context, size in
                let side = min(size.width, size.height * 1.22)
                let centre = CGPoint(x: size.width / 2, y: size.height * 0.55)
                let radius = side * 0.40
                let width = side * 0.052

                // Track
                var track = Path()
                track.addArc(center: centre, radius: radius,
                             startAngle: .degrees(startAngle),
                             endAngle: .degrees(startAngle + sweep), clockwise: false)
                context.stroke(track,
                               with: .color(.white.opacity(0.075)),
                               style: StrokeStyle(lineWidth: width, lineCap: .round))

                // Filled portion, cyan → mint, rose past 85 %
                if fraction > 0.001 {
                    var filled = Path()
                    filled.addArc(center: centre, radius: radius,
                                  startAngle: .degrees(startAngle),
                                  endAngle: .degrees(startAngle + sweep * fraction), clockwise: false)
                    let end = CGPoint(x: centre.x + radius * cos((startAngle + sweep * fraction) * .pi / 180),
                                      y: centre.y + radius * sin((startAngle + sweep * fraction) * .pi / 180))
                    let start = CGPoint(x: centre.x + radius * cos(startAngle * .pi / 180),
                                        y: centre.y + radius * sin(startAngle * .pi / 180))
                    context.stroke(filled,
                                   with: .linearGradient(Gradient(colors: [Palette.cyan, Palette.mint]),
                                                         startPoint: start, endPoint: end),
                                   style: StrokeStyle(lineWidth: width, lineCap: .round))
                }

                // Ticks: 11 marks, labels outside the arc so the track never covers them
                for index in 0...10 {
                    let angle = startAngle + sweep * Double(index) / 10
                    let radians = angle * .pi / 180
                    let major = index % 2 == 0
                    let outerRadius = radius - width * 1.15
                    let innerRadius = outerRadius - width * (major ? 0.95 : 0.55)
                    var tick = Path()
                    tick.move(to: CGPoint(x: centre.x + outerRadius * cos(radians),
                                          y: centre.y + outerRadius * sin(radians)))
                    tick.addLine(to: CGPoint(x: centre.x + innerRadius * cos(radians),
                                             y: centre.y + innerRadius * sin(radians)))
                    context.stroke(tick,
                                   with: .color(.white.opacity(major ? 0.42 : 0.18)),
                                   style: StrokeStyle(lineWidth: major ? 1.7 : 1, lineCap: .round))

                    if index % 5 == 0 {
                        let text = Text(scaleLabel(scale * Double(index) / 10))
                            .font(.mono(9, .semibold))
                            .foregroundColor(.white.opacity(0.5))
                        let labelRadius = radius + width * 1.05
                        context.draw(text,
                                     at: CGPoint(x: centre.x + labelRadius * cos(radians),
                                                 y: centre.y + labelRadius * sin(radians)),
                                     anchor: .center)
                    }
                }

                // Peak marker
                if peakFraction > 0.01 {
                    let angle = startAngle + sweep * peakFraction
                    let radians = angle * .pi / 180
                    var marker = Path()
                    marker.move(to: CGPoint(x: centre.x + (radius + width * 0.55) * cos(radians),
                                            y: centre.y + (radius + width * 0.55) * sin(radians)))
                    marker.addLine(to: CGPoint(x: centre.x + (radius + width * 1.45) * cos(radians),
                                               y: centre.y + (radius + width * 1.45) * sin(radians)))
                    context.stroke(marker,
                                   with: .color(Palette.amber),
                                   style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }

                // Needle
                let radians = (startAngle + sweep * fraction) * .pi / 180
                var needle = Path()
                needle.move(to: CGPoint(x: centre.x + radius * 0.10 * cos(radians + .pi),
                                        y: centre.y + radius * 0.10 * sin(radians + .pi)))
                needle.addLine(to: CGPoint(x: centre.x + radius * 0.93 * cos(radians),
                                           y: centre.y + radius * 0.93 * sin(radians)))
                context.stroke(needle,
                               with: .color(.white.opacity(0.92)),
                               style: StrokeStyle(lineWidth: 2.4, lineCap: .round))

                context.fill(Path(ellipseIn: CGRect(x: centre.x - 5.5, y: centre.y - 5.5, width: 11, height: 11)),
                             with: .color(.white.opacity(0.92)))
                context.fill(Path(ellipseIn: CGRect(x: centre.x - 2.5, y: centre.y - 2.5, width: 5, height: 5)),
                             with: .color(Palette.ink))
            }

            VStack(spacing: 3) {
                Text(label.uppercased())
                    .font(.mono(8.5, .semibold))
                    .kerning(0.8)
                    .foregroundStyle(Palette.textTertiary)
                Text(displayValue)
                    .font(.display(38, .bold))
                    .foregroundStyle(Palette.text)
                    .contentTransition(.numericText())
                    .monospacedDigit()
                Text("Mbps")
                    .font(.mono(9, .medium))
                    .foregroundStyle(Palette.textTertiary)
            }
            .offset(y: 6)
        }
    }

    private var displayValue: String {
        value >= 100 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }

    private func scaleLabel(_ value: Double) -> String {
        value >= 1000 ? String(format: "%.0fk", value / 1000)
            : (value >= 100 ? String(format: "%.0f", value) : String(format: "%.0f", value))
    }
}

extension SpeedTestResult {
    /// Fixed numbers for the snapshot harness and the docs screenshots.
    static let sample = SpeedTestResult(
        server: SpeedTestServer(name: "Cloudflare", location: "Frankfurt", colo: "FRA", country: "DE"),
        latencyMs: 12.4,
        downloadMbps: 486.2,
        uploadMbps: 38.7,
        downloadPeakMbps: 521.0,
        uploadPeakMbps: 44.2,
        downloadBytes: 912_000_000,
        uploadBytes: 33_000_000,
        measuredAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    static let sampleCurve: [SpeedSample] = (0..<60).map { index in
        let ramp = min(1.0, Double(index) / 12)
        let value = 486 * ramp * (0.97 + 0.06 * sin(Double(index) / 3))
        return SpeedSample(phase: .download,
                           mbps: (value * 10).rounded() / 10,
                           average: (486 * ramp * 10).rounded() / 10,
                           peak: 521,
                           elapsed: Double(index) * 0.2)
    }
}
