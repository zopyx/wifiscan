import SwiftUI
import AirScanCore

struct NetworksView: View {
    var model: AppModel
    @Environment(\.snapshotRowLimit) private var snapshotRowLimit

    private var rows: [WiFiNetwork] {
        guard let snapshotRowLimit else { return model.visibleNetworks }
        return Array(model.visibleNetworks.prefix(snapshotRowLimit))
    }

    private var clippedRowCount: Int {
        max(0, model.visibleNetworks.count - rows.count)
    }

    /// Several access points can broadcast no SSID at all; they are distinct APs,
    /// so number them instead of rendering four identical "Hidden network" rows.
    private var unnamedOrdinals: [String: Int] {
        var result: [String: Int] = [:]
        var index = 0
        for network in rows where network.isHidden {
            index += 1
            result[network.id] = index
        }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            ContentHeader(
                title: "Networks",
                subtitle: model.subtitle,
                showsActions: true,
                model: model
            )

            if model.namesRedacted && !model.demoMode && model.location != .granted {
                PermissionBanner(model: model)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }

            if model.demoMode && !model.appStorePresentation {
                DemoBanner(model: model)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }

            FilterBar(model: model)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)

            if model.filter.isActive {
                ActiveFilterSummary(model: model)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }

            Divider().overlay(Palette.hairlineSoft)

            if model.isScanning && model.networks.isEmpty {
                ScanningPlaceholder()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.visibleNetworks.isEmpty {
                EmptyStateView(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                networkList
            }

            if model.showChannelsPanel && !model.visibleNetworks.isEmpty {
                ChannelPanel(model: model)
            }

            footer
        }
    }

    // MARK: List

    private var networkList: some View {
        VStack(spacing: 0) {
            ColumnHeaderRow(model: model)
                .padding(.horizontal, 20)
                .padding(.vertical, 7)

            Divider().overlay(Palette.hairlineSoft)

            MaybeScroll {
                VStack(spacing: 0) {
                    ForEach(rows) { network in
                        NetworkRow(
                            network: network,
                            isSelected: network.id == model.selectedID,
                            isConnected: network.id == model.connectedID,
                            history: model.history.record(for: network.id),
                            unnamedOrdinal: unnamedOrdinals[network.id]
                        )
                        .onTapGesture { model.select(network) }
                        .contextMenu {
                            Button("Copy network name") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(network.displayName, forType: .string)
                            }
                            if let bssid = network.bssid {
                                Button("Copy BSSID") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(bssid, forType: .string)
                                }
                            }
                            Button("Filter by this name") {
                                model.setQuery(network.ssid)
                            }
                            Button("Show only \(network.band.title)") {
                                model.filter.bands = [network.band]
                            }
                        }
                        Divider()
                            .overlay(Palette.hairlineSoft)
                            .padding(.leading, 20)
                    }

                    if clippedRowCount > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("\(clippedRowCount) more network\(clippedRowCount == 1 ? "" : "s") below")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(Palette.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Palette.textTertiary)
            Text(model.demoMode ? "\(model.networks.count) networks · demo fixtures" : model.statusLine)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Palette.textTertiary)
            Text("·")
                .foregroundStyle(Palette.textTertiary.opacity(0.5))
            Text(model.location == .granted ? "Names: visible" : (model.location == .unknown ? "Names: —" : "Names: hidden"))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(model.location == .granted ? Palette.textTertiary : Palette.amber.opacity(0.8))
            Spacer(minLength: 0)
            if model.autoRefresh != .off {
                HStack(spacing: 4) {
                    Circle().fill(Palette.mint).frame(width: 5, height: 5)
                    Text("auto \(model.autoRefresh.shortTitle)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.mint.opacity(0.9))
                }
            }
            Text("⌘R rescan · ⌘F search · ⌘E export")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.textTertiary.opacity(0.75))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.02))
        .overlay(alignment: .top) { Hairline() }
    }
}

// MARK: - Inline channel panel

/// Optional half of the "Networks" page: the channel analysis for one band,
/// without leaving the list. Toggled from the filter bar or `⇧⌘K`.
struct ChannelPanel: View {
    var model: AppModel

