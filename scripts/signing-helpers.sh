#!/usr/bin/env bash
# Shared signing identity and version helpers for Snowflake macOS builds.

read_xcconfig_var() {
  local key="$1"
  local file="$2"
  awk -F'=' -v k="$key" '
    $1 ~ "^[[:space:]]*" k "[[:space:]]*$" {
      val=$2
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
      print val
      exit
    }
  ' "$file"
}

# Resolve the newest valid (non-revoked, non-expired) certificate SHA-1 hash matching
# a given identity prefix (e.g. "Developer ID Application:", "Developer ID Installer:")
# and optional Team ID. Avoids codesign/productbuild ambiguity when multiple certs share a CN.
resolve_signing_identity() {
  local prefix="$1"
  local team_id="${2:-}"

  python3 - "$prefix" "$team_id" <<'PY'
import datetime
import re
import subprocess
import sys

prefix = sys.argv[1]
team_id = sys.argv[2]

out = subprocess.check_output(["security", "find-identity", "-v"], text=True, stderr=subprocess.DEVNULL)
candidates = []
for line in out.splitlines():
    m = re.match(r'\s*\d+\)\s+([0-9A-F]{40})\s+"([^"]+)"(?:\s+\(([^)]+)\))?', line)
    if not m:
        continue
    sha1, name, status = m.group(1), m.group(2), m.group(3) or ""
    if status:
        # Skip revoked / expired / invalid identities
        continue
    if not name.startswith(prefix):
        continue
    if team_id and f"({team_id})" not in name:
        continue
    candidates.append((sha1, name))

if not candidates:
    sys.exit(1)

if len(candidates) == 1:
    print(candidates[0][0])
    sys.exit(0)

# Pick the newest certificate by notBefore date so duplicate CNs never fail signing.
pem_dump = subprocess.check_output(
    ["security", "find-certificate", "-a", "-Z", "-p", "-c", prefix.rstrip(":")],
    text=True,
    stderr=subprocess.DEVNULL,
)

# Parse SHA-1 -> PEM blocks
cert_pems = {}
current_sha = None
in_pem = False
pem_lines = []
for line in pem_dump.splitlines():
    m = re.match(r'^SHA-1 hash:\s*([0-9A-F]{40})', line)
    if m:
        current_sha = m.group(1)
        in_pem = False
        pem_lines = []
    elif "-----BEGIN CERTIFICATE-----" in line:
        in_pem = True
        pem_lines = [line]
    elif "-----END CERTIFICATE-----" in line and in_pem:
        pem_lines.append(line)
        if current_sha:
            cert_pems[current_sha] = "\n".join(pem_lines) + "\n"
        in_pem = False
    elif in_pem:
        pem_lines.append(line)

def parse_not_before(sha1):
    pem = cert_pems.get(sha1)
    if not pem:
        return datetime.datetime.min
    p = subprocess.run(
        ["openssl", "x509", "-noout", "-startdate"],
        input=pem,
        text=True,
        capture_output=True,
        check=True,
    )
    # notBefore=Apr  1 23:04:27 2026 GMT
    raw = p.stdout.strip().split("=", 1)[-1].strip()
    return datetime.datetime.strptime(raw, "%b %d %H:%M:%S %Y %Z")

candidates.sort(key=lambda item: parse_not_before(item[0]), reverse=True)
print(candidates[0][0])
PY
}
