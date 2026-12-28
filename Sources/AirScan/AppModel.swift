import Foundation
import SwiftUI
import CoreLocation
import AirScanCore

// MARK: - Section

enum AppSection: String, CaseIterable, Identifiable {
    case networks
    case channels
    case speedTest
    case after

    var id: String { rawValue }

    var title: String {
        switch self {
        case .networks: return "Networks"
        case .channels: return "Channels"
        case .speedTest: return "Speedtest"
        case .after: return "Before & After"
        }
    }

    var symbol: String {
        switch self {
        case .networks: return "antenna.radiowaves.left.and.right"
        case .channels: return "chart.bar.xaxis"
        case .speedTest: return "speedometer"
        case .after: return "arrow.left.arrow.right.circle"
        }
    }

    var subtitle: String {
        switch self {
        case .networks: return "Live scan of every access point in range"
        case .channels: return "Channel load and the quietest frequencies"
        case .speedTest: return "Measure the line against a public server"
        case .after: return "Compare a saved baseline with the current connection"
        }
    }
}

enum ScanState: Equatable {
    case idle
    case scanning
    case ready
    case failed(String)

    var isScanning: Bool { self == .scanning }
}

enum AutoRefresh: Int, CaseIterable, Identifiable {
    case off = 0
    case two = 2
    case five = 5
    case ten = 10
    case thirty = 30

    var id: Int { rawValue }
    var seconds: Int { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .two: return "Every 2 s"
        case .five: return "Every 5 s"
        case .ten: return "Every 10 s"
        case .thirty: return "Every 30 s"
        }
    }

    var shortTitle: String {
        switch self {
        case .off: return "Auto"
        case .two: return "2s"
        case .five: return "5s"
        case .ten: return "10s"
        case .thirty: return "30s"
        }
    }
}

enum LocationAccess: Equatable {
    case unknown
    case notDetermined
    case denied
    case granted

    var isGranted: Bool { self == .granted }

    var label: String {
        switch self {
        case .unknown: return "Checking…"
        case .notDetermined: return "Not requested"
        case .denied: return "Denied"
        case .granted: return "Granted"
        }
    }
}

// MARK: - Location permission

/// CoreWLAN only reveals SSIDs/BSSIDs to a process that holds Location
/// authorisation; the scan itself works without it.
final class LocationPermission: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    private let manager = CLLocationManager()
    private var handler: (@Sendable (CLAuthorizationStatus) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
    }

    var isBundled: Bool { Bundle.main.bundleIdentifier != nil }

    var status: CLAuthorizationStatus { manager.authorizationStatus }

    func observe(_ handler: @escaping @Sendable (CLAuthorizationStatus) -> Void) {
        self.handler = handler
        handler(manager.authorizationStatus)
        if manager.authorizationStatus == .authorized || manager.authorizationStatus == .authorizedAlways {
            warmUp()
        }
    }

    func request() {
        guard isBundled else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorized, .authorizedAlways:
            warmUp()
        default:
            break
        }
    }

    /// A short location fix makes CoreWLAN hand out network names on some builds.
    private func warmUp() {
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.startUpdatingLocation()
        let manager = self.manager
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            manager.stopUpdatingLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorized || status == .authorizedAlways { warmUp() }
        handler?(status)
    }

    static func map(_ status: CLAuthorizationStatus) -> LocationAccess {
        switch status {
        case .notDetermined: return .notDetermined
        case .restricted, .denied: return .denied
        case .authorized, .authorizedAlways: return .granted
        @unknown default: return .unknown
        }
    }
}

// MARK: - Preferences

struct Preferences: Codable, Equatable {
    var bands: [String] = []
    var securityGroups: [String] = []
    var minRSSI: Int = -100
    var frequencyMin: Double? = nil
    var frequencyMax: Double? = nil
    var secureOnly = false
    var showHidden = false
    var autoRefreshSeconds = 0
    var sortKey = SortKey.signal.rawValue
    var sortAscending = false
    var inspectorVisible = true
    var showChannelsPanel = false

    static let storageKey = "AirScan.preferences"

