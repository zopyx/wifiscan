import XCTest
@testable import AirScanCore

final class HelpContentTests: XCTestCase {

    func testTopicsAreUniqueAndPopulated() {
        let ids = HelpContent.topics.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "topic ids must be unique")
        XCTAssertEqual(ids.count, 9, "the help menu and docs expect nine topics")

        for topic in HelpContent.topics {
            XCTAssertFalse(topic.title.isEmpty, "\(topic.id) has no title")
            XCTAssertFalse(topic.summary.isEmpty, "\(topic.id) has no summary")
            XCTAssertFalse(topic.symbol.isEmpty, "\(topic.id) has no symbol")
            XCTAssertFalse(topic.sections.isEmpty, "\(topic.id) has no sections")
            for section in topic.sections {
                XCTAssertFalse(section.heading.isEmpty, "\(topic.id) has a section without a heading")
                XCTAssertFalse(section.paragraphs.isEmpty, "\(topic.id)/\(section.heading) is empty")
                for paragraph in section.paragraphs {
                    XCTAssertFalse(paragraph.trimmingCharacters(in: .whitespaces).isEmpty,
                                   "\(topic.id)/\(section.heading) has a blank paragraph")
                }
            }
        }
    }

    func testEveryMenuEntryResolves() {
        // The Help menu is generated from this list; a lookup by id must always work.
        for topic in HelpContent.topics {
            XCTAssertNotNil(HelpContent.topic(id: topic.id), "\(topic.id) does not resolve")
        }
        XCTAssertNil(HelpContent.topic(id: "no-such-topic"))
    }

    func testSearchTextCoversContent() {
        for topic in HelpContent.topics {
            XCTAssertTrue(topic.searchText.contains(topic.title))
            XCTAssertTrue(topic.searchText.contains(topic.summary))
        }
        let channels = HelpContent.topic(id: "channels")!
        XCTAssertTrue(channels.searchText.lowercased().contains("quietest"),
                      "searching for 'quietest' should find the channel topic")
    }

    func testSlugMatchesGitHubAnchors() {
        XCTAssertEqual(HelpContent.slug("Getting started"), "getting-started")
        XCTAssertEqual(HelpContent.slug("Inspector and signal history"), "inspector-and-signal-history")
        XCTAssertEqual(HelpContent.slug("Keyboard shortcuts"), "keyboard-shortcuts")
    }

    func testMarkdownContainsEveryTopicAndNoStrayInterpolation() {
        let markdown = HelpContent.markdown()
        XCTAssertTrue(markdown.hasPrefix("# Wifi AirScan Help"))
        for topic in HelpContent.topics {
            XCTAssertTrue(markdown.contains("## \(topic.title)"), "\(topic.id) missing from markdown")
            XCTAssertTrue(markdown.contains("(#\(HelpContent.slug(topic.title)))"),
                          "\(topic.id) has no table-of-contents anchor")
            for section in topic.sections {
                XCTAssertTrue(markdown.contains("### \(section.heading)"),
                              "\(topic.id)/\(section.heading) missing from markdown")
            }
        }
        XCTAssertFalse(markdown.contains("\\("), "unexpanded interpolation leaked into the markdown")
        XCTAssertFalse(markdown.contains("{"), "template braces leaked into the markdown")
        XCTAssertFalse(markdown.contains("\n\n\n"), "markdown should not contain blank-line runs")
        XCTAssertTrue(markdown.hasSuffix("\n"))
        XCTAssertFalse(markdown.hasSuffix("\n\n"), "markdown should end with exactly one newline")
    }

    func testCommittedDocsMatchTheApp() throws {
        // docs/help.md is generated; if it drifts, the repository and the Help
        // window would tell users different things.
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let file = root.appendingPathComponent("docs/help.md")
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw XCTSkip("docs/help.md not generated in this checkout")
        }
        let onDisk = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(onDisk, HelpContent.markdown(),
                       "docs/help.md is stale — run: swift run AirScan --help-markdown docs/help.md")
    }
}
