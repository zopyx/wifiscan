import SwiftUI
import AirScanCore

struct NetworksView: View {
    var model: AppModel
    @Environment(\.snapshotRowLimit) private var snapshotRowLimit
    /// Group keys the user has opened; groups start collapsed.
    @State private var expandedGroups: Set<String> = []

    private var rows: [WiFiNetwork] {
        guard let snapshotRowLimit else { return model.visibleNetworks }
        return Array(model.visibleNetworks.prefix(snapshotRowLimit))
    }

    private var clippedRowCount: Int {
        max(0, model.visibleNetworks.count - rows.count)
    }

    /// VoiceOver sentence per row: what it is, how strong, where, how secure.
    private func rowDescription(for network: WiFiNetwork) -> String {
        var parts: [String] = [t(network.displayName)]
        parts.append(signalText(network.rssi))
        if !network.isHidden {
            parts.append(network.band.rawValue)
            parts.append("\(t("Channel")) \(network.channel)")
            parts.append(network.security.label)
        }
        if network.id == model.connectedID { parts.append(t("Connected")) }
        return parts.joined(separator: ", ")
    }

    /// Several access points can broadcast no SSID at all; they are distinct APs,
    /// so number them instead of rendering four identical t("Hidden network") rows.
    private var unnamedOrdinals: [String: Int] {
        var result: [String: Int] = [:]
        var index = 0
        for network in rows where network.isHidden {
            index += 1
            result[network.id] = index
        }
        return result
    }

