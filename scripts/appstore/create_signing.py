#!/usr/bin/env python3
"""Create the signing material for a Mac App Store upload, in one go.

  1. Mac App Distribution certificate      (signs the .app)
  2. Mac Installer Distribution certificate (signs the .pkg)
  3. Mac App Store provisioning profile     (embedded in the bundle)
  4. imports both certificates into the login keychain

Needs an App Store Connect API key with the **Admin** role: certificate creation
returns 500 for lesser roles. Everything is revocable at developer.apple.com.
"""
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import credentials, Client, error_text

BUNDLE_ID = "de.zopyx.airscan"
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "signing")
os.makedirs(OUT_DIR, exist_ok=True)

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID

key_id, issuer, key_path = credentials()
client = Client(key_id, issuer, key_path)
print(f"api key: {key_id}")


def make_key_and_csr(common_name: str, key_path_out: str) -> str:
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = (x509.CertificateSigningRequestBuilder()
           .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, common_name)]))
           .sign(key, hashes.SHA256()))
    with open(key_path_out, "wb") as fh:
        fh.write(key.private_bytes(serialization.Encoding.PEM,
                                   serialization.PrivateFormat.PKCS8,
                                   serialization.NoEncryption()))
    os.chmod(key_path_out, 0o600)
    return csr.public_bytes(serialization.Encoding.PEM).decode()


def issue(cert_type: str, common_name: str):
    key_out = os.path.join(OUT_DIR, f"{cert_type.lower()}.key")
    cert_out = os.path.join(OUT_DIR, f"{cert_type.lower()}.pem")
    if os.path.exists(cert_out) and os.path.exists(key_out):
        print(f"  · {cert_type}: already in {OUT_DIR}")
        return cert_out, key_out, None

    csr = make_key_and_csr(common_name, key_out)
    resp = client.call("POST", "/certificates", {
        "data": {"type": "certificates",
                 "attributes": {"certificateType": cert_type, "csrContent": csr}}})
    if resp.get("errors"):
        print(f"  ✗ {cert_type}: {error_text(resp)}")
        if "500" in error_text(resp):
            print("    → certificate creation needs an Admin-role API key")
        return None
    cert = resp["data"]
    der = __import__("base64").b64decode(cert["attributes"]["certificateContent"])
    with open(cert_out, "wb") as fh:
        fh.write(x509.load_der_x509_certificate(der).public_bytes(serialization.Encoding.PEM))
    print(f"  ✓ {cert_type} {cert['id']} (expires {cert['attributes'].get('expirationDate')})")
    return cert_out, key_out, cert["id"]


def import_to_keychain(cert_pem: str, key_pem: str):
    p12 = os.path.join(OUT_DIR, "tmp.p12")
    subprocess.run(["openssl", "pkcs12", "-export", "-legacy", "-out", p12,
                    "-inkey", key_pem, "-in", cert_pem, "-passout", "pass:import",
                    "-certpbe", "PBE-SHA1-3DES", "-keypbe", "PBE-SHA1-3DES",
                    "-macalg", "sha1"], check=True, capture_output=True)
    subprocess.run(["security", "import", p12,
                    "-k", os.path.expanduser("~/Library/Keychains/login.keychain-db"),
                    "-P", "import", "-T", "/usr/bin/codesign",
                    "-T", "/usr/bin/productbuild", "-A"], check=True, capture_output=True)
    subprocess.run(["security", "add-trusted-cert", "-r", "trustRoot",
                    "-k", os.path.expanduser("~/Library/Keychains/login.keychain-db"),
                    cert_pem], capture_output=True)
    os.unlink(p12)


app_cert = issue("MAC_APP_DISTRIBUTION", "Wifi AirScan Distribution")
installer_cert = issue("MAC_INSTALLER_DISTRIBUTION", "Wifi AirScan Installer")
if not app_cert or not installer_cert:
    sys.exit("certificate creation failed — see the message above")

for cert_pem, key_pem, _ in (app_cert, installer_cert):
    import_to_keychain(cert_pem, key_pem)
print("  ✓ imported into the login keychain")

# --- provisioning profile -------------------------------------------------
bundle = client.get(f"/bundleIds?filter[identifier]={BUNDLE_ID}&limit=5").get("data", [])
if not bundle:
    sys.exit(f"bundle id {BUNDLE_ID} not registered")
bundle_resource_id = bundle[0]["id"]

profile_name = "Wifi AirScan Mac App Store"
existing = client.get(f"/profiles?filter[name]={profile_name.replace(' ', '+')}&limit=10").get("data", [])
profile = None
for candidate in existing:
    if candidate["attributes"].get("name") == profile_name:
        profile = candidate
        break

if profile is None:
    resp = client.call("POST", "/profiles", {
        "data": {"type": "profiles",
                 "attributes": {"name": profile_name, "profileType": "MAC_APP_STORE"},
                 "relationships": {
                     "bundleId": {"data": {"type": "bundleIds", "id": bundle_resource_id}},
                     "certificates": {"data": [
                         {"type": "certificates", "id": app_cert[2]},
                     ]}}}})
    if resp.get("errors"):
        sys.exit(f"profile creation failed: {error_text(resp)}")
    profile = resp["data"]
    print(f"  ✓ profile created: {profile['id']}")

content = profile["attributes"].get("profileContent")
if content:
    import base64
    profile_path = os.path.join(os.path.dirname(OUT_DIR), "AirScan.provisionprofile")
    with open(profile_path, "wb") as fh:
        fh.write(base64.b64decode(content))
    print(f"  ✓ profile written: {profile_path}")

print("\n== code signing identities ==")
print(subprocess.run(["security", "find-identity", "-v", "-p", "codesigning"],
                     capture_output=True, text=True).stdout.strip())
print("\nnext: ./scripts/build-app.sh --mas && ./scripts/appstore/upload_build.py")