    private var band: WiFiBand { model.channelsBand }
    private var bars: [ChannelBar] { ChannelAnalysis.bars(for: model.networks, band: band) }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.cyan)
                Text("Channel usage")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.text)

                ForEach([WiFiBand.band24, .band5, .band6], id: \.self) { candidate in
                    FilterChip(
                        title: candidate.short,
                        isOn: band == candidate,
                        tint: Palette.bandColor(candidate)
                    ) {
                        model.channelsBand = candidate
                    }
                }

                Spacer(minLength: 8)

                if let recommendation = ChannelAnalysis.recommendation(for: model.networks, band: band) {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9, weight: .bold))
                        Text("quietest: channel \(recommendation.channel)")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(Palette.mint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Palette.mint.opacity(0.12)))
                    .overlay(Capsule().strokeBorder(Palette.mint.opacity(0.26), lineWidth: 1))
                }

                Button {
                    model.setShowChannelsPanel(false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.textTertiary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Hide the channel panel")
            }

            if bars.isEmpty {
                Text("No access points on \(band.title)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 168)
            } else {
                ChannelChart(bars: bars, band: band)
                    .frame(height: 168)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Color.white.opacity(0.022))
        .overlay(alignment: .top) { Hairline() }
    }
}

// MARK: - Content header

struct ContentHeader: View {
    var title: String
    var subtitle: String
    var showsActions: Bool
    var model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.display(22, .bold))
                    .foregroundStyle(Palette.text)
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
            }
            Spacer(minLength: 8)

            if showsActions {
                SearchField(text: Binding(
                    get: { model.filter.query },
                    set: { model.setQuery($0) }
                ), width: 186)

                RefreshButton(model: model)
                AutoRefreshMenu(model: model)
                ExportButton(model: model)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }
}

// MARK: - Search

struct SearchField: View {
    @Binding var text: String
    var width: CGFloat = 200
    @Environment(\.snapshotMode) private var snapshot
    @FocusState private var focused: Bool
    var placeholder = "Name, BSSID, vendor…"

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.textTertiary)

            if snapshot {
                Text(text.isEmpty ? placeholder : text)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(text.isEmpty ? Palette.textTertiary : Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .focused($focused)
            }

            if !text.isEmpty {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.textTertiary)
                    .onTapGesture { text = "" }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(focused ? Palette.cyan.opacity(0.45) : Palette.hairline, lineWidth: 1)
        )
        .onReceive(NotificationCenter.default.publisher(for: .focusSearchField)) { _ in
            focused = true
        }
    }
}

extension Notification.Name {
    static let focusSearchField = Notification.Name("AirScan.focusSearchField")
}

// MARK: - Toolbar buttons

struct RefreshButton: View {
    var model: AppModel

    var body: some View {
        Button {
            Task { await model.scan() }
        } label: {
            Group {
                if model.isScanning {
                    SpinnerView(size: 12, color: Palette.cyan)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11.5, weight: .semibold))
                }
            }
            .frame(width: 28, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.text)
        .help("Rescan (⌘R)")
        .disabled(model.isScanning)
    }
}

struct AutoRefreshMenu: View {
    var model: AppModel
    @State private var open = false

    var body: some View {
        Button {
            open.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(model.autoRefresh == .off ? "Auto" : model.autoRefresh.shortTitle)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(model.autoRefresh == .off ? Palette.textSecondary : Palette.mint)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(model.autoRefresh == .off ? Palette.hairline : Palette.mint.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Refresh automatically")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                ForEach(AutoRefresh.allCases) { interval in
                    Button {
                        model.setAutoRefresh(interval)
                        open = false
                    } label: {
                        HStack {
                            Text(interval.title)
                            Spacer()
                            if model.autoRefresh == interval {
                                Image(systemName: "checkmark")
                            }
                        }
                        .font(.system(size: 12))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .frame(width: 180)
        }
    }
}

struct ExportButton: View {
    var model: AppModel

    var body: some View {
        Button {
            model.exportCSV()
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 11.5, weight: .semibold))
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.text)
        .help("Export visible networks as CSV (⌘E)")
    }
}

// MARK: - Filter bar

struct FilterBar: View {
    var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                FilterChip(title: "All", isOn: model.filter.bands.isEmpty, tint: Palette.text) {
                    model.filter.bands = []
                }
                ForEach([WiFiBand.band24, .band5, .band6], id: \.self) { band in
                    FilterChip(
                        title: band.short,
                        isOn: model.filter.bands.contains(band),
                        tint: Palette.bandColor(band),
                        systemImage: "circle.fill"
                    ) {
                        model.toggleBand(band)
                    }
                }