    /// Rows bucketed by SSID while `Group by name` is on. Hidden and withheld
    /// names stay single rows: they are distinct access points, not one network.
    private var groups: [NetworkGroup] {
        var order: [String] = []
        var buckets: [String: [WiFiNetwork]] = [:]
        for network in rows {
            let key = network.isHidden ? "ap:\(network.id)" : "ssid:\(network.ssid)"
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = []
            }
            buckets[key]?.append(network)
        }
        return order.map { key in
            let members = buckets[key] ?? []
            return NetworkGroup(id: key, title: members.first?.displayName ?? key, rows: members)
        }
    }

    private func toggleGroup(_ id: String) {
        if expandedGroups.contains(id) {
            expandedGroups.remove(id)
        } else {
            expandedGroups.insert(id)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ContentHeader(
                title: t("Networks"),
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
                if model.groupByName {
                    groupedRows
                } else {
                    flatRows
                }
            }
        }
    }

    private var flatRows: some View {
        VStack(spacing: 0) {
            ForEach(rows) { network in
                networkRow(network)
                rowDivider(leading: 20)
            }
            clippedNotice
        }
    }

    private var groupedRows: some View {
        VStack(spacing: 0) {
            ForEach(groups) { group in
                NetworkGroupHeader(
                    group: group,
                    isExpanded: expandedGroups.contains(group.id),
                    hasSelectedChild: group.rows.contains { $0.id == model.selectedID }
                ) {
                    toggleGroup(group.id)
                }
                rowDivider(leading: 20)
                if expandedGroups.contains(group.id) {
                    ForEach(group.rows) { network in
                        networkRow(network)
                            .padding(.leading, 18)
                            .background(alignment: .leading) { groupGuide }
                        rowDivider(leading: 38)
                    }
                }
            }
            clippedNotice
        }
    }

    private func rowDivider(leading: CGFloat) -> some View {
        Divider()
            .overlay(Palette.hairlineSoft)
            .padding(.leading, leading)
    }

    private var groupGuide: some View {
        Rectangle()
            .fill(Palette.hairlineSoft)
            .frame(width: 1)
            .padding(.leading, 29)
    }

    @ViewBuilder
    private var clippedNotice: some View {
        if clippedRowCount > 0 {
            HStack(spacing: 6) {
                Image(systemName: "chevron.down")
                    .scalableFont(8.5, .bold)
                Text("\(clippedRowCount) \(clippedRowCount == 1 ? t("more network") : t("more networks")) \(t("below"))")
                    .scalableFont(10.5, .medium)
            }
            .foregroundStyle(Palette.textTertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private func networkRow(_ network: WiFiNetwork) -> some View {
        let rowLabel: String = rowDescription(for: network)
        let rowSelected: Bool = network.id == model.selectedID
        return NetworkRow(
            network: network,
            isSelected: rowSelected,
            isConnected: network.id == model.connectedID,
            history: model.history.record(for: network.id),
            unnamedOrdinal: unnamedOrdinals[network.id]
        )
        .onTapGesture { model.select(network) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowLabel)
        .accessibilityAddTraits(rowSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.select(network) }
        .contextMenu {
            Button(t("Copy network name")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(network.displayName, forType: .string)
            }
            if let bssid = network.bssid {
                Button(t("Copy BSSID")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(bssid, forType: .string)
                }
            }
            Button(t("Filter by this name")) {
                model.setQuery(network.ssid)
            }
            Button("Show only \(network.band.title)") {
                model.filter.bands = [network.band]
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .scalableFont(9.5, .semibold)
                .foregroundStyle(Palette.textTertiary)
            Text(model.demoMode ? "\(model.networks.count) networks · demo fixtures" : model.statusLine)
                .scalableFont(10.5, .medium)
                .foregroundStyle(Palette.textTertiary)
            Text("·")
                .foregroundStyle(Palette.textTertiary.opacity(0.5))
            Text(model.location == .granted ? t("Names: visible") : (model.location == .unknown ? t("Names: —") : t("Names: hidden")))
                .scalableFont(10.5, .medium)
                .foregroundStyle(model.location == .granted ? Palette.textTertiary : Palette.amber.opacity(0.8))
            Spacer(minLength: 0)
            if model.autoRefresh != .off {
                HStack(spacing: 4) {
                    Circle().fill(Palette.mint).frame(width: 5, height: 5)
                    Text("auto \(model.autoRefresh.shortTitle)")
                        .scalableFont(10, .semibold)
                        .foregroundStyle(Palette.mint.opacity(0.9))
                }
            }
            Text("⌘R rescan · ⌘F search · ⌘E export")
                .scalableFont(10, .medium)
                .foregroundStyle(Palette.textTertiary.opacity(0.75))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Palette.wash(0.02))
        .overlay(alignment: .top) { Hairline() }
    }
}

// MARK: - Inline channel panel

/// Optional half of the t("Networks") page: the channel analysis for one band,
/// without leaving the list. Toggled from the filter bar or `⇧⌘K`.
struct ChannelPanel: View {
    var model: AppModel

    private var band: WiFiBand { model.channelsBand }
    private var bars: [ChannelBar] { ChannelAnalysis.bars(for: model.networks, band: band) }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.xaxis")
                    .scalableFont(10, .semibold)
                    .foregroundStyle(Palette.cyan)
                Text("Channel usage")
                    .scalableFont(11.5, .semibold)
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
                            .scalableFont(9, .bold)
                        Text("quietest: channel \(recommendation.channel)")
                            .scalableFont(10.5, .semibold)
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
                        .scalableFont(9, .bold)
                        .foregroundStyle(Palette.textTertiary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t("Hide the channel panel"))
            }

            if bars.isEmpty {
                Text("No access points on \(band.title)")
                    .scalableFont(11, .medium)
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
        .background(Palette.wash(0.022))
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
                    .scalableFont(22, .bold, design: .rounded)
                    .foregroundStyle(Palette.text)
                Text(subtitle)
                    .scalableFont(11.5, .medium)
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
                BeforeAfterButton(model: model)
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
    var placeholder = t("Name, BSSID, vendor…")

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .scalableFont(11, .semibold)
                .foregroundStyle(Palette.textTertiary)

            if snapshot {
                Text(text.isEmpty ? placeholder : text)
                    .scalableFont(12, .medium)
                    .foregroundStyle(text.isEmpty ? Palette.textTertiary : Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .scalableFont(12, .medium)
                    .foregroundStyle(Palette.text)
                    .focused($focused)
            }

            if !text.isEmpty {
                Image(systemName: "xmark.circle.fill")
                    .scalableFont(10)
                    .foregroundStyle(Palette.textTertiary)
                    .onTapGesture { text = "" }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Palette.wash(0.055))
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
                        .scalableFont(11.5, .semibold)
                }
            }
            .frame(width: 28, height: 26)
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
        .foregroundStyle(Palette.text)
        .help(t("Rescan (⌘R)"))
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
                    .scalableFont(10.5, .semibold)
                Text(model.autoRefresh == .off ? t("Auto") : model.autoRefresh.shortTitle)
                    .scalableFont(10.5, .semibold)
            }
            .foregroundStyle(model.autoRefresh == .off ? Palette.textSecondary : Palette.mint)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Palette.wash(0.055))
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
                    .scalableFont(10, .semibold)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 2)
                Text(t("Auto refresh waits for the running scan before the next one."))
                    .scalableFont(9.5, .medium)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(AutoRefresh.allCases.filter { $0 != .two }) { interval in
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
                        .scalableFont(12)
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
                .scalableFont(11.5, .semibold)
                .frame(width: 28, height: 26)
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
        .foregroundStyle(Palette.text)
        .help(t("Export visible networks as CSV (⌘E)"))
    }
}