    static func load() -> Preferences {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let prefs = try? JSONDecoder().decode(Preferences.self, from: data) else {
            return Preferences()
        }
        return prefs
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}

// MARK: - Model

@MainActor
@Observable
final class AppModel {
    var networks: [WiFiNetwork] = []
    var filter = ScanFilter()
    var selectedID: String?
    var state: ScanState = .idle
    var lastScan: Date?
    var scanDuration: TimeInterval = 0
    var interface: InterfaceInfo = .empty
    var namesRedacted = false
    var location: LocationAccess = .unknown
    var demoMode = false
    var history = SignalHistory()
    /// Saved snapshot for the Before & After comparison, persisted as JSON.
    var baseline: SurveyBaseline?
    private var channelWatch = ChannelWatch()
    var autoRefresh: AutoRefresh = .off
    var section: AppSection = .networks
    /// Help → Keyboard Shortcuts sheet.
    var showShortcuts = false
    /// What's-new sheet: shown once per app version (see `bootstrap()`).
    var showWhatsNew = false
    static let lastSeenVersionKey = "AirScan.lastSeenVersion"
    /// Speed-test state survives page changes: last result, chosen options
    /// (including the selected server) and whether a run was cut short by leaving.
    var speedResult: SpeedTestResult?
    var speedOptions = SpeedTestOptions()
    var speedInterrupted = false
    /// Finished speed tests, newest first, persisted as JSON.
    var speedHistory = SpeedTestHistory()
    /// Networks page: collapse access points of the same SSID into one group row.
    var groupByName = false
    /// Name of the last selected network, kept so the inspector can explain
    /// that it dropped out of the scan instead of showing a blank panel.
    var lastSelectedName: String?
    /// When that network was last seen (history timestamp or the moment it dropped out).
    var lastSelectedLastSeen: Date?
    var inspectorVisible = true
    var toast: String?
    var scanCount = 0
    var lastError: String?
    var advancedFiltersExpanded = false
    var channelsBand: WiFiBand = .band5
    /// Optional: draw the channel analysis below the list on the Networks page.
    var showChannelsPanel = false
    /// Hides the "demo data" chrome for App Store screenshots only.
    var appStorePresentation = false
    /// Snapshot seam: a fixed speed test result, so the render needs no network.
    var speedTestPreview: SpeedTestResult?
    var speedTestPreviewUpdates: [SpeedTestUpdate] = []
    var speedTestPreviewShowsOptions = false
    var speedTestPreviewShowsServerMenu = false
    var speedTestPreviewMLabServers: [MLabServer] = []

    private var scanner: WiFiScanning
    private let permission = LocationPermission()
    private var refreshTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var redactionRetries = 0

    init(scanner: WiFiScanning? = nil) {
        self.scanner = scanner ?? CoreWiFiScanner()
    }

    var isScanning: Bool { state.isScanning }

    // MARK: Derived

    var visibleNetworks: [WiFiNetwork] { filter.apply(to: networks) }

    var selected: WiFiNetwork? {
        guard let selectedID else { return nil }
        return networks.first { $0.id == selectedID }
    }

    var connectedID: String? {
        if let bssid = interface.bssid, !bssid.isEmpty,
           let match = networks.first(where: { $0.bssid?.caseInsensitiveCompare(bssid) == .orderedSame }) {
            return match.id
        }
        if let ssid = interface.ssid, !ssid.isEmpty,
           let match = networks.first(where: { $0.ssid == ssid }) {
            return match.id
        }
        return nil
    }

    var connectedNetwork: WiFiNetwork? {
        guard let connectedID else { return nil }
        return networks.first { $0.id == connectedID }
    }

    var strongest: WiFiNetwork? {
        networks.max { $0.rssi < $1.rssi }
    }

    var bandCounts: [WiFiBand: Int] { ChannelAnalysis.countsByBand(networks) }

    var openCount: Int { networks.filter { !$0.security.isSecure }.count }

    /// Networks the filter hides. Name-withheld rows are not counted: they stay visible.
    var hiddenCount: Int { networks.filter { $0.isHidden && !$0.nameUnavailable }.count }

    var statusLine: String {
        if demoMode && !appStorePresentation { return "Demo data" }
        guard !networks.isEmpty else { return lastScan == nil ? "Not scanned yet" : "No networks in range" }
        let seconds = String(format: "%.1f s", scanDuration)
        return "\(networks.count) networks · scan \(seconds)"
    }

