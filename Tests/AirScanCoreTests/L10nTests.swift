import XCTest
@testable import AirScanCore

final class L10nTests: XCTestCase {

    /// Every string the Help renders in English — headings, summaries and body
    /// paragraphs extracted from docs/help.md — must exist in both translations.
    func testHelpIsFullyTranslated() throws {
        let docs = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // AirScanCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // repo root
            .appendingPathComponent("docs/help.md")
        let markdown = try String(contentsOf: docs, encoding: .utf8)

        var strings: [String] = []
        for raw in markdown.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("# ") || line.hasPrefix("Topics: ") { continue }
            if line.hasPrefix("## ") { strings.append(String(line.dropFirst(3))); continue }
            if line.hasPrefix("### ") { strings.append(String(line.dropFirst(4))); continue }
            if line.hasPrefix("_") && line.hasSuffix("_") {
                strings.append(String(line.dropFirst().dropLast())); continue
            }
            strings.append(line)
        }
        XCTAssertGreaterThan(strings.count, 80)

        // Words that are correct as they are in that language (CSV, French "Options").
        let sameInBoth = ["CSV", "Options", "Speedtest"]
        for language in [AppLanguage.german, AppLanguage.french] {
            let missing = strings.filter { !sameInBoth.contains($0) && L10n.text($0, language) == $0 }
            XCTAssertTrue(missing.isEmpty, "\(language.rawValue) is missing help strings: \(missing.prefix(5))")
        }
    }

    func testEveryLanguageCoversTheSameKeys() {
        let base = Set(L10nTables.german.keys)
        for language in AppLanguage.allCases where language != .english {
            XCTAssertEqual(Set(L10n.table(language).keys), base, "\(language.rawValue) key set differs")
        }
        XCTAssertEqual(AppLanguage.allCases.count, 13)
    }

    /// The ten machine-generated languages must cover the whole Help too;
    /// identical values are fine (CSV, Server, Options …).
    func testAdditionalLanguagesCoverEveryHelpString() throws {
        let docs = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/help.md")
        let markdown = try String(contentsOf: docs, encoding: .utf8)
        let lines = markdown.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("# ") && !$0.hasPrefix("Topics: ") }
        for language in [AppLanguage.spanish, .italian, .portuguese, .dutch, .japanese,
                         .chinese, .korean, .russian, .turkish, .polish] {
            let table = L10n.table(language)
            for line in lines {
                let key = line.hasPrefix("## ") ? String(line.dropFirst(3))
                    : line.hasPrefix("### ") ? String(line.dropFirst(4))
                    : (line.hasPrefix("_") && line.hasSuffix("_")) ? String(line.dropFirst().dropLast())
                    : line
                XCTAssertNotNil(table[key], "\(language.rawValue) has no entry for: \(key.prefix(40))")
            }
        }
    }

    func testNoEmptyTranslationsAndEnglishIsIdentity() {
        // Identical values are fine where the word is the same in both languages
        // (Server, System, Download, CSV …); only emptiness is an error.
        for (key, value) in L10nTables.german {
            XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "empty German value for \(key)")
        }
        for (key, value) in L10nTables.french {
            XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "empty French value for \(key)")
        }
        XCTAssertEqual(L10n.text("Networks", .english), "Networks")
        XCTAssertEqual(L10n.text("networks", .english), "networks", "unknown strings pass through")
        XCTAssertEqual(L10n.text("no such key", .german), "no such key")
    }

    func testChromeVocabularyIsTranslated() {
        let chrome = ["Networks", "Channels", "Speed test", "Preferences", "Appearance",
                      "Text size", "Language", "Under load", "Preferences", "Start test",
                      "Large", "Larger", "Largest", "Light", "Dark"]
        for key in chrome {
            XCTAssertNotEqual(L10n.text(key, .german), key, "German missing \(key)")
            XCTAssertNotEqual(L10n.text(key, .french), key, "French missing \(key)")
        }
    }

    func testLanguageMatchingUsesSystemPreferenceOrder() {
        XCTAssertEqual(AppLanguage.matching(preferred: ["de-DE", "en-US"]), .german)
        XCTAssertEqual(AppLanguage.matching(preferred: ["fr-CA"]), .french)
        XCTAssertEqual(AppLanguage.matching(preferred: ["sv-SE", "en-GB"]), .english)
        XCTAssertEqual(AppLanguage.matching(preferred: ["ja-JP", "en-GB"]), .japanese)
        XCTAssertEqual(AppLanguage.matching(preferred: []), .english)
        XCTAssertEqual(AppLanguage.matching(preferred: ["ja-JP"]), .japanese)
        XCTAssertEqual(AppLanguage.matching(preferred: ["zh-Hans-CN"]), .chinese)
        XCTAssertEqual(AppLanguage.matching(preferred: ["pt-BR"]), .portuguese)
        XCTAssertEqual(AppLanguage.matching(preferred: ["ru-RU"]), .russian)
        XCTAssertEqual(AppLanguage.allCases.map(\.title).prefix(3), ["English", "Deutsch", "Français"])
    }
}
