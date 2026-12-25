# Wifi AirScan Help

AirScan lists every Wi-Fi access point your Mac can hear, with the radio detail macOS itself never shows you: signal strength, noise, channel width, band, security and vendor. Everything is read locally and the app has no account. Its only network traffic is the speed test, which runs when you ask for it.

Topics: [Getting started](#getting-started) · [Reading the network list](#reading-the-network-list) · [Filtering and searching](#filtering-and-searching) · [The channel view](#the-channel-view) · [Speed test](#speed-test) · [Inspector and signal history](#inspector-and-signal-history) · [Exporting](#exporting) · [Keyboard shortcuts](#keyboard-shortcuts) · [Permissions and privacy](#permissions-and-privacy) · [Troubleshooting](#troubleshooting)

## Getting started

_From launch to your first useful reading, in about ten seconds._

### The first scan

Launch AirScan and it scans immediately; a full sweep takes a few seconds and the list fills as results arrive. The status line at the bottom shows how many access points were found and how long the scan took.

Scans repeat automatically at the interval you pick next to the status line. Command-R forces one at any moment, which is what you want while walking through a building.

### What you are looking at

One row per access point, strongest signal first. The coloured bar is signal strength, the badge is the band, and the small text under the name is the vendor derived from the BSSID.

The sidebar narrows the list to a band or switches to the channel view. The inspector on the right shows everything known about the selected access point.

### If the list is empty

Either Wi-Fi is off, no interface is available, or macOS refused the scan. Open the Wi-Fi menu and check that you are connected, then press Command-R. See Troubleshooting for the rest.

## Reading the network list

_What each column means and which numbers actually matter._

### Signal and quality

RSSI is the received signal in dBm. Above -50 is excellent, -60 good, -70 usable, below -80 marginal. Quality is that value mapped to a percentage, and the colour of the bar follows the same scale.

SNR is signal minus noise. Under 20 dB the link is fragile no matter how strong the signal looks; the inspector shows the noise floor for the selected network.

### Channel, width and frequency

The channel is what the access point advertises; the width (20, 40, 80 or 160 MHz) is how much spectrum it occupies around it. A 160 MHz access point on channel 37 spans 36 to 48, which is why neighbouring networks appear to collide with it.

Frequency is shown in MHz in the inspector, because channel numbers repeat across bands and only the frequency is unambiguous.

### Security and generation

Security distinguishes open, WEP, WPA/WPA2, WPA2, WPA3 and the transition modes. PHY is the generation: 802.11n, ac, ax or be. A Wi-Fi 6E or 7 access point only helps you if the channel it sits on is clear.

Hidden access points have no broadcast name. They are excluded by default; the Hidden chip above the list reveals them, and they keep their BSSID and full radio detail.

### Sorting

Sort by signal, name, channel or band from the menu above the list. The connected access point is pinned with a badge and stays visible in the inspector regardless of the sort.

## Filtering and searching

_Narrow a crowded 2.4 GHz neighbourhood down to what you care about._

### Name search

Command-F focuses the search field. It matches the network name and the vendor, so "fritz" finds every AVM access point in range.

### Band chips and the frequency window

The 2.4, 5 and 6 chips combine: select two and you see both bands. The frequency window takes a range in MHz (for example 5150 to 5250) and keeps every access point whose occupied block overlaps it, which is the accurate way to ask "who is competing with my channel 36 80 MHz link".

Band chips and the frequency window can be combined as well: the chips choose the bands, the window tightens the spectrum inside them.

### Signal, security and hidden networks

The minimum-signal control drops everything weaker than the threshold, which is useful when a survey turns up a hundred distant access points. The security filter groups open, WPA2, WPA3 and transition modes.

Hidden networks are hidden by default so the list matches what the Wi-Fi menu shows. The chip displays how many there are and reveals them in one click.

### Starting over

Reset in the filter panel clears every condition at once. The status line tells you how many access points are hidden by the current filter, so a suddenly short list is never a mystery.

## The channel view

_Which channels are busy, which are free, and where your link sits._

### Occupancy

Each column is a channel, its height is how many access points occupy it, and the colour indicates how much airtime they take together. Wide channels are drawn across the whole block they occupy, so an 80 MHz network shows up as load spread over four 20 MHz columns.

Switch bands with the tabs at the top. 2.4 GHz has three non-overlapping channels (1, 6, 11); 5 GHz and 6 GHz have many, and 6 GHz has no legacy interference at all.

### Quietest channel

The recommendation line names the channel with the least load in the band you are looking at. It is a starting point for a router setting, not a promise: a channel can be quiet now and busy in ten minutes.

### Regulatory domain

Available channels follow the country the Mac reports. That is why a scan in Germany shows channel 37 at 160 MHz while a Mac set to another region may not offer it at all.

## Speed test

_Measure download, upload, latency and bufferbloat against a public server._

### What it measures

Speed test in the sidebar (Shift-Command-T) opens several connections in parallel per direction — six downloads and three uploads by default — because a single TCP stream rarely fills a modern line. Each direction runs for 5, 10 or 20 seconds, chosen in Options.

Latency is the median of five small probes before the load starts. While a direction runs, a separate probe keeps measuring, and the Under load card shows what the round trip becomes when the line is saturated. The difference is bufferbloat, the lag calls and games feel.

The tachometer follows an exponentially smoothed rate, the amber tick marks the peak, and the chart keeps the last 600 readings with the upload phase in violet.

### Options

Duration sets how long each direction runs. Parallel streams trades politeness for accuracy: one stream can be capped per connection while four or six saturate the line. Direction limits the test to Download or Upload.

The server menu lists Cloudflare's anycast edge, M-Lab's NDT7 service, two fixed LibreSpeed servers, or your own HTTPS LibreSpeed endpoint: paste its base URL into the field and choose Use custom server.

Choosing M-Lab fetches the nearest servers from locate.measurementlab.net and lists them under the M-Lab entries — pick a city to pin that server, or leave the plain M-Lab entry selected to always take the nearest one. NDT7 is single-connection by design.

With M-Lab, latency under load comes from the server's own TCP measurements (TCPInfo RTT) rather than a second probe connection, so the Under load figure appears even though no extra request runs.

### What leaves your Mac

Only the test traffic itself. There is no account, no identifier and no upload of the result: the last measurement stays in memory and disappears when the app quits. M-Lab is the exception: it publishes test results and the client IP address, see measurementlab.net/aup.

The server sees your IP address and the amount of data, exactly as it would for any web request. Nothing else is sent, and no other part of AirScan opens a network connection.

### Reading the numbers

A Wi-Fi link reported at 1200 Mbps that measures 300 Mbps is behaving normally — the radio rate is the ceiling, not the throughput. Stability is one minus the coefficient of variation of the readings: 94 % means a steady line, 60 % a bursty one.

Low download with normal upload points at congestion on the far side; low figures in both directions with a good signal points at the access point or the uplink behind it. If one server is far slower than another, the route is the problem, not your line.

## Inspector and signal history

_Everything known about one access point, and how it behaves over time._

### The details

Select a row to see BSSID, vendor, channel, frequency, width, security, PHY, beacon interval, country code and the noise floor, together with the derived SNR and quality.

Command-I hides the inspector when you want the full width for the list.

### Signal history

History builds as you rescan: each scan adds a sample for the same BSSID, and the sparkline shows whether an access point is steady or drifting. First seen and last seen answer the question "is this mine or a neighbour's that just appeared".

History is kept in your Application Support folder, never sent anywhere. It survives relaunches so a dead spot you noticed yesterday is still visible today.

## Exporting

_Take the scan into a spreadsheet, a ticket or a report._

### CSV

Command-E writes the current view, filters included, as CSV with one row per access point: name, BSSID, vendor, signal, quality, noise, SNR, band, channel, frequency, width, security, PHY, hidden flag, country, first seen and last seen.

The file is written where you choose and is plain UTF-8 with CRLF line endings, so both Excel and Numbers open it without argument.

### Copying

Shift-Command-C copies the visible table as tab-separated text, which pastes straight into a mail, a chat or a ticket without producing a file first.

## Keyboard shortcuts

_The whole app is reachable from the keyboard._

### Everyday

- Command-R — rescan now

- Command-F — focus the search field

- Command-E — export the current view as CSV

- Command-I — show or hide the inspector

- Shift-Command-K — show or hide the channel panel

- Shift-Command-C — copy the visible table

- Shift-Command-T — open the speed test

- Command-? — open this help

### Windows

- Shift-Command-A — About AirScan, including the version and the exact build

- Command-W — close the window, Command-Q — quit

## Permissions and privacy

_Why Location is requested, and what the app does with your data._

### Why Location access

macOS returns blank network names to any app without Location authorization. It is a CoreLocation privacy rule, not something AirScan can work around. Once granted, the list shows SSIDs; without it, rows keep the BSSID, signal, channel and every other radio value, and the names stay empty.

AirScan never reads coordinates. The permission exists only to unlock the names macOS already collected.

### What is stored

Signal history, your filter settings and the window layout, in your own Application Support folder. Nothing else. No analytics, no crash reporting, no advertising, no third-party SDK — the speed test you start yourself is the only outbound connection the app makes.

The app is sandboxed. It reads scan results macOS hands to any application; it cannot join, configure or disturb a network.

### Revoking access

Turn the permission off in System Settings → Privacy & Security → Location Services and the names disappear again. Everything else keeps working.

## Troubleshooting

_The five situations that account for almost every support question._

### The list stays empty

Check that Wi-Fi is on and that the Mac is not on Ethernet only. If the app reports that Wi-Fi is powered off or no interface exists, the message names which of the two it is. Press Command-R after fixing it.

### Names are blank or show a dash

Location access was declined or was never granted. Use the banner above the list to request it again, or open System Settings → Privacy & Security → Location Services and enable AirScan. macOS only hands out names after a relaunch in some cases.

### 6 GHz networks do not appear

6 GHz needs a Wi-Fi 6E or 7 radio and the region's approval for it. Older Macs simply cannot hear that band, and the 6 GHz tab will be empty rather than missing.

### The scan is slow, or shows fewer networks than expected

macOS throttles repeated scans. AirScan spaces them out and the status line reports the duration; a scan that took two seconds is normal on a busy 6 GHz band. Networks that are off-channel or very far away may be missed on a single sweep — rescan a couple of times.

### Reporting a problem

About AirScan has a Copy diagnostics button: version, build, macOS version, interface and a summary of the last scan. Paste that into an issue at github.com/zopyx/wifiscan/issues and the report answers most of the first questions.