                Divider().frame(height: 16).overlay(Palette.hairline)

                FilterChip(
                    title: "Channels",
                    isOn: model.showChannelsPanel,
                    tint: Palette.cyan,
                    systemImage: "chart.bar.xaxis"
                ) {
                    model.setShowChannelsPanel(!model.showChannelsPanel)
                }
                .help("Show the channel analysis on this page too")

                if model.hiddenCount > 0 || model.filter.showHidden {
                    FilterChip(
                        title: "Hidden \(model.hiddenCount)",
                        isOn: model.filter.showHidden,
                        tint: Palette.amber,
                        systemImage: "eye.slash"
                    ) {
                        model.setShowHidden(!model.filter.showHidden)
                    }
                    .help("Access points that broadcast no SSID are hidden by default")
                }

                Button {
                    withAnimation(.easeOut(duration: 0.15)) { model.advancedFiltersExpanded.toggle() }
                } label: {
                    FilterChip(
                        title: "Filters",
                        isOn: model.advancedFiltersExpanded || model.filter.activeCount > 0,
                        tint: Palette.indigo,
                        systemImage: "slider.horizontal.3"
                    )
                }
                .buttonStyle(.plain)

                if model.filter.isActive {
                    Button { model.resetFilter() } label: {
                        Text("Reset")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.textTertiary)
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 8)

                SortControl(model: model)

                Button {
                    model.inspectorVisible.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(model.inspectorVisible ? Palette.cyan : Palette.textTertiary)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Toggle inspector (⌘I)")
            }

            if model.advancedFiltersExpanded {
                advancedPanel
            }
        }
    }

    private var advancedPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        sectionLabel("Signal floor")
                        Text("\(model.filter.minRSSI) dBm")
                            .font(.mono(9.5, .semibold))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .fixedSize()
                    SignalFloorSlider(value: Binding(
                        get: { model.filter.minRSSI },
                        set: { model.setMinRSSI($0) }
                    ))
                    .frame(width: 180, height: 20)
                }

                Divider().frame(height: 34).overlay(Palette.hairline)

                VStack(alignment: .leading, spacing: 5) {
                    sectionLabel("Security")
                    HStack(spacing: 5) {
                        ForEach([WiFiSecurity.Group.wpa3, .wpa2, .wpa, .enterprise, .open], id: \.self) { group in
                            FilterChip(
                                title: group.title,
                                isOn: model.filter.securityGroups.contains(group),
                                tint: Palette.violet
                            ) {
                                model.toggleSecurityGroup(group)
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                ToggleChip(title: "Secure only", isOn: model.filter.secureOnly) {
                    model.setSecureOnly(!model.filter.secureOnly)
                }
                ToggleChip(title: "Show hidden", isOn: model.filter.showHidden) {
                    model.setShowHidden(!model.filter.showHidden)
                }
            }

            Rectangle()
                .fill(Palette.hairlineSoft)
                .frame(height: 1)

            HStack(spacing: 14) {
                FrequencyRangeControl(model: model)

                Divider().frame(height: 34).overlay(Palette.hairline)

                VStack(alignment: .leading, spacing: 5) {
                    sectionLabel("Channel")
                    ChannelField(text: Binding(
                        get: { model.filter.channelQuery },
                        set: { model.setChannelQuery($0) }
                    ))
                }

                Spacer(minLength: 0)

                Text("Matches any overlapping channel block.")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 170, alignment: .trailing)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.hairlineSoft, lineWidth: 1)
        )
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

extension FilterBar {
    func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(Palette.textTertiary)
            .textCase(.uppercase)
            .kerning(0.6)
    }
}

// MARK: - Frequency range

struct FrequencyRangeControl: View {
    var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text("Frequency (MHz)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)
                if model.filter.frequencyRange != nil {
                    Button {
                        model.setFrequencyRange(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Palette.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear the frequency window")
                }
            }

            HStack(spacing: 5) {
                MHzField(text: mhzBinding(isMin: true), placeholder: "from")
                Text("–")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
                MHzField(text: mhzBinding(isMin: false), placeholder: "to")

                Spacer(minLength: 6)

                ForEach([WiFiBand.band24, .band5, .band6], id: \.self) { band in
                    FilterChip(
                        title: band.short,
                        isOn: model.frequencyPresetIsActive(band),
                        tint: Palette.bandColor(band)
                    ) {
                        model.toggleFrequencyPreset(band)
                    }
                    .help("\(band.title): \(Int(band.frequencyRange.lowerBound))–\(Int(band.frequencyRange.upperBound)) MHz")
                }
            }
        }
    }

