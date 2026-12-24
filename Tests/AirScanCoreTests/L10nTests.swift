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
        let sameInBoth = ["CSV", "Options"]
        for language in [AppLanguage.german, AppLanguage.french] {
            let missing = strings.filter { !sameInBoth.contains($0) && L10n.text($0, language) == $0 }
            XCTAssertTrue(missing.isEmpty, "\(language.rawValue) is missing help strings: \(missing.prefix(5))")
        }
    }

    func testGermanAndFrenchTablesCoverTheSameKeys() {
        XCTAssertEqual(Set(L10nTables.german.keys), Set(L10nTables.french.keys))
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
        XCTAssertEqual(AppLanguage.matching(preferred: ["ja-JP", "en-GB"]), .english)
        XCTAssertEqual(AppLanguage.matching(preferred: []), .english)
        XCTAssertEqual(AppLanguage.allCases.map(\.title), ["English", "Deutsch", "Français"])
    }
}
