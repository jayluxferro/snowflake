#!/usr/bin/env python3
"""Check App Store Connect review status for Snowflake (app ID 1597501940)."""

import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

APP_ID = os.environ.get("SNOWFLAKE_ASC_APP_ID", "1597501940")
VERSION_ID = os.environ.get("SNOWFLAKE_ASC_VERSION_ID", "2f46f915-d7a9-4be3-b0a2-75f97a369b1a")
SUBMISSION_ID = os.environ.get("SNOWFLAKE_ASC_SUBMISSION_ID", "a08f4ff9-a3cb-40ca-b828-d90bfbb41db9")


def load_env(var: str) -> str:
    val = os.environ.get(var, "").strip()
    if val:
        return val
    for flag in ("-lc", "-ic"):
        try:
            out = subprocess.check_output(
                ["zsh", flag, f'printf "%s" "${var}"'],
                text=True,
                stderr=subprocess.DEVNULL,
            ).strip()
            if out:
                return out
        except subprocess.CalledProcessError:
            pass
    return ""


def make_jwt() -> str:
    issuer = load_env("APPSTORE_CONNECT_ISSUER_ID")
    key_id = load_env("APPSTORE_CONNECT_KEY_ID")
    key_raw = load_env("APPSTORE_CONNECT_KEY")
    if not (issuer and key_id and key_raw):
        raise SystemExit("Missing APPSTORE_CONNECT_ISSUER_ID / KEY_ID / KEY")

    if os.path.isfile(key_raw):
        pem = open(key_raw, "r", encoding="utf-8").read()
    elif "BEGIN PRIVATE KEY" in key_raw:
        pem = key_raw.replace("\\n", "\n")
    else:
        pem = base64.b64decode(key_raw).decode("utf-8")

    def b64url(b: bytes) -> str:
        return base64.urlsafe_b64encode(b).rstrip(b"=").decode("ascii")

    header = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}, separators=(",", ":")).encode())
    now = int(time.time())
    payload = b64url(json.dumps({"iss": issuer, "iat": now - 10, "exp": now + 600, "aud": "appstoreconnect-v1"}, separators=(",", ":")).encode())
    signing_input = f"{header}.{payload}".encode()

    with tempfile.NamedTemporaryFile("w", suffix=".p8", delete=False) as tf:
        tf.write(pem)
        key_path = tf.name

    try:
        der = subprocess.check_output(["openssl", "dgst", "-sha256", "-sign", key_path], input=signing_input)
    finally:
        os.unlink(key_path)

    idx = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    rl = der[idx + 1]
    r = der[idx + 2 : idx + 2 + rl]
    idx += 2 + rl
    sl = der[idx + 1]
    s = der[idx + 2 : idx + 2 + sl]
    raw_sig = r.lstrip(b"\x00").rjust(32, b"\x00") + s.lstrip(b"\x00").rjust(32, b"\x00")
    return f"{header}.{payload}.{b64url(raw_sig)}"


def asc_get(token: str, path: str) -> dict:
    req = urllib.request.Request(
        f"https://api.appstoreconnect.apple.com{path}",
        headers={"Authorization": f"Bearer {token}", "Accept": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main() -> int:
    token = make_jwt()
    ver = asc_get(token, f"/v1/appStoreVersions/{VERSION_ID}")["data"]["attributes"]
    sub = asc_get(token, f"/v1/reviewSubmissions/{SUBMISSION_ID}")["data"]["attributes"]

    state = ver.get("appStoreState")
    sub_state = sub.get("state")
    result = {
        "appId": APP_ID,
        "version": ver.get("versionString"),
        "appStoreState": state,
        "reviewSubmissionState": sub_state,
        "submittedDate": sub.get("submittedDate"),
        "done": state not in ("WAITING_FOR_REVIEW", "IN_REVIEW", "PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW"),
    }
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
