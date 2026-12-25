# AirScan — a native Wi-Fi scanner for macOS

[![CI](https://github.com/zopyx/wifiscan/actions/workflows/ci.yml/badge.svg)](https://github.com/zopyx/wifiscan/actions/workflows/ci.yml)

![AirScan, networks view](docs/screenshots/networks.png)

AirScan lists every access point your Mac can hear, and answers the question you
actually have: *which channel should my router be on?*

| Filters | Channel analysis |
| --- | --- |
| ![Filter panel with a frequency window](docs/screenshots/filters.png) | ![Channel occupancy per band](docs/screenshots/channels.png) |

| Inspector | About |
| --- | --- |
| ![Inspector with signal history](docs/screenshots/inspector.png) | ![About panel](docs/screenshots/about.png) |

Written in Swift and SwiftUI on top of **CoreWLAN** — no Electron, no Python
sidecar, no third-party packages, no telemetry.

## What it does

- **Live scan** of nearby access points: name (SSID), BSSID, vendor, signal
  (RSSI), quality, noise/SNR, band, channel, frequency, channel width
  (20/40/80/160 MHz), security (Open/WEP/WPA/WPA2/WPA3/OWE/Enterprise) and PHY
  mode (802.11a/b/g/n/ac/ax/be), including hidden networks.
- **Filter by network name** (also matches BSSID and vendor), by **frequency
  band** (2.4 / 5 / 6 GHz), by an explicit **frequency window** in MHz
  (e.g. `5170` … `5330`, or one tap for a band preset), by **channel** (number,
  `5GHz`, `6e` or a raw frequency in MHz), by **security type**, and by a
  **signal floor**. Sorting on every column.
- **Hidden access points are hidden by default.** A `Hidden N` chip in the filter
  bar brings them back whenever you want the full picture.
- **Channel analysis** per band: an occupancy chart where a bar's width is the
  channel width and its height the signal, per-channel congestion scoring and a
  recommendation for the quietest channel (restricted to 1/6/11 on 2.4 GHz).
  It can also be docked under the network list (`Channels` chip, `⇧⌘K`) so both
  views share one page.
- **Signal history** per network, kept across launches, drawn as a sparkline in
  the inspector.
- **Auto-refresh** every 2/5/10/30 s, CSV export of exactly what is on screen,
  and a copy-to-clipboard of the whole table.
- Demo mode with fixture data (`⇧⌘D`) so the UI can be explored on a Mac
  without Wi-Fi.
- A proper About panel with build, interface and privacy facts.

## Requirements

- macOS 14 or newer (developed and tested on macOS 27.3, Apple silicon).
- A Mac with **built-in Wi-Fi**. External USB adapters are not exposed through
  CoreWLAN.
- The **6 GHz** band only appears on hardware that supports it (Wi-Fi 6E/7).

## Build and run

```sh
swift build -c release          # or: swift build
./scripts/build-app.sh          # → build/AirScan.app (generates the icon)
open build/AirScan.app
```

`scripts/make-dmg.sh` wraps the bundle into `build/AirScan-1.0.1.dmg`.

Tests and UI renders:

```sh
swift test                      # AirScanCore unit tests
./scripts/snapshot.sh           # renders every screen to shots/*.png
```

Snapshots are produced with `ImageRenderer`, so the UI can be verified on a
machine where screen recording is not permitted.

## The Location permission (read this first)

macOS treats the *names* of nearby Wi-Fi networks as location data. A scan works
without any permission — you get signal, channel, width, security and PHY mode —
but SSID and BSSID stay hidden until the app holds Location access.

AirScan asks for it on first launch and shows a banner while names are withheld,
with a button to the right pane of System Settings. Grant
**Privacy & Security → Location Services → AirScan** and the names appear on the
next scan. The app does not track you and does not store a location.

`scripts/build-app.sh` picks the best signing identity it can find: a Developer ID
if one is installed, otherwise an Apple Development certificate, otherwise ad-hoc.
The chosen identity matters beyond aesthetics — TCC keys an ad-hoc signature by
its cdhash, so an ad-hoc build looks like a *new* app after every rebuild and the
grant (and the SSID visibility) goes with it. A certificate keeps the grant.

## Help

The app has a real Help menu — ⌘? opens the Help window, and every topic is also a
menu item, so a reviewer or a user lands straight on the page they need: getting
started, reading the network list, filtering, the channel view, the inspector,
exporting, shortcuts, permissions and troubleshooting.

The same text ships in [docs/help.md](docs/help.md). It is generated from
`AirScanCore.HelpContent` — the very model the Help window renders — so the
repository and the app cannot drift apart:

```sh
swift run AirScan --help-markdown docs/help.md
```

CI re-generates the file and fails if the committed copy is stale.

## Signing and notarization

The build is **signed but not notarized**. A local build carries no quarantine
attribute, so it runs here; copied to another Mac, Gatekeeper will block it
(`spctl` reports `rejected`, origin `Apple Development`).

Notarizing needs a **Developer ID Application** certificate — an Apple
Development certificate is refused by the notary service. Once that certificate
is in the keychain:

```sh
xcrun notarytool store-credentials AirScanNotary \
  --apple-id <apple-id> --team-id <TEAMID> --password <app-specific-password>
./scripts/build-app.sh release     # detects the Developer ID, adds hardened runtime
./scripts/notarize.sh              # submit --wait, staple, then spctl must say "accepted"
```

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘R` | Rescan |
| `⌘F` | Focus the name filter |
| `⌘E` | Export the visible networks as CSV |
| `⌘I` | Show/hide the inspector |
| `⇧⌘K` | Show/hide the channel panel on the Networks page |
| `⇧⌘C` | Copy the visible table as CSV |
| `⇧⌘D` | Toggle demo mode |
| `⇧⌘A` | About |

## How it is built

```
Sources/AirScanCore/     domain library, no SwiftUI
  WiFiModels.swift       WiFiNetwork, band, security, signal maths
  CoreWiFiScanner.swift  CoreWLAN scan on a private queue → Sendable models
  ScanFilter.swift       name/band/channel/security/signal filtering + sorting
  ChannelAnalysis.swift  occupancy, congestion scoring, recommendation
  SignalHistory.swift    per-network samples, persisted to Application Support
  CSVExporter.swift      RFC 4180 export
  VendorLookup.swift     OUI → vendor
  Fixtures.swift         demo data
Sources/AirScan/         SwiftUI app
  AirScanApp.swift       scenes, menu commands, --snapshot / --self-test
  AppModel.swift         one @Observable model, CoreLocation gate
  Theme.swift            palette, metrics, shared components
  SidebarView / NetworksView / ChannelsView / InspectorView / AboutView
  Snapshot.swift         offscreen PNG rendering for verification
```

The scanner runs on its own `DispatchQueue` and returns plain `Sendable` value
types, so the UI never touches CoreWLAN off the main actor and the model layer
is testable without hardware.

### Verifying the app without a GUI

```sh
./.build/debug/AirScan --self-test   # drives the real model, prints scan/export state
./.build/debug/AirScan --snapshot shots [--live]
```

## Mac App Store

The bundle ID **`de.zopyx.airscan`** is registered in the developer portal
(`NM82D7K2J7`, platform UNIVERSAL, so it covers macOS).

```sh
./scripts/appstore/create_signing.py   # Mac App Distribution + Installer certs, MAC_APP_STORE profile
./scripts/build-app.sh --mas           # sandboxed app + embedded profile + signed .pkg
./scripts/appstore/upload_build.py     # transporter upload, then polls /v1/builds until VALID
```

The first step needs an App Store Connect API key with the **Admin** role. A key
with a lesser role gets `HTTP 500 UNEXPECTED_ERROR` from
`POST /v1/certificates` for every certificate type (verified with `DEVELOPMENT`
too), which reads like an Apple outage but means "not allowed".

`--mas` builds a separate `build/AirScan-mas.app`, signs it with
`Resources/AirScan.entitlements` (App Sandbox, Location, user-selected files) and
wraps it into a `.pkg`. Everything else is unchanged; the sandbox does move
`Application Support` into `~/Library/Containers/de.zopyx.airscan/`, and the
sandboxed build needs its own one-time Location approval.

What is *not* automated, and why:

- **The app record itself.** App Store Connect has no public API for creating an
  app; it is a web-UI step (My Apps → + → New App), then pick the bundle ID,
  name, primary language and SKU. Builds, TestFlight and metadata are API work.
- **The distribution certificates.** The account currently holds only Apple
  Development certificates. Uploading needs *Apple Distribution* (app) plus
  *Mac Installer Distribution* (pkg); notarizing outside the store needs
  *Developer ID Application*.
- **App review notes.** Worth saying plainly that the app only reads CoreWLAN
  scan results, requests Location solely because macOS gates SSIDs behind it,
  and makes no network calls of its own except the optional Speed test — started
  by the user, to the provider named on that page (see Privacy).

## Privacy

- No analytics, no crash reporting, no accounts. The only outbound connection is the
  Speed test you start yourself, to the provider named on that page (Cloudflare, M-Lab,
  LibreSpeed or your own endpoint). M-Lab publishes test results and the client IP
  address — the app states this next to the Start button when M-Lab is selected.
- Scan results stay on the machine (`~/Library/Application Support/AirScan/`).
- Location access is used only to let macOS release SSID/BSSID strings.

## Not affiliated

AirScan is an independent utility by Andreas Jung / zopyx. It is not affiliated
with, endorsed by or derived from Apple Inc., WiFi Scan Lite, WiFi Explorer,
WiFi Scanner, iAnalyzeWiFi or any other product. No code, assets or copy from
those products were used.

## License

MIT — see [LICENSE](LICENSE).
