import Foundation

/// Help content for the app and the repository docs, in one place.
///
/// The same values render the in-app Help window and generate `docs/help.md`, so
/// the documentation cannot drift away from what the app says.
public struct HelpTopic: Identifiable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let symbol: String
    public let summary: String
    public let sections: [HelpSection]

    public init(id: String, title: String, symbol: String, summary: String, sections: [HelpSection]) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.summary = summary
        self.sections = sections
    }

    /// Flat text used by the search field and by tests.
    public var searchText: String {
        ([title, summary] + sections.flatMap { [$0.heading] + $0.paragraphs }).joined(separator: "\n")
    }
}

public struct HelpSection: Sendable, Hashable {
    public let heading: String
    public let paragraphs: [String]

    public init(heading: String, paragraphs: [String]) {
        self.heading = heading
        self.paragraphs = paragraphs
    }
}

public enum HelpContent {
    public static let intro = """
    AirScan lists every Wi-Fi access point your Mac can hear, with the radio detail \
    macOS itself never shows you: signal strength, noise, channel width, band, \
    security and vendor. Everything is read locally and the app has no account. \
    Its only network traffic is the speed test, which runs when you ask for it.
    """

    public static let topics: [HelpTopic] = [gettingStarted, networkList, filtering,
                                             channels, speedTest, inspector, exporting,
                                             shortcuts, permissions, troubleshooting]

    public static func topic(id: String) -> HelpTopic? {
        topics.first { $0.id == id }
    }

    // MARK: - Topics

    static let gettingStarted = HelpTopic(
        id: "getting-started",
        title: "Getting started",
        symbol: "sparkles",
        summary: "From launch to your first useful reading, in about ten seconds.",
        sections: [
            HelpSection(heading: "The first scan", paragraphs: [
                "Launch AirScan and it scans immediately; a full sweep takes a few seconds and the list fills as results arrive. The status line at the bottom shows how many access points were found and how long the scan took.",
                "Scans repeat automatically at the interval you pick next to the status line. Command-R forces one at any moment, which is what you want while walking through a building."
            ]),
            HelpSection(heading: "What you are looking at", paragraphs: [
                "One row per access point, strongest signal first. The coloured bar is signal strength, the badge is the band, and the small text under the name is the vendor derived from the BSSID.",
                "The sidebar narrows the list to a band or switches to the channel view. The inspector on the right shows everything known about the selected access point."
            ]),
            HelpSection(heading: "If the list is empty", paragraphs: [
                "Either Wi-Fi is off, no interface is available, or macOS refused the scan. Open the Wi-Fi menu and check that you are connected, then press Command-R. See Troubleshooting for the rest."
            ])
        ])

    static let networkList = HelpTopic(
        id: "network-list",
        title: "Reading the network list",
        symbol: "list.bullet",
        summary: "What each column means and which numbers actually matter.",
        sections: [
            HelpSection(heading: "Signal and quality", paragraphs: [
                "RSSI is the received signal in dBm. Above -50 is excellent, -60 good, -70 usable, below -80 marginal. Quality is that value mapped to a percentage, and the colour of the bar follows the same scale.",
                "SNR is signal minus noise. Under 20 dB the link is fragile no matter how strong the signal looks; the inspector shows the noise floor for the selected network."
            ]),
            HelpSection(heading: "Channel, width and frequency", paragraphs: [
                "The channel is what the access point advertises; the width (20, 40, 80 or 160 MHz) is how much spectrum it occupies around it. A 160 MHz access point on channel 37 spans 36 to 48, which is why neighbouring networks appear to collide with it.",
                "Frequency is shown in MHz in the inspector, because channel numbers repeat across bands and only the frequency is unambiguous."
            ]),
            HelpSection(heading: "Security and generation", paragraphs: [
                "Security distinguishes open, WEP, WPA/WPA2, WPA2, WPA3 and the transition modes. PHY is the generation: 802.11n, ac, ax or be. A Wi-Fi 6E or 7 access point only helps you if the channel it sits on is clear.",
                "Hidden access points have no broadcast name. They are excluded by default; the Hidden chip above the list reveals them, and they keep their BSSID and full radio detail."
            ]),
            HelpSection(heading: "Sorting", paragraphs: [
                "Sort by signal, name, channel or band from the menu above the list. The connected access point is pinned with a badge and stays visible in the inspector regardless of the sort."
            ])
        ])

