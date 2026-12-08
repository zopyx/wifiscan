#!/usr/bin/env python3
"""Shared App Store Connect API plumbing for the release scripts.

Credential lookup, in order:
  1. ASC_API_KEY_ID / ASC_API_ISSUER_ID from the environment
  2. the same variables from ~/.envrc (direnv)
  3. the newest AuthKey_*.p8 in ~/.appstoreconnect/private_keys

Only read-only helpers and one generic `call()` live here; each script decides
what it mutates.
"""
import base64
import glob
import json
import os
import re
import subprocess
import sys
import time

API = "https://api.appstoreconnect.apple.com/v1"
KEY_DIR = os.path.expanduser("~/.appstoreconnect/private_keys")


def _env(name):
    value = os.environ.get(name)
    if value:
        return value
    try:
        text = open(os.path.expanduser("~/.envrc")).read()
    except OSError:
        return None
    match = re.search(rf"{name}=(\S+)", text)
    return match.group(1) if match else None


def credentials(prefer_key_id: str | None = None) -> tuple[str, str, str]:
    """Returns (key_id, issuer_id, key_path)."""
    issuer = _env("ASC_API_ISSUER_ID")
    if not issuer:
        sys.exit("ASC_API_ISSUER_ID not found in the environment or ~/.envrc")

    key_id = prefer_key_id or _env("ASC_API_KEY_ID")
    if key_id:
        path = os.path.join(KEY_DIR, f"AuthKey_{key_id}.p8")
        if os.path.exists(path):
            return key_id, issuer, path

    candidates = sorted(glob.glob(os.path.join(KEY_DIR, "AuthKey_*.p8")),
                        key=os.path.getmtime, reverse=True)
    if not candidates:
        sys.exit(f"no AuthKey_*.p8 in {KEY_DIR}")
    path = candidates[0]
    key_id = re.search(r"AuthKey_([A-Z0-9]+)\.p8", path).group(1)
    return key_id, issuer, path


class Client:
    def __init__(self, key_id: str, issuer: str, key_path: str):
        from cryptography.hazmat.primitives import serialization
        self.key_id = key_id
        self.issuer = issuer
        self.key = serialization.load_pem_private_key(open(key_path, "rb").read(), password=None)

    def token(self) -> str:
        from cryptography.hazmat.primitives import hashes
        from cryptography.hazmat.primitives.asymmetric import ec
        from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

        def b64(data: bytes) -> str:
            return base64.urlsafe_b64encode(data).rstrip(b"=").decode()

        header = {"alg": "ES256", "kid": self.key_id, "typ": "JWT"}
        payload = {"iss": self.issuer, "iat": int(time.time()),
                   "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"}
        signing_input = (f"{b64(json.dumps(header, separators=(',', ':')).encode())}."
                         f"{b64(json.dumps(payload, separators=(',', ':')).encode())}")
        der = self.key.sign(signing_input.encode(), ec.ECDSA(hashes.SHA256()))
        r, s = decode_dss_signature(der)
        return f"{signing_input}.{b64(r.to_bytes(32, 'big') + s.to_bytes(32, 'big'))}"

    def call(self, method: str, path: str, body: dict | None = None, timeout: int = 120):
        cmd = ["curl", "-sS", "-g", "-X", method, f"{API}{path}",
               "-H", f"Authorization: Bearer {self.token()}",
               "-H", "Content-Type: application/json"]
        if body is not None:
            cmd += ["-d", json.dumps(body)]
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        try:
            return json.loads(proc.stdout) if proc.stdout.strip() else {}
        except json.JSONDecodeError:
            return {"raw": proc.stdout[:400]}

    def get(self, path: str):
        return self.call("GET", path)

    def app(self, bundle_id: str) -> dict:
        apps = self.get(f"/apps?filter[bundleId]={bundle_id}&limit=5").get("data", [])
        if not apps:
            sys.exit(f"no app record for {bundle_id}")
        return apps[0]


def error_text(payload: dict) -> str:
    errs = payload.get("errors") or []
    if not errs:
        return payload.get("raw", "unknown error")
    e = errs[0]
    return f"{e.get('status')} {e.get('code')} — {e.get('detail')}"
