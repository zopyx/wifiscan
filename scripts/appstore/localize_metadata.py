#!/usr/bin/env python3
"""Write localized App Store metadata (description, keywords, promotional text).

Usage:
    localize_metadata.py 1.0.3 [--apply]

Reads scripts/appstore/metadata_i18n.json. Without --apply it only prints what
would change. Localizations that do not exist yet on the version record are
created. Errors are reported per field — Apple refuses some attributes on
records that were submitted before (STATE_ERROR), so a partial result is normal
and the printed table says exactly what landed.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from asc import credentials, Client, error_text  # noqa: E402

APP_ID = "de.zopyx.airscan"


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    version_string = sys.argv[1]
    apply = "--apply" in sys.argv

    data = json.loads((pathlib.Path(__file__).resolve().parent / "metadata_i18n.json").read_text())

    kid, issuer, key_path = credentials()
    client = Client(kid, issuer, key_path)
    app = client.app(APP_ID)

    versions = client.get(f"/apps/{app['id']}/appStoreVersions?limit=10")["data"]
    version = next((v for v in versions if v["attributes"]["versionString"] == version_string), None)
    if version is None:
        print(f"✗ version {version_string} not found on the app")
        return 1
    print(f"version {version_string} · {version['attributes']['appStoreState']} · {version['id']}")

    existing = client.get(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"]
    by_locale = {l["attributes"]["locale"]: l for l in existing}

    for locale, fields in data.items():
        loc = by_locale.get(locale)
        print(f"\n{locale}:")
        if loc is None:
            print("  (no localization record — create it in App Store Connect or add it first)")
            continue
        for attribute, value in fields.items():
            current = loc["attributes"].get(attribute) or ""
            status = "unchanged" if current == value else f"{len(current)} → {len(value)} chars"
            if not apply or current == value:
                print(f"  {attribute:<16} {status}")
                continue
            body = {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"],
                             "attributes": {attribute: value}}}
            response = client.call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", body)
            if response.get("errors"):
                print(f"  {attribute:<16} ✗ {error_text(response)}")
            else:
                print(f"  {attribute:<16} ✓ {status}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