// MARK: - Filter bar

struct FilterBar: View {
    var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                FilterChip(title: t("All"), isOn: model.filter.bands.isEmpty, tint: Palette.text) {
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
                    title: t("Channels"),
                    isOn: model.showChannelsPanel,
                    tint: Palette.cyan,
                    systemImage: "chart.bar.xaxis"
                ) {
                    model.setShowChannelsPanel(!model.showChannelsPanel)
                }
                .help(t("Show the channel analysis on this page too"))

                if model.hiddenCount > 0 || model.filter.showHidden {
                    FilterChip(
                        title: "Hidden \(model.hiddenCount)",
                        isOn: model.filter.showHidden,
                        tint: Palette.amber,
                        systemImage: "eye.slash"
                    ) {
                        model.setShowHidden(!model.filter.showHidden)
                    }
                    .help(t("Access points that broadcast no SSID are hidden by default"))
                }

                Button {
                    withAnimation(.easeOut(duration: 0.15)) { model.advancedFiltersExpanded.toggle() }
                } label: {
                    FilterChip(
                        title: t("Filters"),
                        isOn: model.advancedFiltersExpanded || model.filter.activeCount > 0,
                        tint: Palette.indigo,
                        systemImage: "slider.horizontal.3"
                    )
                }
                .buttonStyle(.plain)

                Button {
                    model.groupByName.toggle()
                } label: {
                    FilterChip(
                        title: t("Group by name"),
                        isOn: model.groupByName,
                        tint: Palette.cyan,
                        systemImage: "square.stack.3d.up"
                    )
                }
                .buttonStyle(.plain)
                .help(t("Group access points of the same network name"))

                if model.filter.isActive {
                    Button { model.resetFilter() } label: {
                        Text("Reset")
                            .scalableFont(11, .semibold)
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
                        .scalableFont(11, .semibold)
                        .foregroundStyle(model.inspectorVisible ? Palette.cyan : Palette.textTertiary)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t("Toggle inspector (⌘I)"))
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
                        sectionLabel(t("Signal floor"))
                        Text("\(model.filter.minRSSI) dBm")
                            .scalableFont(9.5, .semibold, design: .monospaced)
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
                    sectionLabel(t("Security"))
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

                ToggleChip(title: t("Secure only"), isOn: model.filter.secureOnly) {
                    model.setSecureOnly(!model.filter.secureOnly)
                }
                ToggleChip(title: t("Show hidden"), isOn: model.filter.showHidden) {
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
                    sectionLabel(t("Channel"))
                    ChannelField(text: Binding(
                        get: { model.filter.channelQuery },
                        set: { model.setChannelQuery($0) }
                    ))
                }

                Spacer(minLength: 0)

                Text("Matches any overlapping channel block.")
                    .scalableFont(9.5, .medium)
                    .foregroundStyle(Palette.textTertiary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 170, alignment: .trailing)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.wash(0.035))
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
            .scalableFont(9.5, .semibold)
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
                    .scalableFont(9.5, .semibold)
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)
                if model.filter.frequencyRange != nil {
                    Button {
                        model.setFrequencyRange(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .scalableFont(9)
                            .foregroundStyle(Palette.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help(t("Clear the frequency window"))
                }
            }

            HStack(spacing: 5) {
                MHzField(text: mhzBinding(isMin: true), placeholder: "from")
                Text("–")
                    .scalableFont(10, .medium)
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
                    .scalableFont(11, .medium, design: .monospaced)
                    .foregroundStyle(text.isEmpty ? Palette.textTertiary : Palette.text)
            } else {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .scalableFont(11, .medium, design: .monospaced)
                    .foregroundStyle(Palette.text)
            }
        }
        .padding(.horizontal, 7)
        .frame(width: 62, height: 22)
        .background(Capsule().fill(Palette.wash(0.06)))
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

struct ChannelField: View {
    @Binding var text: String
    @Environment(\.snapshotMode) private var snapshot

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "waveform.path")
                .scalableFont(9.5, .semibold)
                .foregroundStyle(Palette.textTertiary)
            if snapshot {
                Text(text.isEmpty ? "e.g. 36 or 5GHz" : text)
                    .scalableFont(11, .medium)
                    .foregroundStyle(text.isEmpty ? Palette.textTertiary : Palette.text)
            } else {
                TextField("e.g. 36 or 5GHz", text: $text)
                    .textFieldStyle(.plain)
                    .scalableFont(11, .medium)
                    .foregroundStyle(Palette.text)
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 124, height: 22)
        .background(Capsule().fill(Palette.wash(0.06)))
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
                        .fill(isOn ? Palette.mint.opacity(0.85) : Palette.wash(0.12))
                        .frame(width: 22, height: 13)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 10, height: 10)
                        .padding(.horizontal, 1.5)
                }
                Text(title)
                    .scalableFont(10.5, .medium)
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
                    .scalableFont(9.5, .bold)
                Text(model.filter.sortKey.rawValue)
                    .scalableFont(10.5, .semibold)
            }
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(Capsule().fill(Palette.wash(0.05)))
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
                        .scalableFont(12)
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
                    .fill(Palette.wash(0.10))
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