    static let filtering = HelpTopic(
        id: "filtering",
        title: "Filtering and searching",
        symbol: "line.3.horizontal.decrease",
        summary: "Narrow a crowded 2.4 GHz neighbourhood down to what you care about.",
        sections: [
            HelpSection(heading: "Name search", paragraphs: [
                "Command-F focuses the search field. It matches the network name and the vendor, so \"fritz\" finds every AVM access point in range."
            ]),
            HelpSection(heading: "Band chips and the frequency window", paragraphs: [
                "The 2.4, 5 and 6 chips combine: select two and you see both bands. The frequency window takes a range in MHz (for example 5150 to 5250) and keeps every access point whose occupied block overlaps it, which is the accurate way to ask \"who is competing with my channel 36 80 MHz link\".",
                "Band chips and the frequency window can be combined as well: the chips choose the bands, the window tightens the spectrum inside them."
            ]),
            HelpSection(heading: "Signal, security and hidden networks", paragraphs: [
                "The minimum-signal control drops everything weaker than the threshold, which is useful when a survey turns up a hundred distant access points. The security filter groups open, WPA2, WPA3 and transition modes.",
                "Hidden networks are hidden by default so the list matches what the Wi-Fi menu shows. The chip displays how many there are and reveals them in one click."
            ]),
            HelpSection(heading: "Starting over", paragraphs: [
                "Reset in the filter panel clears every condition at once. The status line tells you how many access points are hidden by the current filter, so a suddenly short list is never a mystery."
            ])
        ])

    static let channels = HelpTopic(
        id: "channels",
        title: "The channel view",
        symbol: "chart.bar.xaxis",
        summary: "Which channels are busy, which are free, and where your link sits.",
        sections: [
            HelpSection(heading: "Occupancy", paragraphs: [
                "Each column is a channel, its height is how many access points occupy it, and the colour indicates how much airtime they take together. Wide channels are drawn across the whole block they occupy, so an 80 MHz network shows up as load spread over four 20 MHz columns.",
                "Switch bands with the tabs at the top. 2.4 GHz has three non-overlapping channels (1, 6, 11); 5 GHz and 6 GHz have many, and 6 GHz has no legacy interference at all."
            ]),
            HelpSection(heading: "Quietest channel", paragraphs: [
                "The recommendation line names the channel with the least load in the band you are looking at. It is a starting point for a router setting, not a promise: a channel can be quiet now and busy in ten minutes."
            ]),
            HelpSection(heading: "Regulatory domain", paragraphs: [
                "Available channels follow the country the Mac reports. That is why a scan in Germany shows channel 37 at 160 MHz while a Mac set to another region may not offer it at all."
            ])
        ])

