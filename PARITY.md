# Feature parity

What the user asked for was "a Wi-Fi scan app like WiFi Scan Lite, Swift, nice and
shiny UI, clear app icon, clear About dialog, filter by Wi-Fi net name, filter by
frequency, etc." — a clean-room build of that idea for macOS.

This matrix quotes the **published feature lists** of the comparable Mac scanners
that I read while designing it (WiFi Explorer, AccessAgility WiFi Scanner,
iAnalyzeWiFi) and marks what AirScan actually does today. Nothing here was taken
from their code, assets or copy, and no formal comparison against the vendors'
current releases was performed — the quotes are from public store pages and user
guides, paraphrased.

| Capability (as marketed by the commercial apps) | AirScan | How it is done |
| --- | --- | --- |
| "Simple, fast wireless network discovery of 802.11 a/b/g/n/ac access points" | Implemented | `CoreWiFiScanner` → `CWInterface.scanForNetworks(withSSID: nil, includeHidden: true)`; includes ax/be. |
| "Display detailed wireless network parameters: SSID, RSSI, MAC (BSSID), signal quality, channel, maximum data rate, encryption" | Implemented | Row table + inspector. Data rate is shown for the *joined* network only — CoreWLAN does not publish a per-AP max rate. |
| "Support for all channel bandwidths (20, 40, 80, 160 MHz)" | Implemented | `widthMHz` from `CWChannel.channelWidth`; 320 MHz is not reported by CoreWLAN on this hardware. |
| "Full support for 2.4 and 5 GHz" + 6 GHz / 6E | Implemented | `WiFiBand` covers 2.4/5/6 GHz; 6 GHz needs 6E-capable hardware and shows up as channel 1…233 with 160 MHz blocks. |
| "Filter list by SSID/network name, channel, channel band, signal strength" | Implemented | `ScanFilter`: name (also vendor/BSSID), band set, channel (number, `5GHz`, `6e`, MHz), security group, signal floor. |
| "Filter by frequency" | Implemented | Band chips, an explicit **MHz window** (`from` / `to`, so `5170…5330` works) plus one-tap band presets, and a channel field that accepts channel numbers, a band name or a raw frequency in MHz. A network matches when its channel block (centre ± width/2) overlaps the window. |
| Hidden networks in the scan | Implemented, differently | Access points without an SSID are **excluded by default** (they are noise for most users); a `Hidden N` chip in the filter bar and a "Show hidden" switch re-enable them, and they are then numbered (`hidden #2`) because several APs can share that state. |
| "Graphs that show nearby networks and how their channels overlap" | Implemented | `ChannelChart` (`Canvas`): x = frequency, bar width = channel width, height = RSSI, per-channel congestion strip. |
| "Channel recommendation for the best channel plan" | Implemented | `ChannelAnalysis.recommendation`: weighted interference per channel, restricted to 1/6/11 on 2.4 GHz. |
| "Rate signal quality based on the signal-to-noise ratio (SNR)" | Implemented | SNR in the inspector when the AP reports noise; quality % uses RSSI. |
| "Display changes in signal level over time in graphical form" | Implemented | Per-network rolling history (180 samples) persisted to Application Support, sparkline in the inspector, min/max/average. |
| "Export results to CSV" | Implemented | `⌘E`, RFC 4180 quoting, exports exactly the filtered/sorted rows. |
| "Vendor name based on MAC prefix (OUI)" | Partially | Built-in OUI table (~120 prefixes). The full IEEE registry (~35k entries) is not shipped; unknown prefixes show "Unknown vendor". |
| "Custom labels / notes per access point" | Not implemented | Deliberate scope cut for v1.0. |
| "Save scan results for later review" | Partially | Signal history persists; full scan archives do not. |
| "Choose which columns to display" | Not implemented | Column set is fixed; sorting is available on every column. |
| "Connect to detected networks using join button" | Not implemented | Use the menu bar; joining is Apple's job and needs credentials. |
| "Who's on my network" IP scanner, speed test, AP names, channel utilisation, 802.11r/PMF details, information elements | Not implemented | Out of scope: these need different APIs (or root), and were not part of the request. |

## Explicitly requested on top of that

| Item | State |
| --- | --- |
| Shiny, deliberate UI (dark glass, gradients, custom spacing) | Done — see `docs/screenshots/`. |
| Clear app icon | Done — `scripts/make-icon.swift` generates the ten iconset slots and `Artwork/AirScan.icns`. |
| Clear About dialog | Done — version/build, platform and interface facts, privacy statement, non-affiliation line, copy-diagnostics. |
| Filter by Wi-Fi network name | Done, with live result count and an active-filter summary. |

## Known limits (by platform, not by choice)

- **SSID/BSSID require Location authorisation.** macOS redacts them otherwise;
  the app keeps scanning and says so instead of pretending the fields are empty.
- **Ad-hoc code signature.** No Developer ID certificate is available here, so
  the bundle is not notarised and Gatekeeper will warn on another Mac
  (right-click → Open). Location permission may need re-approval after a rebuild.
- **No per-AP maximum data rate** — not exposed by CoreWLAN for neighbouring
  networks.
- **Noise floor** is only reported reliably for the joined network; other APs
  report 0, and the UI then omits SNR rather than printing a fake value.