/// One removable chip per active filter condition, so a single condition can be
/// cleared without throwing away the rest of the narrowing.
struct ActiveFilterSummary: View {
    var model: AppModel

    private enum Condition: Identifiable {
        case query
        case band(WiFiBand)
        case security(WiFiSecurity.Group)
        case channel
        case frequency
        case signalFloor
        case secureOnly
        case showHidden

        var id: String {
            switch self {
            case .query: return "query"
            case .band(let band): return "band-\(band.rawValue)"
            case .security(let group): return "security-\(group.rawValue)"
            case .channel: return "channel"
            case .frequency: return "frequency"
            case .signalFloor: return "signal-floor"
            case .secureOnly: return "secure-only"
            case .showHidden: return "show-hidden"
            }
        }
    }

    private var conditions: [Condition] {
        var items: [Condition] = []
        if !model.filter.query.trimmingCharacters(in: .whitespaces).isEmpty {
            items.append(.query)
        }
        for band in [WiFiBand.band24, .band5, .band6, .unknown] where model.filter.bands.contains(band) {
            items.append(.band(band))
        }
        for group in WiFiSecurity.Group.allCases where model.filter.securityGroups.contains(group) {
            items.append(.security(group))
        }
        if !model.filter.channelQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            items.append(.channel)
        }
        if model.filter.frequencyRange != nil {
            items.append(.frequency)
        }
        if model.filter.minRSSI > -100 {
            items.append(.signalFloor)
        }
        if model.filter.secureOnly {
            items.append(.secureOnly)
        }
        if model.filter.showHidden {
            items.append(.showHidden)
        }
        return items
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .scalableFont(10, .semibold)
                .foregroundStyle(Palette.cyan)

            ForEach(conditions) { condition in
                RemovableFilterChip(label: label(for: condition)) {
                    clear(condition)
                }
            }

            Spacer(minLength: 0)

            Button {
                model.resetFilter()
            } label: {
                Text(t("Reset"))
                    .scalableFont(10.5, .semibold)
                    .foregroundStyle(Palette.textTertiary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t("Reset filters"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Palette.cyan.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Palette.cyan.opacity(0.14), lineWidth: 1)
        )
    }

    private func label(for condition: Condition) -> String {
        switch condition {
        case .query:
            let query = model.filter.query.trimmingCharacters(in: .whitespaces)
            return "\(t("Name contains")) “\(query)”"
        case .band(let band):
            return t(band.title)
        case .security(let group):
            return t(group.title)
        case .channel:
            let query = model.filter.channelQuery.trimmingCharacters(in: .whitespaces)
            return "\(t("Channel")) \(query)"
        case .frequency:
            return "\(t("Frequency (MHz)")) \(model.filter.frequencyLabel ?? "")"
        case .signalFloor:
            return "\(t("Signal floor")) ≥ \(model.filter.minRSSI) dBm"
        case .secureOnly:
            return t("Secure only")
        case .showHidden:
            return t("Show hidden")
        }
    }

