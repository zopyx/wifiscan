#!/usr/bin/env python3
"""Put the newest build into an internal TestFlight group and fill the beta text.

Internal testing needs no beta review; external does, and that is a separate
submission. Run again after a new build to move it into the group.
"""
import json
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import credentials, Client, error_text

GROUP_NAME = "Internal Testers"
WHAT_TO_TEST = """Wifi AirScan 1.1.1 (build 7) — please look at:
• Speedtest: sustained figures (slow start excluded), calmer needle, new tachometer dial with fixed scale from Preferences (⌘, → Speedtest dial, default 1 Gbps), progress bar under the header, recent results card with CSV export.
• Before & After: save a baseline, change something (move the Mac / router setting), rescan and compare — flags on AP/channel/server change, redacted summary export.
• Vendors: every BSSID resolves to a name from the full IEEE registry.
• Networks: network-first columns, removable filter chips, Group by name, ⌘↑/⌘↓ navigation, inspector last-seen note, redacted CSV export.
• Preferences: compact cards, language and dial dropdowns; sidebar Scan now at the top; channels page compares with your own channel.
• Help → Keyboard Shortcuts (⌘/) and the What's new sheet on first start."""

DESCRIPTION = """Wifi AirScan is a Wi-Fi survey and troubleshooting tool for macOS. It lists every access point your Mac can hear — signal, noise, SNR, band, channel width, security and vendor — shows which channels are busy and which are free, and includes an optional speed test (Cloudflare, M-Lab NDT7, LibreSpeed). Readings are computed locally: no account, no analytics, no tracking. The speed test contacts a server only when you start it. Grant Location access so macOS reveals network names; without it everything still works, just with blank SSIDs."""


def main() -> int:
    key_id, issuer, path = credentials()
    client = Client(key_id, issuer, path)
    app = client.app("de.zopyx.airscan")

    builds = client.get(f"/builds?filter[app]={app['id']}&limit=1&sort=-uploadedDate").get("data", [])
    if not builds:
        print("✗ no build to distribute — upload one first")
        return 1
    build = builds[0]
    build_id = build["id"]
    print(f"build {build['attributes'].get('version')} · {build['attributes'].get('processingState')} · {build_id[:8]}")

    detail = client.get(f"/builds/{build_id}/buildBetaDetail").get("data", {}).get("attributes", {})
    print(f"  internal state: {detail.get('internalBuildState')} · external: {detail.get('externalBuildState')}")

    # 1 — group
    groups = client.get(f"/apps/{app['id']}/betaGroups?limit=20").get("data", [])
    group = next((g for g in groups if g["attributes"]["name"] == GROUP_NAME), None)
    if group is None:
        resp = client.call("POST", "/betaGroups", {
            "data": {"type": "betaGroups",
                     "attributes": {"name": GROUP_NAME, "isInternalGroup": True,
                                    "publicLinkEnabled": False},
                     "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}}}})
        if resp.get("errors"):
            print(f"  ✗ group creation: {error_text(resp)}")
            return 1
        group = resp["data"]
        print(f"  ✓ group created: {GROUP_NAME} ({group['id'][:8]})")
    else:
        print(f"  · group exists: {GROUP_NAME} ({group['id'][:8]})")

    # 2 — build into the group
    resp = client.call("POST", f"/betaGroups/{group['id']}/relationships/builds",
                       {"data": [{"type": "builds", "id": build_id}]})
    print("  " + ("✓ build added to group" if not resp.get("errors")
                  else f"✗ add build: {error_text(resp)}"))

    # 3 — "What to test"
    existing = client.get(f"/builds/{build_id}/betaBuildLocalizations?limit=10").get("data", [])
    en = next((l for l in existing if l["attributes"].get("locale") == "en-GB"), None)
    if en is None:
        resp = client.call("POST", "/betaBuildLocalizations", {
            "data": {"type": "betaBuildLocalizations",
                     "attributes": {"locale": "en-GB", "whatsNew": WHAT_TO_TEST},
                     "relationships": {"build": {"data": {"type": "builds", "id": build_id}}}}})
        print("  " + ("✓ what-to-test written" if not resp.get("errors")
                      else f"✗ what-to-test: {error_text(resp)}"))
    else:
        resp = client.call("PATCH", f"/betaBuildLocalizations/{en['id']}", {
            "data": {"type": "betaBuildLocalizations", "id": en["id"],
                     "attributes": {"whatsNew": WHAT_TO_TEST}}})
        print("  " + ("✓ what-to-test updated" if not resp.get("errors")
                      else f"✗ what-to-test: {error_text(resp)}"))

    # 4 — beta app information (TestFlight shows this)
    betas = client.get(f"/apps/{app['id']}/betaAppLocalizations?limit=10").get("data", [])
    beta_en = next((l for l in betas if l["attributes"].get("locale") == "en-GB"), None)
    attributes = {"description": DESCRIPTION, "feedbackEmail": "info@zopyx.com",
                  "marketingUrl": "https://github.com/zopyx/wifiscan",
                  "privacyPolicyUrl": "https://github.com/zopyx/wifiscan#privacy"}
    if beta_en is None:
        resp = client.call("POST", "/betaAppLocalizations", {
            "data": {"type": "betaAppLocalizations", "attributes": dict(attributes, locale="en-GB"),
                     "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}}}})
        print("  " + ("✓ beta app information created" if not resp.get("errors")
                      else f"✗ beta app information: {error_text(resp)}"))
    else:
        resp = client.call("PATCH", f"/betaAppLocalizations/{beta_en['id']}", {
            "data": {"type": "betaAppLocalizations", "id": beta_en["id"],
                     "attributes": attributes}})
        print("  " + ("✓ beta app information updated" if not resp.get("errors")
                      else f"✗ beta app information: {error_text(resp)}"))

    # 5 — read back
    print("\nstate now:")
    detail = client.get(f"/builds/{build_id}/buildBetaDetail").get("data", {}).get("attributes", {})
    print(f"  build: internal={detail.get('internalBuildState')} external={detail.get('externalBuildState')}")
    in_groups = client.get(f"/builds/{build_id}/betaGroups?limit=10").get("data", [])
    print(f"  groups: {[g['attributes']['name'] for g in in_groups] or 'none'}")
    group_builds = client.get(f"/betaGroups/{group['id']}/builds?limit=5").get("data", [])
    print(f"  builds in group: {[b['attributes'].get('version') for b in group_builds] or 'none'}")
    localizations = client.get(f"/builds/{build_id}/betaBuildLocalizations?limit=5").get("data", [])
    print(f"  what-to-test: {[l['attributes'].get('locale') for l in localizations] or 'none'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
