import Foundation

/// Interface language, chosen in Preferences. English is the source language, so
/// its "translation" is the key itself.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case german = "de"
    case french = "fr"
    case spanish = "es"
    case italian = "it"
    case portuguese = "pt"
    case dutch = "nl"
    case japanese = "ja"
    case chinese = "zh"
    case korean = "ko"
    case russian = "ru"
    case turkish = "tr"
    case polish = "pl"

    public var id: String { rawValue }

    /// Shown in their own language, so nobody has to read English to find their own.
    public var title: String {
        switch self {
        case .english: return "English"
        case .german: return "Deutsch"
        case .french: return "Français"
        case .spanish: return "Español"
        case .italian: return "Italiano"
        case .portuguese: return "Português"
        case .dutch: return "Nederlands"
        case .japanese: return "日本語"
        case .chinese: return "简体中文"
        case .korean: return "한국어"
        case .russian: return "Русский"
        case .turkish: return "Türkçe"
        case .polish: return "Polski"
        }
    }

    /// First language from the system that the app speaks, else English.
    public static func matching(preferred: [String]) -> AppLanguage {
        for tag in preferred {
            let prefix = String(tag.prefix(2)).lowercased()
            if let hit = AppLanguage(rawValue: prefix) { return hit }
        }
        return .english
    }
}

/// Look strings up by their English text. Anything untranslated falls back to the
/// English source instead of showing an empty label or a key.
public enum L10n {
    public static func text(_ english: String, _ language: AppLanguage) -> String {
        switch language {
        case .english: return english
        case .german: return L10nTables.german[english] ?? english
        case .french: return L10nTables.french[english] ?? english
        default: return L10nTablesMulti.table(language)[english] ?? english
        }
    }

    public static func table(_ language: AppLanguage) -> [String: String] {
        switch language {
        case .english: return [:]
        case .german: return L10nTables.german
        case .french: return L10nTables.french
        default: return L10nTablesMulti.table(language)
        }
    }
}