    private func clear(_ condition: Condition) {
        switch condition {
        case .query:
            model.setQuery("")
        case .band(let band):
            model.toggleBand(band)
        case .security(let group):
            model.toggleSecurityGroup(group)
        case .channel:
            model.setChannelQuery("")
        case .frequency:
            model.setFrequencyRange(nil)
        case .signalFloor:
            model.setMinRSSI(-100)
        case .secureOnly:
            model.setSecureOnly(false)
        case .showHidden:
            model.setShowHidden(false)
        }
    }
}

/// A filter chip with its own remove button, styled like `FilterChip`.
struct RemovableFilterChip: View {
    var label: String
    var remove: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Text(label)
                .scalableFont(10.5, .semibold)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark")
                    .scalableFont(7.5, .bold)
                    .foregroundStyle(Palette.cyan)
                    .frame(width: 14, height: 14)
                    .background(Circle().fill(Palette.wash(0.06)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(t("Remove")) \(label)")
            .help("\(t("Remove")) \(label)")
        }
        .padding(.leading, 9)
        .padding(.trailing, 5)
        .padding(.vertical, 4)
        .background(Capsule().fill(Palette.wash(0.055)))
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - Network groups

/// Every access point of one SSID, rendered as one collapsible row while
/// `Group by name` is on. Rows keep their flat order inside the group.
struct NetworkGroup: Identifiable {
    let id: String
    let title: String
    let rows: [WiFiNetwork]

    var strongestRSSI: Int { rows.map(\.rssi).max() ?? -100 }

    var bands: [WiFiBand] {
        WiFiBand.allCases.filter { band in rows.contains { $0.band == band } }
    }
}

/// Group row: name, access-point count, strongest signal and the bands in use.
struct NetworkGroupHeader: View {
    var group: NetworkGroup
    var isExpanded: Bool
    var hasSelectedChild: Bool
    var toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            headerContent
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(isExpanded ? t("Collapse") : t("Expand"))
    }

    private var headerContent: some View {
        HStack(spacing: 7) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .scalableFont(8.5, .bold)
                .foregroundStyle(Palette.textTertiary)
                .frame(width: 10)

            Text(t(group.title))
                .scalableFont(13, .semibold)
                .foregroundStyle(hasSelectedChild ? Palette.cyan : Palette.text)
                .lineLimit(1)

            countBadge

            Spacer(minLength: 8)

            SignalBars(rssi: group.strongestRSSI, height: 13)
            Text(signalShort(group.strongestRSSI))
                .scalableFont(11.5, .semibold, design: .monospaced)
                .foregroundStyle(Palette.signalColor(group.strongestRSSI))

            HStack(spacing: 4) {
                ForEach(group.bands) { band in
                    BandPill(band: band, compact: true)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hasSelectedChild ? Palette.wash(0.04) : Palette.wash(0.022))
        .contentShape(Rectangle())
    }

    private var countBadge: some View {
        Text(countText)
            .scalableFont(9.5, .semibold)
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Palette.wash(0.06)))
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            .fixedSize()
    }

    private var countText: String {
        let count = group.rows.count
        let unit = t(count == 1 ? "access point" : "access points")
        return "\(count) \(unit)"
    }

    private var accessibilityText: String {
        "\(t(group.title)), \(countText), \(signalText(group.strongestRSSI))"
    }
}

// MARK: - Column header

struct ColumnHeaderRow: View {
    var model: AppModel
    @Environment(\.textScale) private var textScale

    private var scale: CGFloat { max(1, textScale) }
    /// In percent mode the Signal column already shows quality; the Quality
    /// column would repeat it, so it is dropped.
    private var showsQuality: Bool { AppSettings.shared.signalDisplay == .dBm }

