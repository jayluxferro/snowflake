#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/signing-helpers.sh"

XCCONFIG="$ROOT_DIR/Config/Version.xcconfig"
VERSION="${MARKETING_VERSION:-$(read_xcconfig_var MARKETING_VERSION "$XCCONFIG")}"
TEAM_ID="${DEVELOPMENT_TEAM:-$(read_xcconfig_var DEVELOPMENT_TEAM "$XCCONFIG")}"
BUNDLE_ID="${APP_BUNDLE_IDENTIFIER:-$(read_xcconfig_var APP_BUNDLE_IDENTIFIER "$XCCONFIG")}"

SIGN_MODE="${SIGN_MODE:-developer-id}"   # developer-id | app-store | adhoc
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"
APP_PATH="${APP_PATH:-$DIST_DIR/Snowflake.app}"
PKG_OUT="${PKG_OUT:-$DIST_DIR/Snowflake-${VERSION}.pkg}"

if [[ ! -d "$APP_PATH" ]]; then
  echo "[package-pkg] ERROR: $APP_PATH does not exist. Run scripts/build-app.sh first." >&2
  exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/snowflake-pkg-work.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

COMPONENT_PLIST="$WORK_DIR/component.plist"
COMPONENT_PKG="$WORK_DIR/Snowflake-component.pkg"
DIST_XML="$WORK_DIR/Distribution.xml"
RESOURCES_DIR="$WORK_DIR/resources"
mkdir -p "$RESOURCES_DIR"

# Generate component plist and force BundleIsRelocatable=false so macOS Installer
# ALWAYS installs to /Applications/Snowflake.app instead of overwriting build folders.
pkgbuild --analyze --root "$APP_PATH" "$COMPONENT_PLIST" >/dev/null 2>&1 || true

cat > "$COMPONENT_PLIST" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<array>
  <dict>
    <key>BundleHasStrictIdentifier</key>
    <true/>
    <key>BundleIsRelocatable</key>
    <false/>
    <key>BundleIsVersionChecked</key>
    <true/>
    <key>BundleOverwriteAction</key>
    <string>upgrade</string>
    <key>RootRelativeBundlePath</key>
    <string>Snowflake.app</string>
  </dict>
</array>
</plist>
PLIST

ROOT_STAGE="$WORK_DIR/root"
mkdir -p "$ROOT_STAGE"
ditto "$APP_PATH" "$ROOT_STAGE/Snowflake.app"

echo "[package-pkg] Building component package..."
pkgbuild \
  --root "$ROOT_STAGE" \
  --component-plist "$COMPONENT_PLIST" \
  --identifier "$BUNDLE_ID" \
  --version "$VERSION" \
  --install-location "/Applications" \
  "$COMPONENT_PKG" >/dev/null

# Installer Welcome & License text
cat > "$RESOURCES_DIR/welcome.html" <<HTML
<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><style>body{font-family:-apple-system,sans-serif;font-size:13px;line-height:1.5;}</style></head>
<body>
  <h2>Snowflake for Safari (${VERSION})</h2>
  <p>This installer places <strong>Snowflake.app</strong> into your <strong>/Applications</strong> folder.</p>
  <p>After installation, launch <strong>Snowflake</strong> once and enable the extension in <strong>Safari &rarr; Settings &rarr; Extensions</strong>.</p>
</body>
</html>
HTML

if [[ -f "$ROOT_DIR/src/LICENSE" ]]; then
  cp "$ROOT_DIR/src/LICENSE" "$RESOURCES_DIR/LICENSE.txt"
else
  cat > "$RESOURCES_DIR/LICENSE.txt" <<'TXT'
Snowflake WebExtension is licensed under the BSD-3-Clause License (The Tor Project).
See https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/snowflake-webext
TXT
fi

cat > "$DIST_XML" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>Snowflake for Safari</title>
  <organization>org.sperixlabs</organization>
  <domains enable_localSystem="true" enable_currentUserHome="false" enable_anywhere="false"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
  <volume-check>
    <allowed-os-versions>
      <os-version min="13.0"/>
    </allowed-os-versions>
  </volume-check>
  <welcome file="welcome.html" mime-type="text/html"/>
  <license file="LICENSE.txt" mime-type="text/plain"/>
  <choices-outline>
    <line choice="default">
      <line choice="snowflake"/>
    </line>
  </choices-outline>
  <choice id="default"/>
  <choice id="snowflake" visible="false">
    <pkg-ref id="${BUNDLE_ID}"/>
  </choice>
  <pkg-ref id="${BUNDLE_ID}" version="${VERSION}" onConclusion="none">Snowflake-component.pkg</pkg-ref>
</installer-gui-script>
XML

SIGN_ARGS=()
case "$SIGN_MODE" in
  developer-id)
    INSTALLER_ID="${INSTALLER_SIGN_IDENTITY:-$(resolve_signing_identity 'Developer ID Installer:' "$TEAM_ID" || true)}"
    if [[ -z "$INSTALLER_ID" ]]; then
      echo "[package-pkg] ERROR: No valid 'Developer ID Installer' identity found for team ${TEAM_ID}." >&2
      echo "[package-pkg] Set INSTALLER_SIGN_IDENTITY or run with SIGN_MODE=adhoc." >&2
      exit 1
    fi
    echo "[package-pkg] Signing distribution PKG with Developer ID Installer ($INSTALLER_ID)..."
    SIGN_ARGS=(--sign "$INSTALLER_ID" --timestamp)
    ;;
  app-store)
    INSTALLER_ID="${INSTALLER_SIGN_IDENTITY:-$(resolve_signing_identity '3rd Party Mac Developer Installer:' "$TEAM_ID" || true)}"
    if [[ -z "$INSTALLER_ID" ]]; then
      echo "[package-pkg] ERROR: No valid '3rd Party Mac Developer Installer' identity found for team ${TEAM_ID}." >&2
      exit 1
    fi
    echo "[package-pkg] Signing App Store PKG with 3rd Party Mac Developer Installer ($INSTALLER_ID)..."
    SIGN_ARGS=(--sign "$INSTALLER_ID")
    ;;
  adhoc|dev)
    echo "[package-pkg] Building unsigned distribution PKG (SIGN_MODE=${SIGN_MODE})..."
    ;;
  *)
    echo "[package-pkg] ERROR: Unknown SIGN_MODE='$SIGN_MODE'" >&2
    exit 1
    ;;
esac

rm -f "$PKG_OUT"
productbuild \
  --distribution "$DIST_XML" \
  --resources "$RESOURCES_DIR" \
  --package-path "$WORK_DIR" \
  "${SIGN_ARGS[@]}" \
  "$PKG_OUT" >/dev/null

if [[ "${#SIGN_ARGS[@]}" -gt 0 ]]; then
  pkgutil --check-signature "$PKG_OUT"
fi

echo "[package-pkg] SUCCESS: $PKG_OUT"