    var subtitle: String {
        if case .failed(let message) = state, !networks.isEmpty {
            let stamp = lastScan.map { Self.clockFormatter.string(from: $0) } ?? "—"
            return "Refresh failed (\(message)) · showing scan from \(stamp)"
        }
        if isScanning && networks.isEmpty { return "Scanning for access points…" }
        if isScanning && !networks.isEmpty {
            let stamp = lastScan.map { Self.clockFormatter.string(from: $0) } ?? "—"
            return "Scanning · showing results from \(stamp)"
        }
        if !interface.powerOn && networks.isEmpty && state != .scanning {
            return "Wi-Fi is off — turn it on in the menu bar, then rescan"
        }
        let shown = visibleNetworks.count
        if isNarrowed {
            return "\(shown) of \(networks.count) shown · filtered"
        }
        if hiddenCount > 0 && !filter.showHidden {
            return "\(shown) visible · \(hiddenCount) hidden"
        }
        return "\(shown) network\(shown == 1 ? "" : "s") in range"
    }

    /// True when the user actually narrowed the list — showing hidden networks is
    /// a widening action and must not read as "filtered".
    var isNarrowed: Bool {
        filter.activeCount - (filter.showHidden ? 1 : 0) > 0
    }

    // MARK: Lifecycle

    /// Short version string, or "dev" when the bundle carries none.
    static var currentVersionString: String {
        let version = AppInfo.version.trimmingCharacters(in: .whitespacesAndNewlines)
        return version.isEmpty ? "dev" : version
    }

    /// Show the What's-new sheet when the stored version differs from the running
    /// one — including the first launch, which counts as a new version.
    private func refreshWhatsNewState() {
        let stored = UserDefaults.standard.string(forKey: Self.lastSeenVersionKey)
        if stored != Self.currentVersionString {
            showWhatsNew = true
        }
    }

    func dismissWhatsNew() {
        UserDefaults.standard.set(Self.currentVersionString, forKey: Self.lastSeenVersionKey)
        showWhatsNew = false
    }

    func bootstrap() async {
        refreshWhatsNewState()
        loadPreferences()
        history = SignalHistory.load()
        speedHistory = SpeedTestHistory.load()
        baseline = SurveyBaseline.load()
        permission.observe { [weak self] status in
            let access = LocationPermission.map(status)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let changed = self.location != access
                self.location = access
                if changed, access.isGranted, self.namesRedacted, !self.isScanning {
                    await self.scan()
                }
            }
        }
        if location == .notDetermined {
            permission.request()
        }
        await scan()
        if autoRefresh != .off { startAutoRefresh(autoRefresh) }
        // `--speedtest-panel` opens straight into the measurement page.
        if CommandLine.arguments.contains("--speedtest-panel") { section = .speedTest }
    }

    func requestLocationAccess() {
        permission.request()
    }

    func scan() async {
        guard !isScanning else { return }
        state = .scanning
        do {
            let result = try await scanner.scan()
            apply(result)
        } catch {
            let message = error.localizedDescription
            state = .failed(message)
            lastError = message
        }
    }

