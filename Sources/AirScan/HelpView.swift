import SwiftUI
import AirScanCore

/// Which help topic the Help window is showing. Menu items set `topicID` and open
/// the window, so Help → "Channel View" lands directly on that page.
@Observable
final class HelpRouter {
    var topicID: String = HelpContent.topics.first?.id ?? "getting-started"
    var query: String = ""

    func open(_ id: String) {
        topicID = id
        query = ""
    }
}

struct HelpView: View {
    @Environment(\.textScale) private var textScale
    var router: HelpRouter
    @Environment(\.snapshotMode) private var snapshot

    /// ImageRenderer does not rasterise ScrollView content, so the snapshot pass
    /// renders the same stack un-scrolled — exactly how the window looks at rest.
    @ViewBuilder
    private func scrolled<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if snapshot {
            content()
        } else {
            ScrollView { content() }
        }
    }

    /// The help content in the interface language. Structure and ids come from
    /// HelpContent; every visible string passes through `t(_:)`.
    private var topics: [HelpTopic] { HelpContent.topics.map(Self.localized) }

    private static func localized(_ topic: HelpTopic) -> HelpTopic {
        HelpTopic(id: topic.id,
                  title: t(topic.title),
                  symbol: topic.symbol,
                  summary: t(topic.summary),
                  sections: topic.sections.map { section in
                      HelpSection(heading: t(section.heading),
                                  paragraphs: section.paragraphs.map { t($0) })
                  })
    }

    private var matches: [HelpTopic] {
        let needle = router.query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return topics }
        return topics.filter { $0.searchText.lowercased().contains(needle) }
    }

    private var current: HelpTopic? {
        HelpContent.topic(id: router.topicID).map(Self.localized) ?? matches.first ?? topics.first
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Palette.hairline).frame(height: 1)
            HStack(alignment: .top, spacing: 0) {
                sidebar
                Rectangle().fill(Palette.hairline).frame(width: 1)
                content
            }
            .frame(maxHeight: .infinity, alignment: .top)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            footer
        }
        .background(AppBackground())
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "book.closed")
                .scalableFont(13, .semibold)
                .foregroundStyle(Palette.cyan)

            Text(t("Wifi AirScan Help"))
                .scalableFont(14, .bold, design: .rounded)
                .foregroundStyle(Palette.text)

            Spacer(minLength: 12)

            SearchField(text: Binding(get: { router.query },
                                      set: { router.query = $0 }),
                        width: 220,
                        placeholder: t("Search help…"))
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 46 * max(1, textScale))
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        scrolled {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(matches) { topic in
                    topicRow(topic)
                }
                if matches.isEmpty {
                    Text("No topic matches “\(router.query)”.")
                        .scalableFont(11)
                        .foregroundStyle(Palette.textTertiary)
                        .padding(.horizontal, 10)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
        }
        .frame(width: 246 * max(1, textScale))
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.inkDeep.opacity(0.55))
    }

    private func topicRow(_ topic: HelpTopic) -> some View {
        let selected = topic.id == current?.id
        return Button {
            router.topicID = topic.id
        } label: {
            HStack(spacing: 8) {
                Image(systemName: topic.symbol)
                    .scalableFont(11, .semibold)
                    .foregroundStyle(selected ? Palette.cyan : Palette.textTertiary)
                    .frame(width: 16)
                Text(topic.title)
                    .scalableFont(12, selected ? .semibold : .medium)
                    .foregroundStyle(selected ? Palette.text : Palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: Metrics.cornerSmall, style: .continuous)
                    .fill(selected ? Palette.surfaceStrong : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Content

    private var content: some View {
        scrolled {
            VStack(alignment: .leading, spacing: 0) {
                if let topic = current {
                    Text(topic.title)
                        .scalableFont(21, .bold, design: .rounded)
                        .foregroundStyle(Palette.text)

                    Text(topic.summary)
                        .scalableFont(12.5, .medium)
                        .foregroundStyle(Palette.textSecondary)
                        .padding(.top, 5)
                        .fixedSize(horizontal: false, vertical: true)

                    ForEach(Array(topic.sections.enumerated()), id: \.offset) { _, section in
                        sectionView(section)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
        }
    }

    private func sectionView(_ section: HelpSection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(Palette.cyan.opacity(0.55))
                    .frame(width: 2, height: 11)
                    .clipShape(Capsule())
                Text(section.heading.uppercased())
                    .scalableFont(9.5, .semibold, design: .monospaced)
                    .kerning(0.6)
                    .foregroundStyle(Palette.textTertiary)
            }
            .padding(.top, 18)

            ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                paragraphView(paragraph)
            }
        }
    }

    private func paragraphView(_ paragraph: String) -> some View {
        let isShortcut = paragraph.contains(" — ") && paragraph.count < 90
        return HStack(alignment: .top, spacing: 8) {
            if isShortcut {
                Circle()
                    .fill(Palette.cyan.opacity(0.5))
                    .frame(width: 3.5, height: 3.5)
                    .padding(.top, 7)
            }
            Text(paragraph)
                .scalableFont(isShortcut ? 12 : 12.5, isShortcut ? .medium : .regular)
                .foregroundStyle(isShortcut ? Palette.text : Palette.textSecondary)
                .lineSpacing(2.6)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, isShortcut ? 2 : 0)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Text("Wifi AirScan \(AppInfo.version) (\(AppInfo.build))")
                .scalableFont(9.5, .regular, design: .monospaced)
                .foregroundStyle(Palette.textTertiary)

            Spacer(minLength: 8)

            link("andreas-jung.com", "https://andreas-jung.com")
            dot
            link("github.com/zopyx/wifiscan", "https://github.com/zopyx/wifiscan")
            dot
            link(t("Report a problem"), "https://github.com/zopyx/wifiscan/issues")
        }
        .padding(.horizontal, 16)
        .frame(height: 34)
        .background(Palette.inkDeep.opacity(0.45))
    }

    private var dot: some View {
        Text("·")
            .scalableFont(9.5, .regular, design: .monospaced)
            .foregroundStyle(Palette.textTertiary.opacity(0.6))
    }

    private func link(_ title: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            Text(title)
                .scalableFont(9.5, .medium, design: .monospaced)
                .foregroundStyle(Palette.cyan.opacity(0.9))
        }
        .buttonStyle(.plain)
        .help(url)
    }
}
