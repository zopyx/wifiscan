#!/usr/bin/env python3
"""Upload the App Store package and wait until the build shows up in ASC.

Usage: ./scripts/appstore/upload_build.py [build/AirScan-1.0.1.pkg]
"""
import glob
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import credentials, Client, error_text

BUNDLE_ID = "de.zopyx.airscan"
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))

pkg = sys.argv[1] if len(sys.argv) > 1 else None
if not pkg:
    candidates = sorted(glob.glob(os.path.join(ROOT, "build", "AirScan-*.pkg")), key=os.path.getmtime)
    if not candidates:
        sys.exit("no build/AirScan-*.pkg — run ./scripts/build-app.sh --mas first")
    pkg = candidates[-1]
pkg = os.path.abspath(pkg)
print(f"package: {pkg} ({os.path.getsize(pkg)/1_048_576:.1f} MiB)")

sig = subprocess.run(["pkgutil", "--check-signature", pkg], capture_output=True, text=True).stdout
print(sig.strip()[:400])
if "Mac Installer Distribution" not in sig and "3rd Party Mac Developer Installer" not in sig:
    sys.exit("the package is not signed with a Mac Installer Distribution identity — "
             "run ./scripts/appstore/create_signing.py, then ./scripts/build-app.sh --mas")

key_id, issuer, key_path = credentials()
client = Client(key_id, issuer, key_path)
app = client.app(BUNDLE_ID)
print(f"app: {app['attributes']['name']} ({app['id']}) with key {key_id}")

print("\nuploading via iTMSTransporter …")
proc = subprocess.run(["xcrun", "iTMSTransporter", "-m", "upload", "-assetFile", pkg,
                       "-apiKey", key_id, "-apiIssuer", issuer, "-v", "informational"],
                      capture_output=True, text=True)
out = (proc.stdout or "") + (proc.stderr or "")
for line in out.splitlines():
    if any(k in line.lower() for k in ("error", "fail", "success", "upload", "deliver", "warn")):
        print("  " + line.strip()[:200])
if proc.returncode != 0:
    sys.exit(f"transporter exited {proc.returncode}")

print("\nwaiting for the build to be processed by App Store Connect …")
seen = set()
deadline = time.time() + 30 * 60
last_state = None
while time.time() < deadline:
    builds = client.get(f"/builds?filter[app]={app['id']}&limit=5&sort=-uploadedDate").get("data", [])
    for build in builds:
        attrs = build["attributes"]
        state = attrs.get("processingState")
        if build["id"] in seen and state == last_state:
            continue
        seen.add(build["id"])
        last_state = state
        print(f"  build {attrs.get('version')} ({build['id'][:8]}) "
              f"state={state} uploaded={attrs.get('uploadedDate')} "
              f"expired={attrs.get('expired')}")
    if builds and all(b["attributes"].get("processingState") == "VALID" for b in builds):
        print("\n✓ build is VALID and ready to attach to version 1.0")
        sys.exit(0)
    if builds and any(b["attributes"].get("processingState") == "INVALID" for b in builds):
        sys.exit("\n✗ build is INVALID — see App Store Connect for the rejection reason")
    time.sleep(30)

print("\nstill processing after 30 minutes — check App Store Connect")
