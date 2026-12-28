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

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "slider.horizontal.3")
                        .scalableFont(13, .bold)
                        .foregroundStyle(Palette.cyan)
                    Text(t("Preferences"))
                        .scalableFont(19, .bold, design: .rounded)
                        .foregroundStyle(Palette.text)
                    Spacer()
                }

                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 10) {
                        card(t("Appearance"), icon: "paintbrush") {
                            HStack(spacing: 8) {
                                ForEach(AppAppearance.allCases) { choice in
                                    choiceChip(t(choice.title), selected: settings.appearance == choice, icon: icon(for: choice)) {
                                        settings.appearance = choice
                                    }
                                }
                            }
                        }

                        card(t("Text size"), icon: "textformat.size") {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    ForEach(TextSizeSetting.allCases) { choice in
                                        choiceChip(t(choice.title), selected: settings.textSize == choice, icon: nil) {
                                            settings.textSize = choice
                                        }
                                    }
                                }
                                Text("Channel 36 · 80 MHz · −48 dBm · WPA3")
                                    .font(.system(size: 11.5 * CGFloat(settings.textSize.scale), weight: .medium))
                                    .foregroundStyle(Palette.textSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                        }

                        card(t("Signal display"), icon: "cellularbars") {
                            HStack(spacing: 8) {
                                ForEach(SignalDisplay.allCases) { choice in
                                    choiceChip(choice.title, selected: settings.signalDisplay == choice, icon: nil) {
                                        settings.signalDisplay = choice
                                    }
                                }
                            }
                        }

                        card(t("Language"), icon: "globe") {
                            Picker("", selection: $settings.language) {
                                ForEach(AppLanguage.allCases) { choice in
                                    Text(choice.title).tag(choice)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 150, alignment: .leading)
                            .accessibilityLabel(t("Language"))
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        card(t("Speedtest dial"), icon: "gauge.with.needle") {
                            VStack(alignment: .leading, spacing: 7) {
                                Picker("", selection: $settings.speedGaugeScale) {
                                    ForEach(SpeedGaugeScale.allCases) { choice in
                                        Text(choice.title).tag(choice)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .frame(width: 130, alignment: .leading)
                                .accessibilityLabel(t("Speedtest dial"))
                                Text(t("Fixed before a test starts so the needle means the same in every run."))
                                    .scalableFont(10, .medium)
                                    .foregroundStyle(Palette.textTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        card(t("Menu bar"), icon: "menubar.rectangle") {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 8) {
                                    choiceChip(t("On"), selected: settings.showMenuBar, icon: nil) { settings.showMenuBar = true }
                                    choiceChip(t("Off"), selected: !settings.showMenuBar, icon: nil) { settings.showMenuBar = false }
                                }
                                Text(t("Live signal of the connected access point in the menu bar."))
                                    .scalableFont(10, .medium)
                                    .foregroundStyle(Palette.textTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        card(t("Alerts"), icon: "bell.badge") {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 8) {
                                    choiceChip(t("On"), selected: settings.alertsEnabled, icon: nil) { settings.alertsEnabled = true }
                                    choiceChip(t("Off"), selected: !settings.alertsEnabled, icon: nil) { settings.alertsEnabled = false }
                                }
                                Text(t("Notify on channel changes and strong neighbours on your channel."))
                                    .scalableFont(10, .medium)
                                    .foregroundStyle(Palette.textTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(16)
        }
        .frame(width: 680, height: 400)
    }

    /// Compact glassy section card: gradient wash, hairline highlight and a
    /// soft shadow lift it off the background.
    private func card<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .scalableFont(9.5, .bold)
                    .foregroundStyle(Palette.cyan)
                Text(title.uppercased())
                    .scalableFont(9, .bold)
                    .kerning(0.7)
                    .foregroundStyle(Palette.textTertiary)
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [Palette.wash(0.075), Palette.wash(0.035)],
                                     startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Palette.wash(0.18), Palette.wash(0.04)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing),
                              lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)
    }

    private func icon(for choice: AppAppearance) -> String {
        switch choice {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    private func choiceChip(_ title: String, selected: Bool, icon: String?, dense: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .scalableFont(dense ? 9 : 10, .semibold)
                }
                Text(title)
                    .scalableFont(dense ? 10 : 11, .semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(selected ? Palette.ink : Palette.textSecondary)
            .padding(.horizontal, dense ? 7 : 9)
            .padding(.vertical, dense ? 4.5 : 5.5)
            .frame(maxWidth: dense ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected
                          ? AnyShapeStyle(LinearGradient(colors: [Palette.cyan, Palette.mint],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(Palette.wash(0.06)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Color.white.opacity(0.25) : Palette.hairline, lineWidth: 1)
            )
            .shadow(color: Palette.cyan.opacity(selected ? 0.4 : 0), radius: 6, x: 0, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.16), value: selected)
    }
}
