import SwiftUI
import AppKit
import AirScanCore

/// User preferences that apply to the whole app: appearance and interface text size.
/// One shared instance keeps the Settings window, the menu bar and every open
/// window in sync without threading an environment object through every scene.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    var appearance: AppAppearance {
        didSet {
            guard appearance != oldValue else { return }
            save()
            applyAppearance()
        }
    }

    var textSize: TextSizeSetting {
        didSet {
            guard textSize != oldValue else { return }
            save()
        }
    }

    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            save()
        }
    }

    var showMenuBar: Bool {
        didSet {
            guard showMenuBar != oldValue else { return }
            save()
            MenuBarMonitor.shared.setEnabled(showMenuBar)
        }
    }

    var alertsEnabled: Bool {
        didSet {
            guard alertsEnabled != oldValue else { return }
            save()
            if alertsEnabled { AlertCenter.requestPermission() }
        }
    }

    var signalDisplay: SignalDisplay {
        didSet {
            guard signalDisplay != oldValue else { return }
            save()
        }
    }

    var speedGaugeScale: SpeedGaugeScale {
        didSet {
            guard speedGaugeScale != oldValue else { return }
            save()
        }
    }

    var textScale: CGFloat { CGFloat(textSize.scale) }

    /// ⌘+ / ⌘− walk through the text sizes without opening Preferences.
    func stepTextSize(by delta: Int) {
        let all = TextSizeSetting.allCases
        guard let index = all.firstIndex(of: textSize) else { return }
        let next = min(all.count - 1, max(0, index + delta))
        if all[next] != textSize { textSize = all[next] }
    }

    private static let appearanceKey = "AirScan.appearance"
    private static let textSizeKey = "AirScan.textSize"
    private static let languageKey = "AirScan.language"
    private static let menuBarKey = "AirScan.showMenuBar"
    private static let alertsKey = "AirScan.alertsEnabled"
    private static let signalDisplayKey = "AirScan.signalDisplay"
    private static let speedGaugeScaleKey = "AirScan.speedGaugeScale"

    init() {
        let defaults = UserDefaults.standard
        appearance = defaults.string(forKey: Self.appearanceKey)
            .flatMap(AppAppearance.init(rawValue:)) ?? .system
        textSize = defaults.string(forKey: Self.textSizeKey)
            .flatMap(TextSizeSetting.init(rawValue:)) ?? .default
        language = defaults.string(forKey: Self.languageKey)
            .flatMap(AppLanguage.init(rawValue:)) ?? AppLanguage.matching(preferred: Locale.preferredLanguages)
        showMenuBar = defaults.object(forKey: Self.menuBarKey) as? Bool ?? true
        alertsEnabled = defaults.bool(forKey: Self.alertsKey)
        signalDisplay = defaults.string(forKey: Self.signalDisplayKey)
            .flatMap(SignalDisplay.init(rawValue:)) ?? .dBm
        if let stored = defaults.object(forKey: Self.speedGaugeScaleKey) as? Int,
           let scale = SpeedGaugeScale(rawValue: stored) {
            speedGaugeScale = scale
        } else {
            speedGaugeScale = .default
        }
        MenuBarMonitor.shared.setEnabled(showMenuBar)
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(appearance.rawValue, forKey: Self.appearanceKey)
        defaults.set(textSize.rawValue, forKey: Self.textSizeKey)
        defaults.set(language.rawValue, forKey: Self.languageKey)
        defaults.set(showMenuBar, forKey: Self.menuBarKey)
        defaults.set(alertsEnabled, forKey: Self.alertsKey)
        defaults.set(signalDisplay.rawValue, forKey: Self.signalDisplayKey)
        defaults.set(speedGaugeScale.rawValue, forKey: Self.speedGaugeScaleKey)
    }

    /// One AppKit switch covers every window, the menu bar and the Settings panel —
    /// `preferredColorScheme` only reaches the view it is attached to.
    func applyAppearance() {
        switch appearance {
        case .system:
            NSApp?.appearance = nil
        case .light:
            NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Translate an English source string for the interface language chosen in
/// Preferences. Reads `AppSettings.shared.language`, so SwiftUI's observation
/// re-renders every view whose body calls this when the language changes.
@MainActor
func t(_ english: String) -> String {
    L10n.text(english, AppSettings.shared.language)
}

/// RSSI formatted per the signal-display preference, without unit ("−52" or "82%").
@MainActor
func signalValue(_ rssi: Int) -> String {
    switch AppSettings.shared.signalDisplay {
    case .dBm: return rssi < 0 ? "−\(abs(rssi))" : "\(rssi)"
    case .percent: return "\(SignalScale.quality(for: rssi))"
    }
}

@MainActor
func signalShort(_ rssi: Int) -> String {
    switch AppSettings.shared.signalDisplay {
    case .dBm: return rssi < 0 ? "−\(abs(rssi))" : "\(rssi)"
    case .percent: return "\(SignalScale.quality(for: rssi))%"
    }
}

@MainActor
func signalUnit(_ rssi: Int) -> String {
    AppSettings.shared.signalDisplay == .dBm ? "dBm" : "%"
}

@MainActor
func signalText(_ rssi: Int) -> String {
    AppSettings.shared.signalDisplay == .dBm ? "\(rssi) dBm" : "\(SignalScale.quality(for: rssi)) %"
}

/// The Preferences window, reachable with ⌘, like every other macOS app.
struct PreferencesView: View {
    @Bindable var settings: AppSettings

    var body: some View {
        ZStack {
            AppBackground()

            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(t("Preferences"))
                        .scalableFont(20, .bold, design: .rounded)
                        .foregroundStyle(Palette.text)
                    Spacer()
                }

                section(t("Appearance")) {
                    HStack(spacing: 8) {
                        ForEach(AppAppearance.allCases) { choice in
                            choiceChip(t(choice.title), selected: settings.appearance == choice, icon: icon(for: choice)) {
                                settings.appearance = choice
                            }
                        }
                    }
                }

                section(t("Text size")) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            ForEach(TextSizeSetting.allCases) { choice in
                                choiceChip(t(choice.title), selected: settings.textSize == choice, icon: nil) {
                                    settings.textSize = choice
                                }
                            }
                        }
                        Text("Channel 36 · 80 MHz · −48 dBm · WPA3")
                            .font(.system(size: 12 * CGFloat(settings.textSize.scale), weight: .medium))
                            .foregroundStyle(Palette.textSecondary)
                            .padding(.top, 2)
                        Text("Preview — the list, channel diagram and speed test all follow this size.")
                            .scalableFont(10.5, .medium)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }

                section(t("Language")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4),
                              alignment: .leading, spacing: 6) {
                        ForEach(AppLanguage.allCases) { choice in
                            choiceChip(choice.title, selected: settings.language == choice, icon: nil) {
                                settings.language = choice
                            }
                        }
                    }
                }

                section(t("Signal display")) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            ForEach(SignalDisplay.allCases) { choice in
                                choiceChip(choice.title, selected: settings.signalDisplay == choice, icon: nil) {
                                    settings.signalDisplay = choice
                                }
                            }
                        }
                        Text(t("Show signal strength in dBm or as a percentage."))
                            .scalableFont(10.5, .medium)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }

                section(t("Speed test dial")) {
                    VStack(alignment: .leading, spacing: 9) {
                        Picker("", selection: $settings.speedGaugeScale) {
                            ForEach(SpeedGaugeScale.allCases) { choice in
                                Text(choice.title).tag(choice)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .frame(width: 150, alignment: .leading)
                        .accessibilityLabel(t("Speed test dial"))
                        Text(t("Top of the speed-test scale, fixed before a test starts so the needle means the same in every run."))
                            .scalableFont(10.5, .medium)
                            .foregroundStyle(Palette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                section(t("Menu bar")) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            choiceChip(t("On"), selected: settings.showMenuBar, icon: nil) { settings.showMenuBar = true }
                            choiceChip(t("Off"), selected: !settings.showMenuBar, icon: nil) { settings.showMenuBar = false }
                        }
                        Text(t("Live signal, channel and band of the connected access point in the menu bar."))
                            .scalableFont(10.5, .medium)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }

                section(t("Alerts")) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            choiceChip(t("On"), selected: settings.alertsEnabled, icon: nil) { settings.alertsEnabled = true }
                            choiceChip(t("Off"), selected: !settings.alertsEnabled, icon: nil) { settings.alertsEnabled = false }
                        }
                        Text(t("Notify when your access point changes channel or a strong neighbour lands on your channel."))
                            .scalableFont(10.5, .medium)
                            .foregroundStyle(Palette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(22)
        }
        .frame(width: 520, height: 820)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .scalableFont(9.5, .semibold)
                .kerning(0.7)
                .foregroundStyle(Palette.textTertiary)
            content()
        }
    }

    private func icon(for choice: AppAppearance) -> String {
        switch choice {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    private func choiceChip(_ title: String, selected: Bool, icon: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .scalableFont(10, .semibold)
                }
                Text(title)
                    .scalableFont(11.5, .semibold)
            }
            .foregroundStyle(selected ? Palette.ink : Palette.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Palette.cyan : Palette.wash(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Palette.wash(0.25) : Palette.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