    static let speedTest = HelpTopic(
        id: "speed-test",
        title: "Speed test",
        symbol: "bolt.horizontal",
        summary: "Measure download, upload, latency and bufferbloat against a public server.",
        sections: [
            HelpSection(heading: "What it measures", paragraphs: [
                "Speed test in the sidebar (Shift-Command-T) opens several connections in parallel per direction — six downloads and three uploads by default — because a single TCP stream rarely fills a modern line. Each direction runs for 5, 10 or 20 seconds, chosen in Options.",
                "Latency is the median of five small probes before the load starts. While a direction runs, a separate probe keeps measuring, and the Under load card shows what the round trip becomes when the line is saturated. The difference is bufferbloat, the lag calls and games feel.",
                "The tachometer follows an exponentially smoothed rate, the amber tick marks the peak, and the chart keeps the last 600 readings with the upload phase in violet."
            ]),
            HelpSection(heading: "Options", paragraphs: [
                "Duration sets how long each direction runs. Parallel streams trades politeness for accuracy: one stream can be capped per connection while four or six saturate the line. Direction limits the test to Download or Upload.",
                "The server menu lists Cloudflare's anycast edge, M-Lab's NDT7 service, two fixed LibreSpeed servers, or your own HTTPS LibreSpeed endpoint: paste its base URL into the field and choose Use custom server.",
                "Choosing M-Lab fetches the nearest servers from locate.measurementlab.net and lists them under the M-Lab entries — pick a city to pin that server, or leave the plain M-Lab entry selected to always take the nearest one. NDT7 is single-connection by design.",
                "With M-Lab, latency under load comes from the server's own TCP measurements (TCPInfo RTT) rather than a second probe connection, so the Under load figure appears even though no extra request runs."
            ]),
            HelpSection(heading: "What leaves your Mac", paragraphs: [
                "Only the test traffic itself. There is no account, no identifier and no upload of the result: the last measurement stays in memory and disappears when the app quits. M-Lab is the exception: it publishes test results and the client IP address, see measurementlab.net/aup.",
                "The server sees your IP address and the amount of data, exactly as it would for any web request. Nothing else is sent, and no other part of AirScan opens a network connection."
            ]),
            HelpSection(heading: "Reading the numbers", paragraphs: [
                "A Wi-Fi link reported at 1200 Mbps that measures 300 Mbps is behaving normally — the radio rate is the ceiling, not the throughput. Stability is one minus the coefficient of variation of the readings: 94 % means a steady line, 60 % a bursty one.",
                "Low download with normal upload points at congestion on the far side; low figures in both directions with a good signal points at the access point or the uplink behind it. If one server is far slower than another, the route is the problem, not your line."
            ])
        ])

    static let inspector = HelpTopic(
        id: "inspector",
        title: "Inspector and signal history",
        symbol: "sidebar.right",
        summary: "Everything known about one access point, and how it behaves over time.",
        sections: [
            HelpSection(heading: "The details", paragraphs: [
                "Select a row to see BSSID, vendor, channel, frequency, width, security, PHY, beacon interval, country code and the noise floor, together with the derived SNR and quality.",
                "Command-I hides the inspector when you want the full width for the list."
            ]),
            HelpSection(heading: "Signal history", paragraphs: [
                "History builds as you rescan: each scan adds a sample for the same BSSID, and the sparkline shows whether an access point is steady or drifting. First seen and last seen answer the question \"is this mine or a neighbour's that just appeared\".",
                "History is kept in your Application Support folder, never sent anywhere. It survives relaunches so a dead spot you noticed yesterday is still visible today."
            ])
        ])

    static let exporting = HelpTopic(
        id: "exporting",
        title: "Exporting",
        symbol: "square.and.arrow.up",
        summary: "Take the scan into a spreadsheet, a ticket or a report.",
        sections: [
            HelpSection(heading: "CSV", paragraphs: [
                "Command-E writes the current view, filters included, as CSV with one row per access point: name, BSSID, vendor, signal, quality, noise, SNR, band, channel, frequency, width, security, PHY, hidden flag, country, first seen and last seen.",
                "The file is written where you choose and is plain UTF-8 with CRLF line endings, so both Excel and Numbers open it without argument."
            ]),
            HelpSection(heading: "Copying", paragraphs: [
                "Shift-Command-C copies the visible table as tab-separated text, which pastes straight into a mail, a chat or a ticket without producing a file first."
            ])
        ])

    static let shortcuts = HelpTopic(
        id: "shortcuts",
        title: "Keyboard shortcuts",
        symbol: "keyboard",
        summary: "The whole app is reachable from the keyboard.",
        sections: [
            HelpSection(heading: "Everyday", paragraphs: [
                "Command-R — rescan now",
                "Command-F — focus the search field",
                "Command-E — export the current view as CSV",
                "Command-I — show or hide the inspector",
                "Shift-Command-K — show or hide the channel panel",
                "Shift-Command-C — copy the visible table",
                "Shift-Command-T — open the speed test",
                "Command-? — open this help"
            ]),
            HelpSection(heading: "Windows", paragraphs: [
                "Shift-Command-A — About AirScan, including the version and the exact build",
                "Command-W — close the window, Command-Q — quit"
            ])
        ])