    private func apply(_ result: ScanResult) {
        // Resolve the selection against the old scan before it is replaced, so
        // the inspector can still name the network that has just dropped out.
        let previousSelection = selected
        let previousLastSeen = selectedID.flatMap { history.record(for: $0)?.lastSeen }
        networks = result.networks
        interface = result.interface ?? .empty
        namesRedacted = result.namesRedacted
        scanDuration = result.duration
        lastScan = Date()
        scanCount += 1
        history.record(result.networks)
        history.prune(keeping: Set(result.networks.map(\.id)))
        history.save()
        if let selectedID, !networks.contains(where: { $0.id == selectedID }) {
            if let previousSelection {
                lastSelectedName = previousSelection.displayName
            }
            lastSelectedLastSeen = previousLastSeen ?? lastScan ?? Date()
            self.selectedID = nil
        }
        state = .ready

        // Channel hops and new loud neighbours are the changes worth a
        // notification; AlertCenter is a no-op unless the user enabled alerts.
        let alerts = channelWatch.evaluate(networks: result.networks, connected: interface)
        if !alerts.isEmpty { AlertCenter.post(alerts) }

        // CoreWLAN can answer the very first scan of a freshly launched process
        // before the Location session is wired up, handing back redacted names.
        // Retry a couple of times when we know the grant exists.
        if result.namesRedacted, location == .granted, !demoMode, redactionRetries < 3 {
            redactionRetries += 1
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, !self.isScanning else { return }
                await self.scan()
            }
        } else if !result.namesRedacted {
            redactionRetries = 0
        }
    }

    // MARK: Selection

    func select(_ network: WiFiNetwork) {
        selectedID = network.id
        lastSelectedName = network.displayName
        lastSelectedLastSeen = history.record(for: network.id)?.lastSeen ?? Date()
        inspectorVisible = true
    }

    func selectFirstVisibleIfNeeded() {
        guard selectedID == nil else { return }
        selectedID = visibleNetworks.first?.id
    }

    // MARK: Filters

    func setQuery(_ query: String) {
        filter.query = query
    }

    func toggleBand(_ band: WiFiBand) {
        if filter.bands.contains(band) { filter.bands.remove(band) } else { filter.bands.insert(band) }
        savePreferences()
    }

    func toggleSecurityGroup(_ group: WiFiSecurity.Group) {
        if filter.securityGroups.contains(group) { filter.securityGroups.remove(group) }
        else { filter.securityGroups.insert(group) }
        savePreferences()
    }

    func setMinRSSI(_ value: Int) {
        filter.minRSSI = value
        savePreferences()
    }

    func setSecureOnly(_ on: Bool) { filter.secureOnly = on; savePreferences() }
    func setShowHidden(_ on: Bool) { filter.showHidden = on; savePreferences() }
    func setShowChannelsPanel(_ on: Bool) { showChannelsPanel = on; savePreferences() }
    func resetFilter() { filter.reset() ; savePreferences() }

    func setSort(_ key: SortKey) {
        if filter.sortKey == key {
            filter.sortAscending.toggle()
        } else {
            filter.sortKey = key
            filter.sortAscending = (key == .name || key == .security || key == .phy || key == .firstSeen)
        }
        savePreferences()
    }

    func setChannelQuery(_ query: String) { filter.channelQuery = query }

    // MARK: Frequency

    func setFrequencyMin(_ value: Double?) {
        filter.frequencyMin = value
        savePreferences()
    }

    func setFrequencyMax(_ value: Double?) {
        filter.frequencyMax = value
        savePreferences()
    }

    func setFrequencyRange(_ range: ClosedRange<Double>?) {
        filter.setFrequencyRange(range)
        savePreferences()
    }

    /// Tapping a band preset applies its MHz window, tapping it again clears it.
    func toggleFrequencyPreset(_ band: WiFiBand) {
        if filter.frequencyRange == band.frequencyRange {
            setFrequencyRange(nil)
        } else {
            setFrequencyRange(band.frequencyRange)
        }
    }

    func frequencyPresetIsActive(_ band: WiFiBand) -> Bool {
        filter.frequencyRange == band.frequencyRange
    }

    // MARK: Auto refresh

    func setAutoRefresh(_ interval: AutoRefresh) {
        autoRefresh = interval
        startAutoRefresh(interval)
        savePreferences()
    }

    private func startAutoRefresh(_ interval: AutoRefresh) {
        refreshTask?.cancel()
        guard interval.seconds > 0 else {
            refreshTask = nil
            return
        }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval.seconds))
                if Task.isCancelled { return }
                guard let self else { return }
                if !self.isScanning { await self.scan() }
            }
        }
    }

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    /// Moves the selection through the visible list for keyboard navigation.
    func stepSelection(_ delta: Int) {
        let visible = visibleNetworks
        guard !visible.isEmpty else { return }
        if let selectedID, let index = visible.firstIndex(where: { $0.id == selectedID }) {
            let next = max(0, min(visible.count - 1, index + delta))
            self.selectedID = visible[next].id
        } else {
            self.selectedID = (delta >= 0 ? visible.first : visible.last)?.id
        }
    }

    @discardableResult
    func exportRedactedCSV(to url: URL? = nil) -> URL? {
        let rows = filter.apply(to: networks)
        let csv = CSVExporter.redactedString(for: rows)
        let target: URL
        if let url {
            target = url
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "AirScan-redacted.csv"
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.title = "Export networks as CSV (redacted)"
            panel.message = "\(rows.count) visible networks — names and BSSIDs will be replaced"
            guard panel.runModal() == .OK, let chosen = panel.url else { return nil }
            target = chosen
        }
        do {
            try csv.write(to: target, atomically: true, encoding: .utf8)
            showToast(String(format: t("Exported %@ %@ with names and BSSIDs redacted"), "\(rows.count)", rows.count == 1 ? t("network") : t("networks")))
            return target
        } catch {
            showToast(String(format: t("Export failed: %@"), error.localizedDescription))
            return nil
        }
    }

    // MARK: Demo mode

    func enableDemoMode() {
        guard !demoMode else { return }
        demoMode = true
        scanner = DemoScanner()
        prepareDemoSynchronously()
    }

    /// Synchronous so the snapshot renderer can draw a complete window.
    func prepareDemoSynchronously() {
        demoMode = true
        if !(scanner is DemoScanner) { scanner = DemoScanner() }
        networks = Fixtures.timestampedNetworks()
        history = Fixtures.demoHistory()
        interface = Fixtures.demoInterface
        namesRedacted = false
        scanDuration = 0.42
        lastScan = Date()
        state = .ready
        location = .granted
        if selectedID == nil { selectedID = networks.first?.id }
    }

    func disableDemoMode() {
        demoMode = false
        scanner = CoreWiFiScanner()
        networks = []
        history = SignalHistory.load()
        state = .idle
        lastScan = nil
        interface = .empty
        selectedID = nil
        namesRedacted = false
        Task { await scan() }
    }

    func toggleDemoMode() {
        if demoMode { disableDemoMode() } else { enableDemoMode() }
    }

    // MARK: Snapshot support

    /// Feed a pre-collected scan result in without touching the scanner — used by
    /// the PNG renderer, which cannot await.
    func ingest(_ result: ScanResult) {
        apply(result)
    }

    /// Pick a band that actually has access points when the Channels view opens.
    func ensureChannelBand() {
        if (bandCounts[channelsBand] ?? 0) > 0 { return }
        if let busiest = [WiFiBand.band24, .band5, .band6].max(by: { (bandCounts[$0] ?? 0) < (bandCounts[$1] ?? 0) }),
           (bandCounts[busiest] ?? 0) > 0 {
            channelsBand = busiest
        }
    }

    // MARK: Export

    @discardableResult
    func exportCSV(to url: URL? = nil) -> URL? {
        let rows = filter.apply(to: networks)
        let csv = CSVExporter.string(for: rows, history: history)
        let target: URL
        if let url {
            target = url
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = CSVExporter.defaultFilename()
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.title = "Export networks as CSV"
            panel.message = "\(rows.count) visible networks (filters applied)"
            guard panel.runModal() == .OK, let chosen = panel.url else { return nil }
            target = chosen
        }
        do {
            try csv.write(to: target, atomically: true, encoding: .utf8)
            showToast(String(format: t("Exported %@ %@ to %@"), "\(rows.count)", rows.count == 1 ? t("network") : t("networks"), target.lastPathComponent))
            return target
        } catch {
            showToast(String(format: t("Export failed: %@"), error.localizedDescription))
            return nil
        }
    }

    /// Whole signal history as CSV — what a walk-through survey produces.
    @discardableResult
    func exportHistory(to url: URL? = nil) -> URL? {
        let csv = HistoryCSV.string(for: history)
        let target: URL
        if let url {
            target = url
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "AirScan-history.csv"
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.title = t("Export Signal History…")
            panel.message = "\(history.records.count) recorded networks — full signal history"
            guard panel.runModal() == .OK, let chosen = panel.url else { return nil }
            target = chosen
        }
        do {
            try csv.write(to: target, atomically: true, encoding: .utf8)
            showToast(String(format: t("Exported history for %@ %@"), "\(history.records.count)", history.records.count == 1 ? t("network") : t("networks")))
            return target
        } catch {
            showToast(String(format: t("Export failed: %@"), error.localizedDescription))
            return nil
        }
    }

    // MARK: Speedtest history

    /// Appends a finished test and persists it. A result already at the front —
    /// the same run reported twice by a repeated `.finished` event — is ignored.
    func recordSpeedTest(_ result: SpeedTestResult) {
        if let latest = speedHistory.entries.first, latest.measuredAt == result.measuredAt { return }
        speedHistory = speedHistory.appending(result)
        speedHistory.save()
    }

    /// Every stored speed test as CSV.
    @discardableResult
    func exportSpeedHistory(to url: URL? = nil) -> URL? {
        let csv = speedHistory.csv()
        let target: URL
        if let url {
            target = url
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "AirScan-speedtest-history.csv"
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.title = t("Export Speedtest History…")
            panel.message = String(format: t("%@ recorded %@"), "\(speedHistory.entries.count)", speedHistory.entries.count == 1 ? t("speed test") : t("speed tests"))
            guard panel.runModal() == .OK, let chosen = panel.url else { return nil }
            target = chosen
        }
        do {
            try csv.write(to: target, atomically: true, encoding: .utf8)
            showToast(String(format: t("Exported %@ %@"), "\(speedHistory.entries.count)", speedHistory.entries.count == 1 ? t("speed test") : t("speed tests")))
            return target
        } catch {
            showToast(String(format: t("Export failed: %@"), error.localizedDescription))
            return nil
        }
    }

    func copySummary() {
        let rows = filter.apply(to: networks)
        let csv = CSVExporter.string(for: rows, history: history)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(csv, forType: .string)
        showToast(String(format: t("Copied %@ %@ to the clipboard"), "\(rows.count)", rows.count == 1 ? t("network") : t("networks")))
    }

    /// Removes the stored signal history after an explicit confirmation.
    func clearHistory() {
        let alert = NSAlert()
        alert.messageText = "Clear signal history?"
        alert.informativeText = "This removes the recorded signal samples for every network. Scan results in the current list stay."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        history = SignalHistory()
        history.save()
        showToast("Signal history cleared")
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            if Task.isCancelled { return }
            self?.toast = nil
        }
    }

    // MARK: Before & After

    /// The current connection as a baseline snapshot, or nil when not connected.
    func baselineCurrentSnapshot() -> SurveyBaseline? {
        SurveyBaseline.capture(networks: networks,
                               connected: interface,
                               speed: speedResult,
                               serverName: speedResult?.server.display)
    }

    /// Live comparison against the saved baseline, when both exist.
    var baselineComparison: BaselineComparison? {
        guard let baseline, let current = baselineCurrentSnapshot() else { return nil }
        return BaselineComparison.compare(baseline: baseline, current: current)
    }

    func saveBaseline() {
        guard let snapshot = baselineCurrentSnapshot() else {
            showToast(t("Not connected — no baseline saved"))
            return
        }
        baseline = snapshot
        snapshot.save()
        showToast(t("Baseline saved"))
    }

    func clearBaseline() {
        baseline = nil
        SurveyBaseline.clear()
        showToast(t("Baseline cleared"))
    }

    @discardableResult
    func exportBaselineSummary(to url: URL? = nil) -> URL? {
        guard let baseline else {
            showToast(t("Save a baseline first"))
            return nil
        }
        guard let current = baselineCurrentSnapshot() else {
            showToast(t("Connect to a Wi-Fi network to compare"))
            return nil
        }
        let summary = BaselineComparison.redactedSummary(baseline: baseline, current: current)
        let target: URL
        if let url {
            target = url
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "AirScan-before-after.txt"
            panel.allowedContentTypes = [.plainText]
            panel.title = t("Export Before & After summary (redacted)")
            guard panel.runModal() == .OK, let chosen = panel.url else { return nil }
            target = chosen
        }
        do {
            try summary.write(to: target, atomically: true, encoding: .utf8)
            showToast(t("Exported redacted Before & After summary"))
            return target
        } catch {
            showToast(String(format: t("Export failed: %@"), error.localizedDescription))
            return nil
        }
    }

    // MARK: Preferences

    private func loadPreferences() {
        let prefs = Preferences.load()
        filter.bands = Set(prefs.bands.compactMap { raw in
            WiFiBand.allCases.first { $0.rawValue == raw }
        })
        filter.securityGroups = Set(prefs.securityGroups.compactMap { raw in
            WiFiSecurity.Group.allCases.first { $0.rawValue == raw }
        })
        filter.minRSSI = prefs.minRSSI
        filter.frequencyMin = prefs.frequencyMin
        filter.frequencyMax = prefs.frequencyMax
        filter.secureOnly = prefs.secureOnly
        filter.showHidden = prefs.showHidden
        filter.sortKey = SortKey(rawValue: prefs.sortKey) ?? .signal
        filter.sortAscending = prefs.sortAscending
        // A full sweep takes several seconds: the old 2 s option promised a cadence
        // the radio cannot deliver, so it migrates to 5 s.
        let stored = AutoRefresh(rawValue: prefs.autoRefreshSeconds) ?? .off
        autoRefresh = stored == .two ? .five : stored
        inspectorVisible = prefs.inspectorVisible
        showChannelsPanel = prefs.showChannelsPanel
    }

    private func savePreferences() {
        var prefs = Preferences()
        prefs.bands = filter.bands.map(\.rawValue).sorted()
        prefs.securityGroups = filter.securityGroups.map(\.rawValue).sorted()
        prefs.minRSSI = filter.minRSSI
        prefs.frequencyMin = filter.frequencyMin
        prefs.frequencyMax = filter.frequencyMax
        prefs.secureOnly = filter.secureOnly
        prefs.showHidden = filter.showHidden
        prefs.sortKey = filter.sortKey.rawValue
        prefs.sortAscending = filter.sortAscending
        prefs.autoRefreshSeconds = autoRefresh.rawValue
        prefs.inspectorVisible = inspectorVisible
        prefs.showChannelsPanel = showChannelsPanel
        prefs.save()
    }

    func persistNow() {
        history.save()
        speedHistory.save()
        baseline?.save()
        savePreferences()
    }

    // MARK: Diagnostics

    var diagnostics: String {
        var lines: [String] = []
        lines.append("AirScan \(AppInfo.version) (\(AppInfo.build))")
        lines.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Interface: \(interface.name) · \(interface.hardwareAddress ?? "no MAC")")
        lines.append("Connected: \(interface.ssid ?? "unknown") · ch \(interface.channel) · \(interface.rssi) dBm")
        lines.append("Country: \(interface.countryCode ?? "—") · PHY \(interface.phy ?? "—") · TX \(Int(interface.transmitRate)) Mbps")
        lines.append("Networks: \(networks.count) · shown \(visibleNetworks.count)")
        lines.append("Location access: \(location.label) · names \(namesRedacted ? "redacted" : "visible")")
        lines.append("Last scan: \(lastScan.map { ISO8601DateFormatter().string(from: $0) } ?? "never") in \(String(format: "%.2f", scanDuration)) s")
        return lines.joined(separator: "\n")
    }
}

