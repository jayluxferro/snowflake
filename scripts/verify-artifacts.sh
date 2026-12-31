#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/signing-helpers.sh"

XCCONFIG="$ROOT_DIR/Config/Version.xcconfig"
VERSION="${MARKETING_VERSION:-$(read_xcconfig_var MARKETING_VERSION "$XCCONFIG")}"
SIGN_MODE="${SIGN_MODE:-developer-id}"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"

APP_PATH="$DIST_DIR/Snowflake.app"
APPEX_PATH="$APP_PATH/Contents/PlugIns/Snowflake Extension.appex"
DMG_PATH="$DIST_DIR/Snowflake-${VERSION}.dmg"
PKG_PATH="$DIST_DIR/Snowflake-${VERSION}.pkg"
ZIP_PATH="$DIST_DIR/Snowflake-${VERSION}.zip"

fail() {
  echo "[verify] FAIL: $1" >&2
  exit 1
}

echo "=== Verifying Snowflake v${VERSION} artifacts (SIGN_MODE=${SIGN_MODE}) ==="

[[ -d "$APP_PATH" ]] || fail "Missing $APP_PATH"
[[ -d "$APPEX_PATH" ]] || fail "Missing embedded $APPEX_PATH"

# 1. Verify Universal architectures
APP_ARCHS="$(lipo -archs "$APP_PATH/Contents/MacOS/Snowflake")"
EXT_ARCHS="$(lipo -archs "$APPEX_PATH/Contents/MacOS/Snowflake Extension")"
echo "[verify] App architectures:       $APP_ARCHS"
echo "[verify] Extension architectures: $EXT_ARCHS"
[[ "$APP_ARCHS" == *"arm64"* ]] || fail "App missing arm64 slice"
[[ "$EXT_ARCHS" == *"arm64"* ]] || fail "Extension missing arm64 slice"

# 2. Verify strict deep code signature + hardened runtime + sandbox entitlements
echo "[verify] Checking strict code signatures..."
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

APP_CS_INFO="$(codesign -dvv "$APP_PATH" 2>&1)"
EXT_CS_INFO="$(codesign -dvv "$APPEX_PATH" 2>&1)"

if [[ "$SIGN_MODE" == "developer-id" ]]; then
  grep -q "Authority=Developer ID Application:" <<< "$APP_CS_INFO" || fail "App not signed with Developer ID Application"
  grep -q "Authority=Developer ID Application:" <<< "$EXT_CS_INFO" || fail "Extension not signed with Developer ID Application"
  grep -q "flags=.*runtime" <<< "$APP_CS_INFO" || fail "App missing Hardened Runtime flag"
  grep -q "flags=.*runtime" <<< "$EXT_CS_INFO" || fail "Extension missing Hardened Runtime flag"
  grep -q "Timestamp=" <<< "$APP_CS_INFO" || fail "App missing secure timestamp"
  grep -q "Timestamp=" <<< "$EXT_CS_INFO" || fail "Extension missing secure timestamp"
fi

APP_ENT="$(codesign -d --entitlements - --xml "$APP_PATH" 2>/dev/null)"
EXT_ENT="$(codesign -d --entitlements - --xml "$APPEX_PATH" 2>/dev/null)"
grep -q "com.apple.security.app-sandbox" <<< "$APP_ENT" || fail "App missing app-sandbox entitlement"
grep -q "com.apple.security.app-sandbox" <<< "$EXT_ENT" || fail "Extension missing app-sandbox entitlement"

# 3. Verify bundled Safari WebExtension resources inside .appex
RES_DIR="$APPEX_PATH/Contents/Resources"
for f in \
  manifest.json \
  snowflake.js \
  embed.html \
  embed.css \
  embed.js \
  popup.js \
  consent.html \
  consent.js \
  index.js \
  index.css \
  bootstrap.css \
  assets/toolbar-on-48.png \
  assets/toolbar-on-96.png \
  assets/toolbar-off-48.png \
  assets/toolbar-running-48.png \
  _locales/en_US/messages.json
do
  [[ -f "$RES_DIR/$f" ]] || fail "Missing bundled resource: $RES_DIR/$f"
done

# Validate JS syntax and zero unreplaced macros in the final built .appex
for js in "$RES_DIR"/*.js; do
  node --check "$js" || fail "JS syntax error in $js"
  if grep -Eq '\b(USE_V3_MANIFEST|USE_V3_INIT|USE_V3_POPUP_INIT|SUPPORTS_WEBEXT_OPTIONAL_BACKGROUND_PERMISSION)\b' "$js"; then
    fail "Unreplaced build macro in $js"
  fi
done

LOCALE_COUNT="$(find "$RES_DIR/_locales" -name messages.json | wc -l | tr -d ' ')"
echo "[verify] Bundled locales verified: $LOCALE_COUNT"

# 4. Verify DMG if present
if [[ -f "$DMG_PATH" ]]; then
  echo "[verify] Checking DMG: $DMG_PATH"
  hdiutil verify "$DMG_PATH" >/dev/null
  if [[ "$SIGN_MODE" == "developer-id" ]]; then
    codesign --verify --verbose=2 "$DMG_PATH"
  fi
fi

# 5. Verify PKG if present
if [[ -f "$PKG_PATH" ]]; then
  echo "[verify] Checking PKG: $PKG_PATH"
  if [[ "$SIGN_MODE" == "developer-id" || "$SIGN_MODE" == "app-store" ]]; then
    PKG_SIG="$(pkgutil --check-signature "$PKG_PATH")"
    echo "$PKG_SIG"
    grep -q "Status: signed by a developer certificate issued by Apple for distribution" <<< "$PKG_SIG" \
      || fail "PKG is not signed with an Apple distribution installer certificate"
  fi
fi

# 6. Write SHA-256 checksums for all release archives
CHECKSUM_FILES=()
for f in "$ZIP_PATH" "$DMG_PATH" "$PKG_PATH"; do
  [[ -f "$f" ]] && CHECKSUM_FILES+=("$(basename "$f")")
done
if (( ${#CHECKSUM_FILES[@]} > 0 )); then
  (cd "$DIST_DIR" && shasum -a 256 "${CHECKSUM_FILES[@]}" > SHA256SUMS.txt)
  echo "[verify] Wrote $DIST_DIR/SHA256SUMS.txt:"
  cat "$DIST_DIR/SHA256SUMS.txt"
fi

echo "=== ALL ARTIFACT VERIFICATIONS PASSED ==="
