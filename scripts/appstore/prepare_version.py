#!/usr/bin/env python3
"""Create a new App Store version and carry the listing over from the last one.

Usage: ./scripts/appstore/prepare_version.py 1.0.1 [--from 1.0]

App Store Connect keeps localizations per version, so a new version starts empty:
this copies description, keywords, promotional text and the two URLs, and writes
"What's New" for the new version.
"""
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import credentials, Client, error_text

COPY_FIELDS = ("description", "keywords", "promotionalText", "supportUrl", "marketingUrl")
RELEASED_STATES = ("READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_VERSION",
                   "PENDING_DEVELOPER_RELEASE", "PENDING_APPLE_RELEASE", "IN_REVIEW",
                   "WAITING_FOR_REVIEW", "PROCESSING_FOR_APP_STORE", "READY_FOR_REVIEW")

WHATS_NEW = {
    "en-GB": """Wifi AirScan 1.1.1

• Speedtest rebuilt: sustained measurement (slow start does not drag the result down), a calmer needle, a new tachometer dial and a fixed scale ceiling in Preferences (10 Mbps to 10 Gbps, default 1 Gbps); a prominent progress bar while a test runs.
• Speedtest history: the last results stay on this Mac, appear under the chart and export as CSV — numbers follow your locale (comma decimals included).
• Before & After: save a baseline for your connection, move or change a setting, then compare signal, channel overlap, throughput and latency — with flags when access point, channel or server changed, and a redacted export.
• Vendor lookup from the full IEEE registry behind every BSSID.
• Compact card-style Preferences with dropdowns for language and dial scale; prominent Scan now at the top of the sidebar; the channel page compares with your own channel and marks it in the chart.
• Networks: group access points by name (mesh, multiband), removable filter chips, keyboard navigation, VoiceOver rows, a last-seen note in the inspector, redacted CSV export.
• Menu-bar item, alerts and redacted exports; keyboard shortcut overview (⌘/); "What's new" after updates; interface in 13 languages.""",
    "de-DE": """Wifi AirScan 1.1.1

• Speedtest neu gebaut: nachhaltige Messung (langsamer Start drückt das Ergebnis nicht mehr), ruhigere Nadel, neues Tacho-Ziffernblatt und feste Skala in den Einstellungen (10 Mbit/s bis 10 Gbit/s, Standard 1 Gbit/s); prominenter Fortschrittsbalken während des Tests.
• Speedtest-Verlauf: die letzten Ergebnisse bleiben auf diesem Mac, erscheinen unter dem Diagramm und lassen sich als CSV exportieren — Zahlen im Gebietsschema (inklusive Komma-Dezimalen).
• Vorher & Nachher: Referenz der Verbindung speichern, bewegen oder eine Einstellung ändern, dann Signal, Kanalüberlappung, Durchsatz und Latenz vergleichen — mit Hinweisen bei Wechsel von Zugangspunkt, Kanal oder Server und anonymisiertem Export.
• Hersteller-Lookup aus dem vollständigen IEEE-Register hinter jeder BSSID.
• Kompakte Karten-Einstellungen mit Dropdowns für Sprache und Skalenende; prominenter „Neu scannen“-Button oben in der Seitenleiste; die Kanalseite vergleicht mit Ihrem Kanal und markiert ihn im Diagramm.
• Netzwerke: Zugangspunkte nach Namen gruppieren (Mesh, Multiband), Filter-Chips einzeln entfernbar, Tastaturnavigation, VoiceOver-Zeilen, „zuletzt gesehen“ im Inspektor, redigierter CSV-Export.
• Menüleisten-Eintrag, Alerts und redigierte Exporte; Tastaturkürzel-Übersicht (⌘/); „Was ist neu“ nach Updates; Oberfläche in 13 Sprachen.""",
}


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    version_string = sys.argv[1]

    key_id, issuer, path = credentials()
    client = Client(key_id, issuer, path)
    app = client.app("de.zopyx.airscan")

    versions = client.get(f"/apps/{app['id']}/appStoreVersions?limit=20").get("data", [])
    print("existing versions:", [(v["attributes"]["versionString"], v["attributes"]["appStoreState"]) for v in versions])

    version = next((v for v in versions if v["attributes"]["versionString"] == version_string), None)
    if version is None:
        resp = client.call("POST", "/appStoreVersions", {
            "data": {"type": "appStoreVersions",
                     "attributes": {"platform": "MAC_OS", "versionString": version_string,
                                    "copyright": "© 2026 Andreas Jung · zopyx",
                                    "releaseType": "MANUAL"},
                     "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}}}})
        if resp.get("errors"):
            print(f"✗ version creation: {error_text(resp)}")
            return 1
        version = resp["data"]
        print(f"✓ created version {version_string} ({version['id']})")
    else:
        print(f"· version {version_string} already exists ({version['id']})")

    # Source localizations: the richest older version.
    source = None
    for candidate in versions:
        if candidate["id"] == version["id"]:
            continue
        locs = client.get(f"/appStoreVersions/{candidate['id']}/appStoreVersionLocalizations?limit=20").get("data", [])
        if any(l["attributes"].get("description") for l in locs):
            source = (candidate, locs)
            break
    if source is None:
        print("! no earlier localizations to copy — fill the listing by hand")
        return 0

    first_release = not any(v["attributes"]["appStoreState"] in RELEASED_STATES
                            for v in versions if v["id"] != version["id"])
    if first_release:
        print("first release: App Store has no What's New field yet — skipped")

    source_version, source_locs = source
    print(f"copying from {source_version['attributes']['versionString']}")

    target_locs = client.get(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations?limit=20").get("data", [])
    by_locale = {l["attributes"]["locale"]: l for l in target_locs}

    for loc in source_locs:
        locale = loc["attributes"]["locale"]
        payload = {k: loc["attributes"].get(k) for k in COPY_FIELDS if loc["attributes"].get(k)}
        # Apple has no "What's New" on an app's first version: the field is hidden
        # in App Store Connect and PATCH answers 409 STATE_ERROR. It becomes
        # required from the second version onwards.
        whats_new = WHATS_NEW.get(locale)
        if whats_new and not first_release:
            payload["whatsNew"] = whats_new

        target = by_locale.get(locale)
        if target is None:
            resp = client.call("POST", "/appStoreVersionLocalizations", {
                "data": {"type": "appStoreVersionLocalizations",
                         "attributes": dict(payload, locale=locale),
                         "relationships": {"version": {"data": {"type": "appStoreVersions",
                                                                "id": version["id"]}}}}})
            label = "created" if not resp.get("errors") else f"✗ {error_text(resp)}"
        else:
            resp = client.call("PATCH", f"/appStoreVersionLocalizations/{target['id']}", {
                "data": {"type": "appStoreVersionLocalizations", "id": target["id"],
                         "attributes": payload}})
            label = "updated" if not resp.get("errors") else f"✗ {error_text(resp)}"
        print(f"  {locale}: {label}")

    final = client.get(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations?limit=20").get("data", [])
    for loc in final:
        a = loc["attributes"]
        print(f"  check {a['locale']}: description {len(a.get('description') or '')} chars, "
              f"keywords {len(a.get('keywords') or '')}, whatsNew {len(a.get('whatsNew') or '')}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
