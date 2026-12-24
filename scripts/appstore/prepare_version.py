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
    "en-GB": """Wifi AirScan 1.1.0

• New Preferences window: appearance (System, Light or Dark) and interface text size (Standard, Large, Larger, Largest) — ⌘+ and ⌘− step the size without opening it.
• The whole interface runs through one text scale, and the sidebar, the "At a glance" card and the speed-test cards start larger than before.
• Light appearance: every surface, colour and accent has a light variant, so the app can follow the system or be pinned either way.
• Interface and Help in English, Deutsch and Français — choose the language in Preferences; the Help is fully translated.
• Speed-test options such as duration, parallel streams and direction are localised with the rest of the interface.

The speed test is the only feature that contacts a server, and only when you start it. No account, no analytics, no tracking.""",
    "de-DE": """Wifi AirScan 1.1.0

• Neues Einstellungsfenster: Erscheinungsbild (System, Hell oder Dunkel) und Textgröße (Standard, Groß, Größer, Am größten) — ⌘+ und ⌘− ändern die Größe ohne Umweg.
• Die gesamte Oberfläche läuft über eine Textskala; Seitenleiste, „Auf einen Blick“ und die Speedtest-Karten starten größer als zuvor.
• Helle Darstellung: Flächen, Farben und Akzente haben eine helle Variante, die App kann dem System folgen oder festgelegt werden.
• Oberfläche und Hilfe in Englisch, Deutsch und Französisch — die Sprache wählen Sie in den Einstellungen; die Hilfe ist vollständig übersetzt.
• Auch die Speedtest-Optionen (Dauer, parallele Ströme, Richtung) sind mit dem Rest der Oberfläche übersetzt.

Der Speedtest ist die einzige Funktion mit Serverkontakt, und nur wenn Sie ihn starten. Kein Konto, keine Analyse, kein Tracking.""",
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
