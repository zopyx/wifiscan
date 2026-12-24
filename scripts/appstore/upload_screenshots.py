#!/usr/bin/env python3
"""Replace the App Store desktop screenshots for each localized version record.

Usage: upload_screenshots.py <dir> [--apply]

<dir> is the output of `AirScan --snapshot <dir> --appstore`; files are named
airscan-store-<n>-<slug>-<tag>.png. tag 'en' feeds the en-GB localization,
'de' feeds de-DE. Existing screenshots in the APP_DESKTOP set are deleted first
so the new set is complete and in order. Without --apply it only lists the plan.
"""
import hashlib
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import credentials, Client, error_text

BUNDLE_ID = "de.zopyx.airscan"
TAG_LOCALE = {"en": "en-GB", "de": "de-DE"}
FILE_RE = re.compile(r"^airscan-store-(\d)-.+-(en|de)\.png$")


def upload_one(client, set_id, path):
    data = open(path, "rb").read()
    name = os.path.basename(path)
    md5 = hashlib.md5(data).hexdigest()
    resp = client.call("POST", "/appScreenshots", {
        "data": {"type": "appScreenshots",
                 "attributes": {"fileName": name, "fileSize": len(data)},
                 "relationships": {"appScreenshotSet": {
                     "data": {"type": "appScreenshotSets", "id": set_id}}}}})
    if resp.get("errors"):
        return False, error_text(resp)
    shot = resp["data"]
    for op in shot["attributes"].get("uploadOperations") or []:
        chunk = data[op.get("offset", 0): op.get("offset", 0) + op["length"]]
        command = ["curl", "-sS", "-X", op["method"], "--data-binary", "@-"]
        for header in op.get("requestHeaders") or []:
            command += ["-H", f"{header['name']}: {header['value']}"]
        command.append(op["url"])
        result = subprocess.run(command, input=chunk, capture_output=True, timeout=600)
        if result.returncode != 0:
            return False, result.stderr[:160].decode(errors="replace")
    commit = client.call("PATCH", f"/appScreenshots/{shot['id']}", {
        "data": {"type": "appScreenshots", "id": shot["id"],
                 "attributes": {"uploaded": True, "sourceFileChecksum": md5}}})
    if commit.get("errors"):
        return False, error_text(commit)
    for _ in range(30):
        state = client.get(f"/appScreenshots/{shot['id']}")
        attrs = state.get("data", {}).get("attributes", {})
        delivery = (attrs.get("assetDeliveryState") or {}).get("state")
        if delivery == "COMPLETE":
            return True, "COMPLETE"
        if delivery in ("FAILED", "UNDEFINED"):
            return False, str(attrs.get("assetDeliveryState"))
        time.sleep(4)
    return True, "processing"


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    directory = sys.argv[1]
    apply = "--apply" in sys.argv

    grouped = {}
    for name in sorted(os.listdir(directory)):
        match = FILE_RE.match(name)
        if match:
            grouped.setdefault(match.group(2), []).append((int(match.group(1)), name))
    if not grouped:
        print(f"✗ no airscan-store-<n>-<slug>-<tag>.png in {directory}")
        return 1

    kid, issuer, key_path = credentials()
    client = Client(kid, issuer, key_path)
    app = client.app(BUNDLE_ID)
    version = client.get(f"/apps/{app['id']}/appStoreVersions?limit=1")["data"][0]
    print(f"version {version['attributes']['versionString']} · {version['attributes']['appStoreState']}")
    locs = client.get(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"]
    by_locale = {l["attributes"]["locale"]: l for l in locs}

    for tag, entries in sorted(grouped.items()):
        locale = TAG_LOCALE[tag]
        loc = by_locale.get(locale)
        print(f"\n{locale}: {len(entries)} screenshot(s)")
        if loc is None:
            print(f"  ✗ no localization record for {locale}")
            continue
        sets = client.get(f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets").get("data", [])
        screenshot_set = next((s for s in sets
                               if s["attributes"]["screenshotDisplayType"] == "APP_DESKTOP"), None)
        if screenshot_set is None:
            if not apply:
                print("  (would create APP_DESKTOP set)")
                continue
            created = client.call("POST", "/appScreenshotSets", {
                "data": {"type": "appScreenshotSets",
                         "attributes": {"screenshotDisplayType": "APP_DESKTOP"},
                         "relationships": {"appStoreVersionLocalization": {
                             "data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})
            if created.get("errors"):
                print(f"  ✗ create set: {error_text(created)}")
                continue
            screenshot_set = created["data"]

        existing = client.get(f"/appScreenshotSets/{screenshot_set['id']}/appScreenshots").get("data", [])
        print(f"  set {screenshot_set['id'][:8]} · {len(existing)} existing")
        if not apply:
            for order, name in entries:
                print(f"  would upload {order}: {name}")
            continue

        for shot in existing:
            client.call("DELETE", f"/appScreenshots/{shot['id']}")
        for _, name in entries:
            ok, status = upload_one(client, screenshot_set["id"], os.path.join(directory, name))
            print(f"  {'✓' if ok else '✗'} {name} · {status}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
