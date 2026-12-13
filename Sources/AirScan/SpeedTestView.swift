import SwiftUI
import AirScanCore

/// Download/upload/latency against Cloudflare's public speed endpoints.
///
/// This is the only part of the app that talks to a server, which is why it is a
/// panel the user opens and starts by hand rather than anything automatic.
struct SpeedTestView: View {
    /// Snapshot and preview seam: a fixed result renders the finished state without
    /// a network call, which is also how the docs screenshots stay deterministic.
    var preview: SpeedTestResult? = nil
    var previewPhase: SpeedTestPhase = .done

    @Environment(\.dismiss) private var dismiss
    @State private var phase: SpeedTestPhase = .idle
    @State private var result: SpeedTestResult?
    @State private var failure: String?
    @State private var running = false
    @State private var job: Task<Void, Never>?

    private var shown: SpeedTestResult? { preview ?? result }
    private var shownPhase: SpeedTestPhase { preview != nil ? previewPhase : phase }

    var body: some View {
        ZStack {
            AppBackground()

            VStack(alignment: .leading, spacing: 14) {
                header
                metrics
                status
                Spacer(minLength: 0)
                footer
            }
            .padding(22)
        }
        .frame(width: 520, height: 272)
        .environment(\.colorScheme, .dark)
        .onDisappear { job?.cancel() }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Speed test")
                .font(.display(22, .bold))
                .foregroundStyle(Palette.text)
            Text("Cloudflare's public endpoints · nothing about you is sent")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.textTertiary)
        }
    }

    // MARK: Numbers

    private var metrics: some View {
        HStack(spacing: 10) {
            tile("Download", value: shown.map { format($0.downloadMbps) } ?? "—", unit: "Mbps",
                 tint: Palette.cyan, symbol: "arrow.down")
            tile("Upload", value: shown.map { format($0.uploadMbps) } ?? "—", unit: "Mbps",
                 tint: Palette.violet, symbol: "arrow.up")
            tile("Latency", value: shown.map { format($0.latencyMs) } ?? "—", unit: "ms",
                 tint: Palette.mint, symbol: "waveform.path")
        }
    }

    private func tile(_ label: String, value: String, unit: String,
                      tint: Color, symbol: String) -> some View {
        GlassCard(padding: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(tint)
                    Text(label)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Palette.textTertiary)
                        .textCase(.uppercase)
                        .kerning(0.5)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.display(26, .bold))
                        .foregroundStyle(Palette.text)
                        .contentTransition(.numericText())
                    Text(unit)
                        .font(.mono(9.5, .medium))
                        .foregroundStyle(Palette.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Status

    @ViewBuilder
    private var status: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if running && preview == nil {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.7)
                        .frame(width: 12, height: 12)
                }
                Text(shownPhase.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(running ? Palette.textSecondary : Palette.textTertiary)
                Spacer()
                if let shown {
                    Text(shown.server.name)
                        .font(.mono(10, .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                }
            }

            if let failure {
                Text(failure)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Palette.rose)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let shown {
                Text(detail(shown))
                    .font(.mono(9.5, .regular))
                    .foregroundStyle(Palette.textTertiary)
            } else {
                Text("25 MB down, 10 MB up, four probes for latency. Takes a few seconds on a fast line.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func detail(_ result: SpeedTestResult) -> String {
        let stamp = result.measuredAt.formatted(date: .omitted, time: .standard)
        return "\(result.downloadBytes / 1_000_000) MB down · \(result.uploadBytes / 1_000_000) MB up · measured \(stamp)"
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                start()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: running ? "hourglass" : "bolt.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(running ? "Running…" : (shown == nil ? "Start test" : "Run again"))
                }
            }
            .buttonStyle(AccentButtonStyle(compact: true))
            .disabled(running && preview == nil)
            .keyboardShortcut(.defaultAction)

            if running && preview == nil {
                Button("Cancel") { job?.cancel(); finish(nil) }
                    .buttonStyle(GhostButtonStyle(tint: Palette.textSecondary))
            }

            Spacer()

            Button("Close") { dismiss() }
                .buttonStyle(GhostButtonStyle(tint: Palette.textSecondary))
                .keyboardShortcut(.cancelAction)
        }
    }

    // MARK: Run

    private func start() {
        guard !running, preview == nil else { return }
        running = true
        failure = nil
        result = nil
        phase = .latency

        job = Task {
            let runner = SpeedTestRunner(transport: URLSessionTransport())
            do {
                let measured = try await runner.run { next in
                    Task { @MainActor in
                        if !Task.isCancelled { phase = next }
                    }
                }
                await MainActor.run { result = measured; phase = .done; running = false }
            } catch is CancellationError {
                await MainActor.run { finishState() }
            } catch {
                await MainActor.run {
                    failure = message(for: error)
                    finishState()
                }
            }
        }
    }

    private func message(for error: Error) -> String {
        if let speedError = error as? SpeedTestError {
            switch speedError {
            case .badStatus(let code):
                return "The speed endpoint answered \(code). Try again in a minute."
            case .emptyPayload:
                return "The speed endpoint returned no data."
            }
        }
        let text = (error as NSError).localizedDescription
        return text.isEmpty ? "The test could not finish." : "Could not reach speed.cloudflare.com — \(text)"
    }

    private func finish(_ value: SpeedTestResult?) {
        result = value
        finishState()
    }

    private func finishState() {
        running = false
        if result == nil { phase = .idle }
    }

    private func format(_ value: Double) -> String {
        value >= 100 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }
}

extension SpeedTestResult {
    /// Fixed numbers for the snapshot harness and the docs screenshots.
    static let sample = SpeedTestResult(
        server: SpeedTestServer(colo: "AMS", city: "Amsterdam", country: "NL"),
        latencyMs: 12.4,
        downloadMbps: 486.2,
        uploadMbps: 38.7,
        downloadBytes: 25_000_000,
        uploadBytes: 10_000_000,
        measuredAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
}