    var body: some View {
        HStack(spacing: 0) {
            sortLabel(t("Network"), .name)
                .frame(maxWidth: .infinity, alignment: .leading)
            sortLabel(t("Signal"), .signal)
                .frame(width: Metrics.columnSignal * scale, alignment: .leading)
                .help(t("RSSI is the received signal in dBm: −50 strong, −80 marginal."))
            sortLabel(t("Band"), .band)
                .frame(width: Metrics.columnBand * scale, alignment: .leading)
            sortLabel(t("Channel"), .channel)
                .frame(width: Metrics.columnChannel * scale, alignment: .leading)
            sortLabel(t("Security"), .security)
                .frame(width: Metrics.columnSecurity * scale, alignment: .leading)
            if showsQuality {
                Text("Quality")
                    .scalableFont(10, .semibold)
                    .foregroundStyle(Palette.textTertiary)
                    .textCase(.uppercase)
                    .kerning(0.6)
                    .frame(width: Metrics.columnQuality * scale, alignment: .leading)
            }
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
                        .scalableFont(7, .bold)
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
    @Environment(\.textScale) private var rowTextScale

    private var scale: CGFloat { max(1, rowTextScale) }
    var network: WiFiNetwork
    var isSelected: Bool
    var isConnected: Bool
    var history: NetworkRecord?
    var unnamedOrdinal: Int?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            // Name
            HStack(spacing: 7) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(t(network.displayName))
                            .scalableFont(13.5, .semibold)
                            .foregroundStyle(network.isHidden ? Palette.textSecondary : Palette.text)
                            .lineLimit(1)
                        if network.isHidden && !network.nameUnavailable {
                            Text(t(unnamedOrdinal.map { "hidden #\($0)" } ?? "hidden"))
                                .scalableFont(8.5, .bold)
                                .foregroundStyle(Palette.amber)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Palette.amber.opacity(0.14)))
                        }
                        if isConnected {
                            HStack(spacing: 3) {
                                Circle().fill(Palette.mint).frame(width: 4, height: 4)
                                Text("connected")
                                    .scalableFont(8.5, .bold)
                            }
                            .foregroundStyle(Palette.mint)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Palette.mint.opacity(0.12)))
                        }
                    }
                    HStack(spacing: 5) {
                        Text(network.vendor ?? network.bssid ?? (network.nameUnavailable ? "name withheld by macOS" : t("Unknown vendor")))
                            .scalableFont(11, .medium)
                            .lineLimit(1)
                            .foregroundStyle(network.nameUnavailable ? Palette.amber.opacity(0.85) : Palette.textTertiary)
                        if !network.isHidden {
                            Text("·").foregroundStyle(Palette.textTertiary.opacity(0.5))
                            Text("802.11\(network.phy)")
                                .scalableFont(11, .medium)
                                .foregroundStyle(Palette.textTertiary)
                            Text("·").foregroundStyle(Palette.textTertiary.opacity(0.5))
                            Text(network.widthLabel)
                                .scalableFont(11, .medium)
                                .foregroundStyle(Palette.textTertiary)
                        }
                    }.lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)


            // Signal
            HStack(spacing: 7) {
                SignalBars(rssi: network.rssi, height: 15)
                Text(signalShort(network.rssi))
                    .scalableFont(12, .semibold, design: .monospaced)
                    .foregroundStyle(Palette.signalColor(network.rssi))
            }
            .frame(width: Metrics.columnSignal * scale, alignment: .leading)

            BandPill(band: network.band)
                .frame(width: Metrics.columnBand * scale, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(network.channel > 0 ? "\(network.channel)" : "—")
                    .scalableFont(12, .semibold, design: .monospaced)
                    .foregroundStyle(Palette.text)
                Text(network.channel > 0 ? String(format: "%.0f MHz", network.frequencyMHz) : "")
                    .scalableFont(9, .medium)
                    .foregroundStyle(Palette.textTertiary)
            }
            .frame(width: Metrics.columnChannel, alignment: .leading)

            SecurityChip(security: network.security, truncates: true)
                .frame(width: Metrics.columnSecurity * scale, alignment: .leading)

            if AppSettings.shared.signalDisplay == .dBm {
                HStack(spacing: 6) {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.wash(0.10))
                            .frame(width: 34, height: 4)
                        Capsule().fill(Palette.signalColor(network.rssi))
                            .frame(width: max(3, 34 * CGFloat(network.signalQuality) / 100), height: 4)
                    }
                    Text("\(network.signalQuality)%")
                        .scalableFont(10.5, .medium, design: .monospaced)
                        .foregroundStyle(Palette.textSecondary)
                }
                .frame(width: Metrics.columnQuality * scale, alignment: .leading)
            }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: Metrics.rowHeight * scale)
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
                Palette.wash(0.035)
            } else {
                Color.clear
            }
        }
    }
}

