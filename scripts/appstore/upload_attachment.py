#!/usr/bin/env python3
"""Attach a file to App Review information (e.g. the 2.1 screen recording).

Usage: ./scripts/appstore/upload_attachment.py <file> [--replace]

Same three-step protocol as screenshots: reserve, PUT the upload operations with
their exact headers, then commit with uploaded=true and the MD5.
"""
import hashlib
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import credentials, Client, error_text

BUNDLE_ID = "de.zopyx.airscan"


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    path = os.path.abspath(sys.argv[1])
    if not os.path.exists(path):
        print(f"✗ {path} does not exist")
        return 1

    data = open(path, "rb").read()
    name = os.path.basename(path)
    md5 = hashlib.md5(data).hexdigest()
    print(f"file: {name} ({len(data)/1_048_576:.1f} MiB, md5 {md5[:8]}…)")

    key_id, issuer, key_path = credentials()
    client = Client(key_id, issuer, key_path)
    app = client.app(BUNDLE_ID)
    version = client.get(f"/apps/{app['id']}/appStoreVersions?limit=1")["data"][0]
    detail = client.get(f"/appStoreVersions/{version['id']}/appStoreReviewDetail")["data"]
    print(f"version {version['attributes']['versionString']} · review detail {detail['id'][:8]}")

    resp = client.call("POST", "/appStoreReviewAttachments", {
        "data": {"type": "appStoreReviewAttachments",
                 "attributes": {"fileName": name, "fileSize": len(data)},
                 "relationships": {"appStoreReviewDetail": {
                     "data": {"type": "appStoreReviewDetails", "id": detail["id"]}}}}})
    if resp.get("errors"):
        print(f"✗ reserve: {error_text(resp)}")
        return 1
    attachment = resp["data"]
    operations = attachment["attributes"].get("uploadOperations") or []
    print(f"  reserved {attachment['id'][:8]} · {len(operations)} upload operation(s)")

    for index, op in enumerate(operations, 1):
        chunk = data[op.get("offset", 0): op.get("offset", 0) + op["length"]]
        command = ["curl", "-sS", "-X", op["method"], "--data-binary", "@-"]
        for header in op.get("requestHeaders") or []:
            command += ["-H", f"{header['name']}: {header['value']}"]
        command.append(op["url"])
        result = subprocess.run(command, input=chunk, capture_output=True, timeout=900)
        if result.returncode != 0:
            print(f"  ✗ part {index}: {result.stderr[:200].decode(errors='replace')}")
            return 1
        print(f"  ✓ part {index} · {len(chunk)/1_048_576:.1f} MiB")

    commit = client.call("PATCH", f"/appStoreReviewAttachments/{attachment['id']}", {
        "data": {"type": "appStoreReviewAttachments", "id": attachment["id"],
                 "attributes": {"uploaded": True, "sourceFileChecksum": md5}}})
    if commit.get("errors"):
        print(f"✗ commit: {error_text(commit)}")
        return 1

    state = (commit["data"]["attributes"].get("assetDeliveryState") or {}).get("state")
    print(f"✓ uploaded · state {state}")

    listing = client.get(f"/appStoreReviewDetails/{detail['id']}/appStoreReviewAttachments?limit=10").get("data", [])
    for item in listing:
        a = item["attributes"]
        s = (a.get("assetDeliveryState") or {}).get("state")
        print(f"  attachment {a.get('fileName')} · {a.get('fileSize')} bytes · {s}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