    static let permissions = HelpTopic(
        id: "permissions",
        title: "Permissions and privacy",
        symbol: "lock.shield",
        summary: "Why Location is requested, and what the app does with your data.",
        sections: [
            HelpSection(heading: "Why Location access", paragraphs: [
                "macOS returns blank network names to any app without Location authorization. It is a CoreLocation privacy rule, not something AirScan can work around. Once granted, the list shows SSIDs; without it, rows keep the BSSID, signal, channel and every other radio value, and the names stay empty.",
                "AirScan never reads coordinates. The permission exists only to unlock the names macOS already collected."
            ]),
            HelpSection(heading: "What is stored", paragraphs: [
                "Signal history, your filter settings and the window layout, in your own Application Support folder. Nothing else. No analytics, no crash reporting, no advertising, no third-party SDK — the speed test you start yourself is the only outbound connection the app makes.",
                "The app is sandboxed. It reads scan results macOS hands to any application; it cannot join, configure or disturb a network."
            ]),
            HelpSection(heading: "Revoking access", paragraphs: [
                "Turn the permission off in System Settings → Privacy & Security → Location Services and the names disappear again. Everything else keeps working."
            ])
        ])

    static let troubleshooting = HelpTopic(
        id: "troubleshooting",
        title: "Troubleshooting",
        symbol: "stethoscope",
        summary: "The five situations that account for almost every support question.",
        sections: [
            HelpSection(heading: "The list stays empty", paragraphs: [
                "Check that Wi-Fi is on and that the Mac is not on Ethernet only. If the app reports that Wi-Fi is powered off or no interface exists, the message names which of the two it is. Press Command-R after fixing it."
            ]),
            HelpSection(heading: "Names are blank or show a dash", paragraphs: [
                "Location access was declined or was never granted. Use the banner above the list to request it again, or open System Settings → Privacy & Security → Location Services and enable AirScan. macOS only hands out names after a relaunch in some cases."
            ]),
            HelpSection(heading: "6 GHz networks do not appear", paragraphs: [
                "6 GHz needs a Wi-Fi 6E or 7 radio and the region's approval for it. Older Macs simply cannot hear that band, and the 6 GHz tab will be empty rather than missing."
            ]),
            HelpSection(heading: "The scan is slow, or shows fewer networks than expected", paragraphs: [
                "macOS throttles repeated scans. AirScan spaces them out and the status line reports the duration; a scan that took two seconds is normal on a busy 6 GHz band. Networks that are off-channel or very far away may be missed on a single sweep — rescan a couple of times."
            ]),
            HelpSection(heading: "Reporting a problem", paragraphs: [
                "About AirScan has a Copy diagnostics button: version, build, macOS version, interface and a summary of the last scan. Paste that into an issue at github.com/zopyx/wifiscan/issues and the report answers most of the first questions."
            ])
        ])

    // MARK: - Markdown

    /// Renders the same content as `docs/help.md`.
    public static func markdown(title: String = "Wifi AirScan Help") -> String {
        var out = "# \(title)\n\n\(intro)\n\n"
        out += "Topics: " + topics.map { "[\($0.title)](#\(slug($0.title)))" }.joined(separator: " · ") + "\n\n"
        for topic in topics {
            out += "## \(topic.title)\n\n_\(asParagraph(topic.summary))_\n\n"
            for section in topic.sections {
                out += "### \(section.heading)\n\n"
                for paragraph in section.paragraphs {
                    out += asParagraph(paragraph) + "\n\n"
                }
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// Short "Command-R — rescan" lines become list items.
    private static func asParagraph(_ text: String) -> String {
        (text.contains(" — ") && text.count < 90) ? "- " + text : text
    }

    /// GitHub's heading anchor: lowercase, punctuation dropped, spaces to hyphens.
    static func slug(_ title: String) -> String {
        var out = ""
        for character in title.lowercased() {
            if character.isLetter || character.isNumber { out.append(character) }
            else if character == " " || character == "-" { out.append("-") }
        }
        return out
    }
}