// MARK: - Banners

struct PermissionBanner: View {
    var model: AppModel
    @State private var showLocationExplainer = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .scalableFont(13, .semibold)
                .foregroundStyle(Palette.amber)
            VStack(alignment: .leading, spacing: 1) {
                Text("Network names are hidden by macOS")
                    .scalableFont(11.5, .semibold)
                    .foregroundStyle(Palette.text)
                Text("Grant Location access to \(AppInfo.name) so the system reveals SSIDs and BSSIDs. Signal, channel and security are already live.")
                    .scalableFont(10.5, .medium)
                    .foregroundStyle(Palette.textSecondary)
            }
            Spacer(minLength: 0)
            Button(t("Try with sample data")) { model.enableDemoMode() }
                .buttonStyle(GhostButtonStyle(tint: Palette.cyan, horizontal: 9, vertical: 4))
            if model.location == .denied {
                Button(t("Open Settings")) { openLocationSettings() }
                    .buttonStyle(GhostButtonStyle(tint: Palette.amber, horizontal: 9, vertical: 4))
            }
            if model.location == .notDetermined || model.location == .unknown {
                Button(t("Request")) { showLocationExplainer = true }
                    .buttonStyle(AccentButtonStyle(compact: true))
            }
        }
        .sheet(isPresented: $showLocationExplainer) { locationExplainer }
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

    private var locationExplainer: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(t("Allow Location access?"))
                .scalableFont(16, .bold, design: .rounded)
                .foregroundStyle(Palette.text)
            Text(t("macOS only reveals Wi-Fi network names to apps with Location permission. Wifi AirScan never reads coordinates. Without the permission every radio value still shows — just without the SSIDs."))
                .scalableFont(12, .medium)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button(t("Not now")) { showLocationExplainer = false }
                    .buttonStyle(GhostButtonStyle(tint: Palette.textSecondary))
                Button(t("Continue")) {
                    showLocationExplainer = false
                    model.requestLocationAccess()
                }
                .buttonStyle(AccentButtonStyle(compact: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 440)
        .background(Palette.inkRaised)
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
                .scalableFont(12, .semibold)
                .foregroundStyle(Palette.violet)
            Text("Demo data — these networks are fixtures, not your Wi-Fi hardware.")
                .scalableFont(11, .medium)
                .foregroundStyle(Palette.textSecondary)
            Spacer(minLength: 0)
            Button(t("Exit demo")) { model.disableDemoMode() }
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
                .scalableFont(13, .semibold)
                .foregroundStyle(Palette.textSecondary)
            Text("A full channel sweep takes a few seconds.")
                .scalableFont(11)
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
                    .scalableFont(27, .light)
                    .foregroundStyle(Palette.cyan)
            }

            Text(title)
                .scalableFont(17, .semibold, design: .rounded)
                .foregroundStyle(Palette.text)

            Text(message)
                .scalableFont(12, .medium)
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 8) {
                if case .failed = model.state {
                    Button(t("Try again")) { Task { await model.scan() } }
                        .buttonStyle(AccentButtonStyle(compact: true))
                } else if model.filter.isActive {
                    Button(t("Reset filters")) { model.resetFilter() }
                        .buttonStyle(AccentButtonStyle(compact: true))
                } else {
                    Button(t("Scan now")) { Task { await model.scan() } }
                        .buttonStyle(AccentButtonStyle(compact: true))
                }
                if model.demoMode {
                    Button(t("Exit demo")) { model.disableDemoMode() }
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
        if model.filter.isActive { return t("No networks match these filters") }
        if model.namesRedacted { return t("Networks found, names withheld") }
        return t("No networks in range")
    }

    private var message: String {
        if case .failed = model.state {
            return t("Check that Wi-Fi is turned on, then scan again.")
        }
        if model.filter.isActive {
            return "Loosen the name, band, channel or signal floor to see more access points."
        }
        return "Move closer to an access point or rescan — a 6 GHz-only network will not show up on older hardware."
    }
}
