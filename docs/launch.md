# Wifi AirScan — launch pack

## One-liner (EN)
Free, native macOS Wi-Fi scanner: every access point your Mac can hear, honest
channel advice, and a proper speed test — no account, no analytics, no tracking.

## One-liner (DE)
Kostenloser, nativer WLAN-Scanner für macOS: alle Zugangspunkte in Reichweite,
ehrliche Kanalempfehlung und ein richtiger Speedtest — kein Konto, keine
Analyse, kein Tracking.

## Press blurb (EN, ~120 words)
Wifi AirScan reads everything CoreWLAN exposes — signal, noise, SNR, band,
channel width, security, generation — and turns it into advice: which channel is
actually free, what DFS costs, how wide your link really is. A built-in speed
test runs parallel connections against Cloudflare, M-Lab NDT7 or LibreSpeed and
shows latency under load, so bufferbloat is visible instead of guessed. It is a
single native app with zero third-party dependencies, a menu-bar live readout,
German/English/French, light and dark appearance, and a `--json` mode for
scripts and Shortcuts. The only network traffic is the speed test you start
yourself. Free on the Mac App Store.

## Landing page copy
Hero: **See your Wi-Fi as a radio engineer would.**
Sub: Free, native, private. Node — and no analytics.

Features (one card each):
- Live network list — signal, SNR, band, width, security, vendor, hidden networks
- Channel view — occupancy, quietest channel, DFS warnings
- Speed test — parallel streams, tachometer, latency under load
- Signal history — sparkline per BSSID, survey CSV export
- Menu-bar monitor — RSSI · channel of the connected access point
- Alerts — channel hops and strong neighbours
- Scriptable — `AirScan --json`, Shortcuts action
- Three languages, light & dark, text size up to 150 %

Call to action: *Download free on the Mac App Store.*

## Pricing recommendation
Free with no in-app purchase is the marketing story and the differentiator
against paid competitors. If revenue is wanted later, a one-time **Pro** unlock
(CSV/history export, saved surveys) fits the audience better than a
subscription — Mac utility users reject subscriptions. Decision is the owner's.

## App Privacy (App Store Connect)
"Data Not Collected": the app has no analytics, no crash reporting, no account,
no identifiers, and the speed test result is never uploaded. Location is only
used to unlock SSIDs macOS already collected; no coordinates are read.

## Launch checklist
1. Decide the 1.0.1 review question (withdraw and resubmit, or wait).
2. Merge `feature/top-mac-app`, run CI, tag `1.0.3`.
3. Upload build, attach, set "Data Not Collected", localized metadata via
   `scripts/appstore/localize_metadata.py 1.0.3 --apply`.
4. Screenshots per feature with captions (en/de/fr).
5. Submit; share TestFlight public link.
6. Pitch: heise Mac & i, MacTechNews, Hacker News "Show HN: free CoreWLAN scanner,
   zero dependencies".
