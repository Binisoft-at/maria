#!/usr/bin/env python3
"""Per-run Apple Development certificate for CI, via the App Store Connect API.

GitHub's macOS runners are clones of one image, so Xcode sees every runner as the
same "machine". A development certificate created by one run is useless to the next
(the private key is gone), and Xcode refuses to create a new one. Instead, each run
creates its own certificate here, signs with it, and revokes it afterwards.

Each run revokes the certificate it created. The one exception: a runner that dies
mid-job (lost communication, hard kill) never reaches its revoke step, and Apple then
refuses every new API certificate (HTTP 409). So on a conflict, API-created development
certificates older than STALE_AFTER_MINUTES are revoked as left behind (upload jobs time
out after 60 min). Certificates made in Xcode or the developer portal are never touched.

  asc_cert.py create <out_dir>   -> key.pem, cert.pem, identity.p12, cert_id, p12_password
  asc_cert.py revoke <cert_id>

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (path to the .p8)
Requires: pyjwt, cryptography
"""
import base64
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

import jwt
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID

API = "https://api.appstoreconnect.apple.com/v1"
STALE_AFTER_MINUTES = 75
API_CERT_NAME = "Created via API"  # Apple's name for certificates created through this API


def token() -> str:
    key = open(os.environ["ASC_KEY_PATH"], "rb").read()
    now = int(time.time())
    payload = {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}
    return jwt.encode(payload, key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


class ConflictError(Exception):
    pass


def request(method: str, path: str, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token())
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        if e.code == 409:
            raise ConflictError(detail)
        raise SystemExit(f"App Store Connect API {method} {path} failed: HTTP {e.code}\n{detail}")


def create(out_dir: str) -> None:
    os.makedirs(out_dir, exist_ok=True)
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = (
        x509.CertificateSigningRequestBuilder()
        .subject_name(x509.Name([
            x509.NameAttribute(NameOID.COMMON_NAME, "Maria CI"),
            x509.NameAttribute(NameOID.COUNTRY_NAME, "AT"),
        ]))
        .sign(key, hashes.SHA256())
    )
    csr_pem = csr.public_bytes(serialization.Encoding.PEM).decode()
    body = {
        "data": {
            "type": "certificates",
            "attributes": {"certificateType": "DEVELOPMENT", "csrContent": csr_pem},
        }
    }
    # Apple allows only one API-created development certificate at a time. If another
    # CI job (this app or another Binisoft app) still holds one, wait until it revokes it –
    # unless it was left behind by a dead runner, then revoke it and try again right away.
    attempts = 20
    attempt = 0
    while True:
        attempt += 1
        try:
            result = request("POST", "/certificates", body)
            break
        except ConflictError as conflict:
            if revoke_stale():
                continue
            if attempt >= attempts:
                raise SystemExit(f"Still blocked by another development certificate after {attempts} attempts:\n{conflict}")
            print(f"Another CI run holds the development certificate – waiting 60 s (attempt {attempt}/{attempts})", flush=True)
            time.sleep(60)
    data = result["data"]
    cert_id = data["id"]
    cert_der = base64.b64decode(data["attributes"]["certificateContent"])
    cert = x509.load_der_x509_certificate(cert_der)

    password = secrets.token_urlsafe(18)
    # Legacy PKCS#12 encryption: macOS `security import` does not read the newer AES variant.
    encryption = (
        serialization.PrivateFormat.PKCS12.encryption_builder()
        .kdf_rounds(50000)
        .key_cert_algorithm(pkcs12.PBES.PBESv1SHA1And3KeyTripleDESCBC)
        .hmac_hash(hashes.SHA1())
        .build(password.encode())
    )
    p12 = pkcs12.serialize_key_and_certificates(b"Maria CI", key, cert, None, encryption)

    with open(os.path.join(out_dir, "identity.p12"), "wb") as f:
        f.write(p12)
    with open(os.path.join(out_dir, "p12_password"), "w") as f:
        f.write(password)
    with open(os.path.join(out_dir, "cert_id"), "w") as f:
        f.write(cert_id)
    name = data["attributes"].get("name") or data["attributes"].get("displayName") or ""
    print(f"Created development certificate {cert_id} ({name}), expires {data['attributes'].get('expirationDate')}")


def revoke(cert_id: str) -> None:
    request("DELETE", f"/certificates/{cert_id}")
    print(f"Revoked CI development certificate {cert_id}")


def get(path: str):
    return request("GET", path)


def revoke_stale() -> int:
    """Revokes API-created development certificates left behind by interrupted runs; returns how many."""
    try:
        certs = get("/certificates?filter[certificateType]=DEVELOPMENT&limit=200")["data"]
    except SystemExit as error:
        print(f"::warning::Could not list certificates to look for one left behind: {error}", flush=True)
        return 0
    now = datetime.now(timezone.utc)
    revoked = 0
    for cert in certs:
        attrs = cert.get("attributes") or {}
        name = attrs.get("name") or attrs.get("displayName") or ""
        content = attrs.get("certificateContent")
        if API_CERT_NAME not in name or not content:
            continue
        parsed = x509.load_der_x509_certificate(base64.b64decode(content))
        issued = getattr(parsed, "not_valid_before_utc", None) or parsed.not_valid_before.replace(tzinfo=timezone.utc)
        minutes = (now - issued).total_seconds() / 60
        if minutes < STALE_AFTER_MINUTES:
            continue
        print(f"Development certificate {cert['id']} was created via the API {minutes:.0f} min ago – "
              "left behind by an interrupted run, revoking it.", flush=True)
        try:
            revoke(cert["id"])
        except SystemExit as error:  # e.g. revoked by another job a moment ago
            print(f"::warning::Could not revoke {cert['id']}: {error}", flush=True)
            continue
        revoked += 1
    return revoked


REJECTED_EXIT = 3  # set_test_notes: Apple rejected an upload while processing it


def rejected_uploads(app_id: str, version: str) -> dict:
    """Platforms whose upload of this build number Apple rejected while processing, with Apple's errors.

    A rejected upload never becomes a build (it would wait the full time otherwise); only the
    build uploads show it. An upload that is still processing or completed counts as not rejected."""
    try:
        uploads = get(f"/apps/{app_id}/buildUploads?limit=50")["data"]
    except SystemExit as error:
        print(f"::warning::Could not read the build uploads: {error}", flush=True)
        return {}
    states: dict = {}
    for upload in uploads:
        a = upload.get("attributes") or {}
        if str(a.get("cfBundleVersion")) != str(version):
            continue
        state = a.get("state") or {}
        states.setdefault(a.get("platform"), []).append(state)
    rejected = {}
    for platform, entries in states.items():
        names = {e.get("state") for e in entries}
        if "FAILED" in names and not names & {"COMPLETE", "PROCESSING"}:
            rejected[platform] = [f"{item.get('code', '')} {item.get('description') or item}"
                                  for e in entries for item in (e.get("errors") or [])]
    return rejected


def set_test_notes(bundle_id: str, version: str, notes_path: str, wait_minutes: int = 45) -> None:
    """Sets "What to Test" on the iOS and macOS builds with this build number once they are processed.

    Exits with REJECTED_EXIT when Apple rejected an upload after it was sent (the upload step
    itself succeeds then), so the TestFlight run shows it instead of looking green."""
    notes = open(notes_path).read().strip()[:3900] or "Improvements and fixes."
    apps = get(f"/apps?filter[bundleId]={bundle_id}&limit=1")["data"]
    if not apps:
        raise SystemExit(f"No App Store Connect app with bundle ID {bundle_id}")
    app_id = apps[0]["id"]
    pending = {"IOS", "MAC_OS"}
    rejected: dict = {}
    deadline = time.time() + wait_minutes * 60
    while pending and time.time() < deadline:
        for platform, errors in rejected_uploads(app_id, version).items():
            if platform in pending:
                rejected[platform] = errors
                pending.discard(platform)
        for platform in sorted(pending):
            builds = get(f"/builds?filter[app]={app_id}&filter[version]={version}&filter[preReleaseVersion.platform]={platform}&limit=1")["data"]
            if not builds:
                continue
            build_id = builds[0]["id"]
            existing = get(f"/builds/{build_id}/betaBuildLocalizations")["data"]
            match = next((l for l in existing if l["attributes"].get("locale") == "en-US"), existing[0] if existing else None)
            if match:
                request("PATCH", f"/betaBuildLocalizations/{match['id']}", {
                    "data": {"type": "betaBuildLocalizations", "id": match["id"], "attributes": {"whatsNew": notes}}
                })
            else:
                request("POST", "/betaBuildLocalizations", {
                    "data": {
                        "type": "betaBuildLocalizations",
                        "attributes": {"locale": "en-US", "whatsNew": notes},
                        "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
                    }
                })
            print(f"Set What to Test for {platform} build {version}", flush=True)
            pending.discard(platform)
        if pending:
            print(f"Waiting for {', '.join(sorted(pending))} build {version} to appear in App Store Connect…", flush=True)
            time.sleep(60)
    if pending:
        print(f"::warning::Build {version} for {', '.join(sorted(pending))} did not appear within {wait_minutes} min – What to Test not set.")
    if rejected:
        for platform, errors in sorted(rejected.items()):
            print(f"::error::App Store Connect rejected {platform} build {version} after the upload – it will not reach TestFlight.")
            for error in errors or ["(no details – see the email from App Store Connect)"]:
                print(f"::error::  {error}")
        sys.exit(REJECTED_EXIT)


def build_status(bundle_id: str, count: int = 12) -> None:
    """Read-only: the latest uploads and builds with their processing state (and Apple's errors, if any)."""
    apps = get(f"/apps?filter[bundleId]={bundle_id}&limit=1")["data"]
    if not apps:
        raise SystemExit(f"No App Store Connect app with bundle ID {bundle_id}")
    app_id = apps[0]["id"]
    result = get(f"/builds?filter[app]={app_id}&sort=-uploadedDate&limit={count}&include=preReleaseVersion"
                 "&fields[builds]=version,processingState,uploadedDate,expired,usesNonExemptEncryption,preReleaseVersion"
                 "&fields[preReleaseVersions]=platform,version")
    versions = {i["id"]: i["attributes"] for i in result.get("included", []) if i["type"] == "preReleaseVersions"}
    print("Builds (newest first):")
    for build in result["data"]:
        a = build["attributes"]
        pre = versions.get(((build.get("relationships") or {}).get("preReleaseVersion") or {}).get("data", {}).get("id"), {})
        print(f"  {pre.get('platform', '?'):7} {pre.get('version', '?'):6} build {a.get('version'):>4}  {a.get('processingState'):10} "
              f"uploaded {a.get('uploadedDate')}  expired={a.get('expired')}  encryption={a.get('usesNonExemptEncryption')}")
    # Uploads that never became a build (rejected while processing) only show up here.
    try:
        uploads = get(f"/apps/{app_id}/buildUploads?limit={count}")["data"]
    except SystemExit as error:
        print(f"Build uploads not available: {error}")
        return
    print("Uploads:")
    for upload in uploads:
        a = upload.get("attributes") or {}
        state = a.get("state") or {}
        print(f"  {a.get('platform', '?'):7} {a.get('cfBundleShortVersionString', '?')} ({a.get('cfBundleVersion', '?')})  "
              f"{state.get('state', '?')}  created {a.get('createdDate') or a.get('uploadedDate')}")
        for kind in ("errors", "warnings"):
            for item in state.get(kind) or []:
                print(f"      {kind[:-1]}: {item.get('code', '')} {item.get('description') or item.get('message') or item}")


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "notes" and len(sys.argv) == 5:
        set_test_notes(sys.argv[2], sys.argv[3], sys.argv[4])
    elif len(sys.argv) == 3 and sys.argv[1] == "status":
        build_status(sys.argv[2])
    elif len(sys.argv) == 3 and sys.argv[1] in ("create", "revoke"):
        if sys.argv[1] == "create":
            create(sys.argv[2])
        else:
            revoke(sys.argv[2])
    else:
        raise SystemExit(__doc__ + "\n  asc_cert.py notes <bundle_id> <build_number> <notes_file>\n  asc_cert.py status <bundle_id>")
