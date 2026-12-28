import SwiftUI
import AppKit
import AirScanCore

@main
struct AirScanApp: App {
    @State private var model = AppModel()
    @State private var help = HelpRouter()
    @State private var settings = AppSettings.shared

    init() {
        // AirScan is a single-window utility: without this AppKit adds
        // "New Tab", "Show Tab Bar", "Show All Tabs" and "Move Tab to New Window"
        // to the menus of every WindowGroup. Must run before any window exists.
        NSWindow.allowsAutomaticWindowTabbing = false
        // Deferred one runloop turn: NSApp is not fully set up inside App.init.
        Task { @MainActor in AppSettings.shared.applyAppearance() }
        SnapshotHook.runIfRequested()
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .task {
                    await model.bootstrap()
                    let arguments = CommandLine.arguments
                    if arguments.contains("--demo-flow") || arguments.contains("demo-flow") {
                        await runDemoFlow(model: model)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    model.persistNow()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 840)
        .commands { AppCommands(model: model, help: help) }

        MenuBarExtra(isInserted: Binding(get: { settings.showMenuBar },
                                         set: { settings.showMenuBar = $0 })) {
            MenuBarPanel(model: model)
        } label: {
            MenuBarLabel(monitor: MenuBarMonitor.shared)
        }

        Window("Wifi AirScan Help", id: "help") {
            HelpView(router: help)
                .environment(\.textScale, settings.textScale)
        }
        .defaultSize(width: 940, height: 640)
        .windowStyle(.hiddenTitleBar)

        Window("About \(AppInfo.name)", id: "about") {
            AboutView()
                .environment(\.textScale, settings.textScale)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        Settings {
            PreferencesView(settings: settings)
                .environment(\.textScale, 1)
        }
    }
}

/// Handles the two non-GUI entry points before the window ever appears.
private enum SnapshotHook {
    static func runIfRequested() {
        MainActor.assumeIsolated {
            if let index = CommandLine.arguments.firstIndex(of: "--help-markdown"),
               index + 1 < CommandLine.arguments.count {
                let path = CommandLine.arguments[index + 1]
                do {
                    try HelpContent.markdown().write(toFile: path, atomically: true, encoding: .utf8)
                    print("help: wrote \(path) (\(HelpContent.topics.count) topics)")
                } catch {
                    print("help: failed — \(error)")
                }
                exit(0)
            }
            if let dir = Snapshot.directory {
                if CommandLine.arguments.contains("--appstore") {
                    Snapshot.renderAppStoreShots(into: dir)
                } else {
                    Snapshot.renderAll(into: dir, live: Snapshot.wantsLive)
                }
                exit(0)
            }
            if CommandLine.arguments.contains("--json") {
                // Scripting / Shortcuts entry point: one scan, JSON on stdout.
                let semaphore = DispatchSemaphore(value: 0)
                Task.detached {
                    do {
                        let result = try await CoreWiFiScanner().scan()
                        print(CLIReport.json(for: result))
                    } catch {
                        print("{\"error\": \"\(error.localizedDescription)\"}")
                    }
                    semaphore.signal()
                }
                _ = semaphore.wait(timeout: .now() + 60)
                exit(0)
            }
            if CommandLine.arguments.contains("--self-test") {
                SelfTest.run()
            }
            if CommandLine.arguments.contains("--speedtest") {
                // Headless measurement, for verifying the backends and the engine
                // without a click: prints what the page would show.
                let arguments = CommandLine.arguments
                func value(_ flag: String) -> String? {
                    arguments.firstIndex(of: flag).flatMap { index in
                        index + 1 < arguments.count ? arguments[index + 1] : nil
                    }
                }
                var plan = SpeedTestOptions()
                if let serverID = value("--server"), let backend = SpeedTestBackend.backend(id: serverID) {
                    plan.backend = backend
                }
                if let seconds = value("--seconds").flatMap(Double.init) {
                    plan.duration = seconds
                }
                if let streams = value("--streams").flatMap(Int.init) {
                    plan.parallelDownload = streams
                    plan.parallelUpload = max(1, streams / 2)
                }

                let mlabQuery = value("--mlab")
                let basePlan = plan
                let semaphore = DispatchSemaphore(value: 0)
                Task.detached {
                    var plan = basePlan
                    if let query = mlabQuery {
                        // Pick a specific M-Lab server from the locate list by city or
                        // hostname fragment, so a pinned choice can be verified headless.
                        let needle = query.lowercased()
                        let servers = (try? await URLSessionLink().fetch(MLab.locateURL)).map(MLab.parseAll) ?? []
                        if let match = servers.first(where: {
                            $0.server.location.lowercased().contains(needle)
                                || $0.machine.lowercased().contains(needle)
                        }) {
                            plan.backend = .mlab(server: match)
                        } else {
                            print("speedtest: no M-Lab server matches '\(query)' among \(servers.count)")
                        }
                    }
                    do {
                        var updates = 0
                        for try await event in SpeedTestEngine().run(plan) {
                            switch event {
                            case .server(let server):
                                print("speedtest: server \(server.display)")
                            case .update:
                                updates += 1
                            case .finished(let result):
                                let down = String(format: "%.1f", result.downloadMbps)
                                let up = String(format: "%.1f", result.uploadMbps)
                                let idle = String(format: "%.1f", result.latencyIdleMs)
                                let loaded = result.latencyLoadedMs.map { String(format: "%.1f", $0) } ?? "—"
                                print("speedtest: \(down) Mbps down (peak \(String(format: "%.1f", result.downloadPeakMbps))) · \(up) Mbps up · idle \(idle) ms · loaded \(loaded) ms · jitter \(String(format: "%.1f", result.jitterMs)) ms · stability \(Int(result.stabilityPercent))% · \(result.parallelStreams) streams · \(updates) updates")
                            }
                        }
                    } catch {
                        print("speedtest: failed — \(error)")
                    }
                    semaphore.signal()
                }
                _ = semaphore.wait(timeout: .now() + 240)
                exit(0)
            }
        }
    }
}

// MARK: - Commands

struct AppCommands: Commands {
    var model: AppModel
    var help: HelpRouter
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button(t("Wifi AirScan Help")) {
                help.open(HelpContent.topics.first?.id ?? "getting-started")
                openWindow(id: "help")
            }
            .keyboardShortcut("?", modifiers: .command)

            Button(t("Keyboard Shortcuts")) { model.showShortcuts = true }
                .keyboardShortcut("/", modifiers: .command)

            Divider()

            ForEach(HelpContent.topics) { topic in
                Button(topic.title) {
                    help.open(topic.id)
                    openWindow(id: "help")
                }
            }

            Divider()

            Button(t("Report a Problem…")) {
                if let url = URL(string: "https://github.com/zopyx/wifiscan/issues") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        CommandGroup(before: .toolbar) {
            Button(t("Increase Text Size")) { AppSettings.shared.stepTextSize(by: 1) }
                .keyboardShortcut("+", modifiers: .command)
            Button(t("Decrease Text Size")) { AppSettings.shared.stepTextSize(by: -1) }
                .keyboardShortcut("-", modifiers: .command)
            Divider()
        }

        CommandGroup(replacing: .appInfo) {
            Button("About \(AppInfo.name)") { openWindow(id: "about") }
                .keyboardShortcut("a", modifiers: [.command, .shift])
        }

        CommandGroup(after: .newItem) {
            Button(t("Rescan")) { Task { await model.scan() } }
                .keyboardShortcut("r", modifiers: .command)
            Button(t("Export CSV…")) { model.exportCSV() }
                .keyboardShortcut("e", modifiers: .command)
            Button(t("Export CSV (Redacted)…")) { model.exportRedactedCSV() }
            Divider()
            Button(t("Next Network")) { model.stepSelection(1) }
                .keyboardShortcut(.downArrow, modifiers: .command)
            Button(t("Previous Network")) { model.stepSelection(-1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button(model.inspectorVisible ? "Hide Inspector" : "Show Inspector") {
                model.inspectorVisible.toggle()
            }
            .keyboardShortcut("i", modifiers: .command)
            Button(t("Copy Network Table")) { model.copySummary() }
            Button(t("Export Signal History…")) { model.exportHistory() }
            Button(t("Export Speedtest History…")) { model.exportSpeedHistory() }
            Button(t("Clear Signal History…")) { model.clearHistory() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button(t("Speed Test")) { model.section = .speedTest }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Button(model.showChannelsPanel ? "Hide Channel Panel" : "Show Channel Panel") {
                model.setShowChannelsPanel(!model.showChannelsPanel)
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Button(t("Search Networks")) {
                model.section = .networks
                // Posted one hop later: from another page the search field does
                // not exist yet when the button fires.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    NotificationCenter.default.post(name: .focusSearchField, object: nil)
                }
            }
            .keyboardShortcut("f", modifiers: .command)
            Menu("Sort By") {
                ForEach(SortKey.allCases) { key in
                    Button {
                        model.setSort(key)
                    } label: {
                        Text(model.filter.sortKey == key
                             ? "✓ \(key.rawValue)"
                             : key.rawValue)
                    }
                }
            }
            Divider()
            Button(model.demoMode ? "Leave Demo Mode" : "Enter Demo Mode") {
                model.toggleDemoMode()
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
        }

        CommandGroup(after: .sidebar) {
            ForEach(AppSection.allCases) { section in
                Button(section.title) {
                    model.section = section
                }
            }
        }
    }
}

// MARK: - Self test

/// Drives the exact model path the UI buttons use, without a window.
enum SelfTest {
    static func run() {
        let done = DispatchSemaphore(value: 0)
        Task { @MainActor in
            let model = AppModel()
            print("selftest: start")
            await model.scan()
            print("selftest: state=\(model.state) networks=\(model.networks.count) duration=\(String(format: "%.2f", model.scanDuration))s")
            print("selftest: interface=\(model.interface.name) ch=\(model.interface.channel) rssi=\(model.interface.rssi) ssid=\(model.interface.ssid ?? "<hidden>")")
            print("selftest: namesRedacted=\(model.namesRedacted) location=\(model.location.label)")
            print("selftest: visible=\(model.visibleNetworks.count) hidden=\(model.hiddenCount) open=\(model.openCount)")
            print("selftest: connected=\(model.connectedNetwork?.displayName ?? "—")")
            print("selftest: channels 5GHz recommendation=\(ChannelAnalysis.recommendedChannel(for: model.networks, band: .band5).map(String.init) ?? "—")")
            model.filter.query = model.networks.first?.ssid ?? ""
            print("selftest: query '\(model.filter.query)' -> \(model.visibleNetworks.count) rows")
            model.resetFilter()
            let outDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("AirScan", isDirectory: true)
            try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            let csvURL = outDir.appendingPathComponent("selftest.csv")
            if let url = model.exportCSV(to: csvURL),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                let lines = text.split(separator: "\r\n")
                print("selftest: csv \(lines.count) lines, header=\(lines.first ?? "")")
                print("selftest: csv file \(url.path)")
            }
            model.prepareDemoSynchronously()
            print("selftest: demo networks=\(model.networks.count) history=\(model.history.records.count)")
            print("selftest: diagnostics\n\(model.diagnostics)")
            print("selftest: done")
            done.signal()
            exit(0)
        }
        // Keep the main run loop serviced while the async work finishes.
        while done.wait(timeout: .now() + 0.05) == .timedOut {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }
}