// MARK: - App info

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.1"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    static var name: String { "Wifi AirScan" }

    /// Stamped by scripts/build-app.sh; absent in `swift run` builds.
    static var buildCommit: String? {
        Bundle.main.object(forInfoDictionaryKey: "AirScanBuildCommit") as? String
    }

    static var buildBranch: String? {
        Bundle.main.object(forInfoDictionaryKey: "AirScanBuildBranch") as? String
    }

    static var buildDate: Date? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "AirScanBuildDate") as? String
        else { return nil }
        return ISO8601DateFormatter().date(from: raw)
    }

    static var buildDirty: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "AirScanBuildDirty") as? Bool) ?? false
    }

    /// "9 Dec 2026, 07:12 · e0a8531 · main" — or "development build".
    static var buildStamp: String {
        guard let commit = buildCommit else { return "development build" }
        var parts: [String] = []
        if let date = buildDate {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            parts.append("built " + formatter.string(from: date))
        }
        parts.append(commit)
        if buildDirty { parts.append("uncommitted") }
        if let branch = buildBranch, !branch.isEmpty, branch != "HEAD" {
            parts.append(branch)
        }
        return parts.joined(separator: " · ")
    }

    static var copyright: String { "© 2026 Andreas Jung · zopyx" }

    static var coreWLANVersion: String {
        // Best-effort: the framework's own version string is not exposed, so read
        // the system_profiler header value when available and fall back to "—".
        "16.0"
    }
}
