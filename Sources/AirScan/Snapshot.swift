import SwiftUI
import AppKit
import AirScanCore

/// Renders the real views offscreen to PNG. `ImageRenderer` needs no window and
/// no Screen Recording permission, so this is the visual proof for UI work.
@MainActor
enum Snapshot {
    static var directory: URL? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--snapshot"),
              args.index(after: index) < args.endIndex else { return nil }
        let path = (args[args.index(after: index)] as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var wantsLive: Bool { CommandLine.arguments.contains("--live") }

    /// 1440×900 pt at scale 2 = 2880×1800 px, one of the screenshot sizes the
    /// App Store accepts for macOS.
    static func renderAppStoreShots(into dir: URL) {
        let size = CGSize(width: 1440, height: 900)
        let saved = AppSettings.shared.language

        // 2880x1800 (2x) per screenshot; English for en-GB, German for de-DE.
        for (language, tag) in [(AppLanguage.english, "en"), (AppLanguage.german, "de")] {
            AppSettings.shared.language = language

            let main = demoModel()
            main.appStorePresentation = true
            render(RootView(model: main), name: "airscan-store-1-networks-\(tag).png",
                   size: size, to: dir, rowLimit: 11)

            let channels = demoModel()
            channels.appStorePresentation = true
            channels.section = .channels
            channels.channelsBand = .band5
            channels.inspectorVisible = false
            render(RootView(model: channels), name: "airscan-store-2-channels-\(tag).png",
                   size: size, to: dir)

            let combined = demoModel()
            combined.appStorePresentation = true
            combined.setShowChannelsPanel(true)
            combined.channelsBand = .band24
            render(RootView(model: combined), name: "airscan-store-3-combined-\(tag).png",
                   size: size, to: dir, rowLimit: 9)

            let speed = demoModel()
            speed.appStorePresentation = true
            speed.section = .speedTest
            speed.speedTestPreview = .sample
            speed.speedTestPreviewUpdates = SpeedTestResult.sampleUpdates
            render(RootView(model: speed), name: "airscan-store-4-speedtest-\(tag).png",
                   size: size, to: dir)

            // (no separate inspector shot: its width is not a valid store size;
            // the inspector is visible in the networks shot)

            let light = demoModel()
            light.appStorePresentation = true
            render(RootView(model: light), name: "airscan-store-6-light-\(tag).png", size: size, to: dir,
                   background: Color(red: 0.965, green: 0.973, blue: 0.984), rowLimit: 11, scheme: .light)
        }
        AppSettings.shared.language = saved
        print("app store screenshots written to \(dir.path)")
    }

    static func renderAll(into dir: URL, live: Bool) {
        let windowSize = CGSize(width: 1440, height: 900)

        // 1 — networks, inspector open, first row selected
        let main = demoModel()
        render(RootView(model: main), name: "01-networks.png", size: windowSize, to: dir)

        // 2 — filtered by name
        let filtered = demoModel()
        filtered.filter.query = "FRITZ"
        render(RootView(model: filtered), name: "02-filtered-name.png", size: windowSize, to: dir)

        // 3 — advanced filter panel open: band + security + signal floor + frequency window
        let advanced = demoModel()
        advanced.advancedFiltersExpanded = true
        advanced.filter.securityGroups = [.wpa2, .wpa3]
        advanced.filter.minRSSI = -80
        advanced.setFrequencyRange(5170...5330)
        render(RootView(model: advanced), name: "03-filters-open.png", size: windowSize, to: dir)

        // 3b — hidden access points are off by default; this is the opt-in state
        let hidden = demoModel()
        hidden.advancedFiltersExpanded = true
        hidden.setShowHidden(true)
        render(RootView(model: hidden), name: "03b-hidden-shown.png", size: windowSize, to: dir)

        // 3c — networks and channels on one page (taller window, fewer rows)
        let combined = demoModel()
        combined.setShowChannelsPanel(true)
        combined.channelsBand = .band5
        render(
            RootView(model: combined),
            name: "03c-combined.png",
            size: CGSize(width: 1280, height: 1060),
            to: dir,
            rowLimit: 10
        )

        // 4…6 — channel analysis per band
        let bands: [(WiFiBand, String)] = [
            (.band5, "04-channels-5ghz.png"),
            (.band24, "05-channels-24ghz.png"),
            (.band6, "06-channels-6ghz.png"),
        ]
        for (band, name) in bands {
            let model = demoModel()
            model.section = .channels
            model.channelsBand = band
            model.inspectorVisible = false
            render(RootView(model: model), name: name, size: windowSize, to: dir)
        }

        // 7 — about panel
        render(AboutView(), name: "07-about.png", size: AboutView.panelSize, to: dir)

        // 07b — Help window, first topic
        render(HelpView(router: HelpRouter()),
               name: "07b-help.png", size: CGSize(width: 940, height: 640), to: dir)

        // 8 — inspector close-up
        let inspector = demoModel()
        render(
            InspectorView(model: inspector),
            name: "08-inspector.png",
            size: CGSize(width: Metrics.inspectorWidth, height: 800),
            to: dir,
            background: Palette.ink
        )

        // 9 — empty filter result
        let empty = demoModel()
        empty.filter.query = "no-such-network"
        render(RootView(model: empty), name: "09-empty-filter.png", size: windowSize, to: dir)

        // 10 — scanning state
        let scanning = AppModel()
        scanning.state = .scanning
        render(RootView(model: scanning), name: "10-scanning.png", size: windowSize, to: dir)

        // 11 — real hardware, names withheld without Location access
        if live, let result = liveResult() {
            let liveModel = AppModel()
            liveModel.ingest(result)
            liveModel.selectedID = liveModel.visibleNetworks.first?.id
            render(RootView(model: liveModel), name: "11-live.png", size: windowSize, to: dir)
            print("live: \(result.networks.count) networks, names redacted: \(result.namesRedacted)")

            // 12 — the same live data narrowed to the U-NII-1 window
            let windowModel = AppModel()
            windowModel.ingest(result)
            windowModel.setFrequencyRange(5150...5250)
            windowModel.selectedID = windowModel.visibleNetworks.first?.id
            render(RootView(model: windowModel), name: "12-live-uni1.png", size: windowSize, to: dir)
        }

        // 13 — speed test page inside the shell, so the sidebar entry is part of
        // the evidence; fixed numbers and a fixed reading curve, no network
        let speed = demoModel()
        speed.section = .speedTest
        speed.speedTestPreview = .sample
        speed.speedTestPreviewUpdates = SpeedTestResult.sampleUpdates
        render(RootView(model: speed), name: "13-speedtest.png", size: windowSize, to: dir)

        // 13a — mid-download: the prominent progress bar under the header
        let runningUpdate = SpeedTestUpdate(stage: .download, elapsed: 4.2, duration: 10,
                                            instantMbps: 212.4, smoothedMbps: 188.6,
                                            averageMbps: 171.2, peakMbps: 226.0,
                                            loadedLatencyMs: 34, idleLatencyMs: 11, bytes: 96_000_000)
        render(SpeedTestView(previewRunning: runningUpdate), name: "13a-speedtest-running.png",
               size: CGSize(width: 1120, height: 780), to: dir)

        // 13b — the same page with the options drawer open
        let speedOptions = demoModel()
        speedOptions.section = .speedTest
        speedOptions.speedTestPreview = .sample
        speedOptions.speedTestPreviewUpdates = SpeedTestResult.sampleUpdates
        speedOptions.speedTestPreviewShowsOptions = true
        render(RootView(model: speedOptions), name: "13b-speedtest-options.png", size: windowSize, to: dir)

        // 13c — provider menu open, to prove the panel is opaque over the page
        let speedMenu = demoModel()
        speedMenu.section = .speedTest
        speedMenu.speedTestPreview = .sample
        speedMenu.speedTestPreviewUpdates = SpeedTestResult.sampleUpdates
        speedMenu.speedTestPreviewShowsServerMenu = true
        render(RootView(model: speedMenu), name: "13c-speedtest-server-menu.png", size: windowSize, to: dir)

        // 13d — the same menu with the M-Lab server list locate returned
        let mlabMenu = demoModel()
        mlabMenu.section = .speedTest
        mlabMenu.speedTestPreview = .sample
        mlabMenu.speedTestPreviewUpdates = SpeedTestResult.sampleUpdates
        mlabMenu.speedTestPreviewShowsServerMenu = true
        mlabMenu.speedTestPreviewMLabServers = [
            MLabServer(server: SpeedTestServer(name: "M-Lab", location: "Zurich", country: "CH"),
                       download: URL(string: "wss://ndt-mlab2-zrh03.example/ndt/v7/download")!,
                       upload: URL(string: "wss://ndt-mlab2-zrh03.example/ndt/v7/upload")!,
                       machine: "ndt-mlab2-zrh03.mlab-oti.measurement-lab.org"),
            MLabServer(server: SpeedTestServer(name: "M-Lab", location: "Frankfurt", country: "DE"),
                       download: URL(string: "wss://ndt-fra396982.example/ndt/v7/download")!,
                       upload: URL(string: "wss://ndt-fra396982.example/ndt/v7/upload")!,
                       machine: "ndt-fra396982-229f6875.googleoim.autojoin.measurement-lab.org"),
            MLabServer(server: SpeedTestServer(name: "M-Lab", location: "Amsterdam", country: "NL"),
                       download: URL(string: "wss://ndt-ams123.example/ndt/v7/download")!,
                       upload: URL(string: "wss://ndt-ams123.example/ndt/v7/upload")!,
                       machine: "ndt-ams123-931ce2d5.equinix.autojoin.measurement-lab.org"),
        ]
        render(RootView(model: mlabMenu), name: "13d-speedtest-mlab-servers.png", size: windowSize, to: dir)

        // 14 — Preferences window (appearance + text size)
        render(PreferencesView(settings: AppSettings.shared), name: "14-preferences.png",
               size: CGSize(width: 680, height: 400), to: dir)

        // 15 — the same networks page in light appearance
        let light = demoModel()
        render(RootView(model: light), name: "15-networks-light.png", size: windowSize, to: dir,
               background: Color(red: 0.965, green: 0.973, blue: 0.984), scheme: .light)

        // 15b/15c — borders and chips in light appearance on the other pages
        let lightSpeed = demoModel()
        lightSpeed.section = .speedTest
        lightSpeed.speedTestPreview = .sample
        lightSpeed.speedTestPreviewUpdates = SpeedTestResult.sampleUpdates
        render(RootView(model: lightSpeed), name: "15b-speedtest-light.png", size: windowSize, to: dir,
               background: Color(red: 0.965, green: 0.973, blue: 0.984), scheme: .light)

        let lightChannels = demoModel()
        lightChannels.section = .channels
        lightChannels.channelsBand = .band5
        render(RootView(model: lightChannels), name: "15c-channels-light.png", size: windowSize, to: dir,
               background: Color(red: 0.965, green: 0.973, blue: 0.984), scheme: .light)

        // 25 — keyboard shortcuts overview (⌘/)
        render(ShortcutsView(), name: "25-shortcuts.png", size: ShortcutsView.panelSize, to: dir)

        // 26 — What's new sheet after an update
        let whatsNewModel = demoModel()
        render(WhatsNewView(model: whatsNewModel), name: "26-whatsnew.png",
               size: CGSize(width: 420, height: 470), to: dir)

        // 24 — Before & After: empty state, comparison, and the empty-state page
        let baEmpty = demoModel()
        baEmpty.section = .after
        baEmpty.baseline = nil
        render(RootView(model: baEmpty), name: "24a-beforeafter-empty.png", size: windowSize, to: dir)

        let baCompare = demoModel()
        baCompare.section = .after
        baCompare.speedTestPreview = .sample
        baCompare.speedTestPreviewUpdates = SpeedTestResult.sampleUpdates
        if let baseline = SurveyBaseline.capture(networks: baCompare.networks,
                                                 connected: baCompare.interface,
                                                 speed: .sample,
                                                 serverName: "Cloudflare") {
            baCompare.baseline = baseline
        }
        // Simulate "after": weaker signal, another channel, slower throughput
        baCompare.interface.rssi = baCompare.interface.rssi + 6
        baCompare.interface.channel = 44
        render(RootView(model: baCompare), name: "24b-beforeafter-compare.png", size: windowSize, to: dir)

        // 23 — grouped by network name: mesh / multiband access points collapsed
        // under one SSID row
        let grouped = demoModel()
        grouped.groupByName = true
        render(RootView(model: grouped), name: "23-networks-grouped.png", size: windowSize, to: dir)

        // 22 — percent signal display: the Signal column carries the percentage,
        // so the Quality column is reclaimed
        let savedDisplay = AppSettings.shared.signalDisplay
        AppSettings.shared.signalDisplay = .percent
        render(RootView(model: demoModel()), name: "22-networks-percent.png", size: windowSize, to: dir)
        AppSettings.shared.signalDisplay = savedDisplay

        // 21 — the networks page at the largest text size (1.5x): chrome, columns
        // and rows scale with it, nothing clips at the derived window minimum
        let savedTextSize = AppSettings.shared.textSize
        AppSettings.shared.textSize = .largest
        render(RootView(model: demoModel()), name: "21-networks-largest.png",
               size: CGSize(width: 1880, height: 1160), to: dir)
        AppSettings.shared.textSize = savedTextSize

        // 16/17 — interface language proof: German and French, plus the German help
        let savedLanguage = AppSettings.shared.language
        AppSettings.shared.language = .german
        render(RootView(model: demoModel()), name: "16-networks-de.png", size: windowSize, to: dir)
        render(HelpView(router: HelpRouter()), name: "16b-help-de.png",
               size: CGSize(width: 940, height: 640), to: dir)
        AppSettings.shared.language = .french
        render(RootView(model: demoModel()), name: "17-networks-fr.png", size: windowSize, to: dir)
        AppSettings.shared.language = .japanese
        render(RootView(model: demoModel()), name: "18-networks-ja.png", size: windowSize, to: dir)
        AppSettings.shared.language = .spanish
        render(RootView(model: demoModel()), name: "19-networks-es.png", size: windowSize, to: dir)
        AppSettings.shared.language = savedLanguage

        print("snapshots written to \(dir.path)")
    }

    // MARK: Helpers

    static func demoModel() -> AppModel {
        let model = AppModel()
        model.prepareDemoSynchronously()
        model.selectedID = model.networks.first?.id
        return model
    }

    /// Blocking scan for the renderer. The scanner runs on its own queue, so
    /// waiting on the main thread does not deadlock it.
    static func liveResult() -> ScanResult? {
        final class Box: @unchecked Sendable { var value: ScanResult? }
        let box = Box()
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            box.value = try? await CoreWiFiScanner().scan()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 40)
        return box.value
    }

    static func render<V: View>(
        _ view: V,
        name: String,
        size: CGSize,
        to dir: URL,
        background: Color = Palette.inkDeep,
        rowLimit: Int = 10,
        scheme: ColorScheme = .dark,
        textScale: CGFloat = CGFloat(TextSizeSetting.default.scale)
    ) {
        let content = view
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, scheme)
            .environment(\.textScale, textScale)
            .environment(\.snapshotMode, true)
            .environment(\.snapshotRowLimit, rowLimit)
            .background(background)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let cgImage = renderer.cgImage else {
            print("✗ \(name): ImageRenderer returned nil")
            return
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            print("✗ \(name): PNG encoding failed")
            return
        }
        try? data.write(to: dir.appendingPathComponent(name))
        print("✓ \(name) \(cgImage.width)×\(cgImage.height)")
    }
}