    private func mhzBinding(isMin: Bool) -> Binding<String> {
        Binding(
            get: {
                let value = isMin ? model.filter.frequencyMin : model.filter.frequencyMax
                return value.map { String(format: "%.0f", $0) } ?? ""
            },
            set: { raw in
                let cleaned = raw.filter { $0.isNumber || $0 == "." }
                let value: Double? = cleaned.isEmpty ? nil : Double(cleaned)
                if isMin {
                    model.setFrequencyMin(value)
                } else {
                    model.setFrequencyMax(value)
                }
            }
        )
    }
}

struct MHzField: View {
    @Binding var text: String
    var placeholder: String
    @Environment(\.snapshotMode) private var snapshot

    var body: some View {
        HStack(spacing: 0) {
            if snapshot {
                Text(text.isEmpty ? placeholder : text)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(text.isEmpty ? Palette.textTertiary : Palette.text)
            } else {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.text)
            }
        }
        .padding(.horizontal, 7)
        .frame(width: 62, height: 22)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

struct ChannelField: View {
    @Binding var text: String
    @Environment(\.snapshotMode) private var snapshot

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "waveform.path")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Palette.textTertiary)
            if snapshot {
                Text(text.isEmpty ? "e.g. 36 or 5GHz" : text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(text.isEmpty ? Palette.textTertiary : Palette.text)
            } else {
                TextField("e.g. 36 or 5GHz", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.text)
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 124, height: 22)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

struct ToggleChip: View {
    var title: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? Palette.mint.opacity(0.85) : Color.white.opacity(0.12))
                        .frame(width: 22, height: 13)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 10, height: 10)
                        .padding(.horizontal, 1.5)
                }
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isOn ? Palette.text : Palette.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SortControl: View {
    var model: AppModel
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 9.5, weight: .bold))
                Text(model.filter.sortKey.rawValue)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(Capsule().fill(Color.white.opacity(0.05)))
            .overlay(Capsule().strokeBorder(Palette.hairlineSoft, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SortKey.allCases) { key in
                    Button {
                        model.setSort(key)
                        open = false
                    } label: {
                        HStack {
                            Text(key.rawValue)
                            Spacer()
                            if model.filter.sortKey == key {
                                Image(systemName: model.filter.sortAscending ? "chevron.up" : "chevron.down")
                            }
                        }
                        .font(.system(size: 12))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .frame(width: 160)
        }
    }
}

// MARK: - Signal floor slider

struct SignalFloorSlider: View {
    @Binding var value: Int
    private let range = -95 ... -30

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let fraction = CGFloat(value - range.lowerBound) / CGFloat(range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.10))
                    .frame(height: 5)
                Capsule()
                    .fill(LinearGradient(colors: [Palette.rose, Palette.amber, Palette.mint],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, width * fraction), height: 5)
                Circle()
                    .fill(Color.white)
                    .frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .offset(x: max(0, min(width - 13, width * fraction - 6.5)))
            }
            .frame(height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let f = min(1, max(0, gesture.location.x / width))
                        let raw = range.lowerBound + Int((CGFloat(range.upperBound - range.lowerBound) * f).rounded())
                        value = (raw / 5) * 5
                    }
            )
        }
    }
}

// MARK: - Active filter summary

struct ActiveFilterSummary: View {
    var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.cyan)
            Text(summary)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Palette.cyan.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Palette.cyan.opacity(0.16), lineWidth: 1)
        )
    }

    private var summary: String {
        var parts: [String] = []
        let query = model.filter.query.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty { parts.append("name contains “\(query)”") }
        if !model.filter.bands.isEmpty {
            parts.append("band " + model.filter.bands.map(\.short).sorted().joined(separator: "/"))
        }
        if !model.filter.securityGroups.isEmpty {
            parts.append(model.filter.securityGroups.map(\.title).sorted().joined(separator: ", "))
        }
        if !model.filter.channelQuery.isEmpty { parts.append("channel \(model.filter.channelQuery)") }
        if let frequency = model.filter.frequencyLabel { parts.append(frequency) }
        if model.filter.minRSSI > -100 { parts.append("≥ \(model.filter.minRSSI) dBm") }
        if model.filter.secureOnly { parts.append("secure only") }
        if model.filter.showHidden { parts.append("hidden shown") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Column header

struct ColumnHeaderRow: View {
    var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sortLabel("Signal", .signal)
                .frame(width: Metrics.columnSignal, alignment: .leading)
            sortLabel("Network", .name)
                .frame(maxWidth: .infinity, alignment: .leading)
            sortLabel("Band", .band)
                .frame(width: Metrics.columnBand, alignment: .leading)
            sortLabel("Channel", .channel)
                .frame(width: Metrics.columnChannel, alignment: .leading)
            sortLabel("Security", .security)
                .frame(width: Metrics.columnSecurity, alignment: .leading)
            Text("Quality")
                .font(.columnHeader)
                .foregroundStyle(Palette.textTertiary)
                .textCase(.uppercase)
                .kerning(0.6)
                .frame(width: Metrics.columnQuality, alignment: .leading)
            Spacer(minLength: 0)
        }
    }

    private func sortLabel(_ title: String, _ key: SortKey) -> some View {
        Button { model.setSort(key) } label: {
            HStack(spacing: 3) {
                Text(title)
                    .font(.columnHeader)
                    .textCase(.uppercase)
                    .kerning(0.6)
                if model.filter.sortKey == key {
                    Image(systemName: model.filter.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                }
            }
            .foregroundStyle(model.filter.sortKey == key ? Palette.cyan : Palette.textTertiary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Row

struct NetworkRow: View {
    var network: WiFiNetwork
    var isSelected: Bool
    var isConnected: Bool
    var history: NetworkRecord?
    var unnamedOrdinal: Int?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            // Signal
            HStack(spacing: 7) {
                SignalBars(rssi: network.rssi, height: 15)
                Text("\(network.rssi)")
                    .font(.mono(12, .semibold))
                    .foregroundStyle(Palette.signalColor(network.rssi))
            }
            .frame(width: Metrics.columnSignal, alignment: .leading)

            // Name
            HStack(spacing: 7) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(network.displayName)
                            .font(.rowTitle)
                            .foregroundStyle(network.isHidden ? Palette.textSecondary : Palette.text)
                            .lineLimit(1)
                        if network.isHidden {
                            Text(unnamedOrdinal.map { "hidden #\($0)" } ?? "hidden")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(Palette.amber)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Palette.amber.opacity(0.14)))
                        }
                        if isConnected {
                            HStack(spacing: 3) {
                                Circle().fill(Palette.mint).frame(width: 4, height: 4)
                                Text("connected")
                                    .font(.system(size: 8.5, weight: .bold))
                            }
                            .foregroundStyle(Palette.mint)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Palette.mint.opacity(0.12)))
                        }
                    }
                    HStack(spacing: 5) {
                        Text(network.vendor ?? network.bssid ?? (network.nameUnavailable ? "name withheld by macOS" : "Unknown vendor"))
                            .font(.rowSubtitle)
                            .foregroundStyle(network.nameUnavailable ? Palette.amber.opacity(0.85) : Palette.textTertiary)
                        if !network.isHidden {
                            Text("·").foregroundStyle(Palette.textTertiary.opacity(0.5))
                            Text("802.11\(network.phy)")
                                .font(.rowSubtitle)
                                .foregroundStyle(Palette.textTertiary)
                            Text("·").foregroundStyle(Palette.textTertiary.opacity(0.5))
                            Text(network.widthLabel)
                                .font(.rowSubtitle)
                                .foregroundStyle(Palette.textTertiary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)

            BandPill(band: network.band)
                .frame(width: Metrics.columnBand, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(network.channel > 0 ? "\(network.channel)" : "—")
                    .font(.mono(12, .semibold))
                    .foregroundStyle(Palette.text)
                Text(network.channel > 0 ? String(format: "%.0f MHz", network.frequencyMHz) : "")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Palette.textTertiary)
            }
            .frame(width: Metrics.columnChannel, alignment: .leading)

            SecurityChip(security: network.security, truncates: true)
                .frame(width: Metrics.columnSecurity, alignment: .leading)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                        .frame(width: 34, height: 4)
                    Capsule().fill(Palette.signalColor(network.rssi))
                        .frame(width: max(3, 34 * CGFloat(network.signalQuality) / 100), height: 4)
                }
                Text("\(network.signalQuality)%")
                    .font(.mono(10.5, .medium))
                    .foregroundStyle(Palette.textSecondary)
            }
            .frame(width: Metrics.columnQuality, alignment: .leading)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(height: Metrics.rowHeight)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(Palette.accentGradient)
                    .frame(width: 2.5)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var rowBackground: some View {
        ZStack(alignment: .leading) {
            if isSelected {
                LinearGradient(
                    colors: [Palette.cyan.opacity(0.16), Palette.indigo.opacity(0.06)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            } else if hovering {
                Color.white.opacity(0.035)
            } else {
                Color.clear
            }
        }
    }
}

// MARK: - Banners

struct PermissionBanner: View {
    var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.amber)
            VStack(alignment: .leading, spacing: 1) {
                Text("Network names are hidden by macOS")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.text)
                Text("Grant Location access to \(AppInfo.name) so the system reveals SSIDs and BSSIDs. Signal, channel and security are already live.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
            }
            Spacer(minLength: 0)
            Button("Open Settings") { openLocationSettings() }
                .buttonStyle(GhostButtonStyle(tint: Palette.amber, horizontal: 9, vertical: 4))
            Button("Request") { model.requestLocationAccess() }
                .buttonStyle(AccentButtonStyle(compact: true))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Palette.amber.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Palette.amber.opacity(0.25), lineWidth: 1)
        )
    }

    private func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct DemoBanner: View {
    var model: AppModel

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.violet)
            Text("Demo data — these networks are fixtures, not your Wi-Fi hardware.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.textSecondary)
            Spacer(minLength: 0)
            Button("Exit demo") { model.disableDemoMode() }
                .buttonStyle(GhostButtonStyle(tint: Palette.violet, horizontal: 9, vertical: 3))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Palette.violet.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Palette.violet.opacity(0.25), lineWidth: 1)
        )
    }
}

// MARK: - Empty states

struct ScanningPlaceholder: View {
    var body: some View {
        VStack(spacing: 12) {
            SpinnerView(size: 26, color: Palette.cyan)
            Text("Scanning for networks…")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.textSecondary)
            Text("A full channel sweep takes a few seconds.")
                .font(.system(size: 11))
                .foregroundStyle(Palette.textTertiary)
        }
    }
}

struct EmptyStateView: View {
    var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Palette.cyan.opacity(0.10))
                    .frame(width: 74, height: 74)
                Circle()
                    .strokeBorder(Palette.cyan.opacity(0.25), lineWidth: 1)
                    .frame(width: 74, height: 74)
                Image(systemName: icon)
                    .font(.system(size: 27, weight: .light))
                    .foregroundStyle(Palette.cyan)
            }

            Text(title)
                .font(.display(17, .semibold))
                .foregroundStyle(Palette.text)

            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 8) {
                if case .failed = model.state {
                    Button("Try again") { Task { await model.scan() } }
                        .buttonStyle(AccentButtonStyle(compact: true))
                } else if model.filter.isActive {
                    Button("Reset filters") { model.resetFilter() }
                        .buttonStyle(AccentButtonStyle(compact: true))
                } else {
                    Button("Scan now") { Task { await model.scan() } }
                        .buttonStyle(AccentButtonStyle(compact: true))
                }
                if model.demoMode {
                    Button("Exit demo") { model.disableDemoMode() }
                        .buttonStyle(GhostButtonStyle())
                }
            }
        }
        .padding(30)
    }

    private var icon: String {
        if case .failed = model.state { return "exclamationmark.triangle" }
        if model.filter.isActive { return "line.3.horizontal.decrease.circle" }
        return "wifi.slash"
    }

    private var title: String {
        if case .failed(let message) = model.state { return message }
        if model.filter.isActive { return "No networks match these filters" }
        if model.namesRedacted { return "Networks found, names withheld" }
        return "No networks in range"
    }

    private var message: String {
        if case .failed = model.state {
            return "Check that Wi-Fi is turned on, then scan again."
        }
        if model.filter.isActive {
            return "Loosen the name, band, channel or signal floor to see more access points."
        }
        return "Move closer to an access point or rescan — a 6 GHz-only network will not show up on older hardware."
    }
}
