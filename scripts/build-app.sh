#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/signing-helpers.sh"

XCCONFIG="$ROOT_DIR/Config/Version.xcconfig"
VERSION="${MARKETING_VERSION:-$(read_xcconfig_var MARKETING_VERSION "$XCCONFIG")}"
BUILD_NUM="${CURRENT_PROJECT_VERSION:-$(read_xcconfig_var CURRENT_PROJECT_VERSION "$XCCONFIG")}"
TEAM_ID="${DEVELOPMENT_TEAM:-$(read_xcconfig_var DEVELOPMENT_TEAM "$XCCONFIG")}"

SIGN_MODE="${SIGN_MODE:-developer-id}"   # developer-id | dev | app-store | adhoc
ARCHS="${ARCHS:-arm64 x86_64}"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"
DERIVED_DATA="${DERIVED_DATA:-$ROOT_DIR/tmp/DerivedDataRelease}"
APP_OUT="$DIST_DIR/Snowflake.app"
ZIP_OUT="$DIST_DIR/Snowflake-${VERSION}.zip"

# Ensure WebExtension resources exist
if [[ ! -f "$ROOT_DIR/SafariApp/Extension/Resources/manifest.json" ]]; then
  echo "[build-app] Extension resources missing; running scripts/build-webext.mjs..."
  node "$ROOT_DIR/scripts/build-webext.mjs"
fi

# Ensure Xcode project is up to date
echo "[build-app] Generating Snowflake.xcodeproj via XcodeGen..."
(cd "$ROOT_DIR" && xcodegen generate --quiet)

# Determine signing identity
IDENTITY=""
TIMESTAMP_FLAG="--timestamp"
RUNTIME_FLAGS=(--options runtime)

case "$SIGN_MODE" in
  developer-id)
    IDENTITY="${APP_SIGN_IDENTITY:-$(resolve_signing_identity 'Developer ID Application:' "$TEAM_ID" || true)}"
    if [[ -z "$IDENTITY" ]]; then
      echo "[build-app] ERROR: No valid 'Developer ID Application' identity found for team ${TEAM_ID}." >&2
      echo "[build-app] Set APP_SIGN_IDENTITY or run with SIGN_MODE=dev or SIGN_MODE=adhoc." >&2
      exit 1
    fi
    ;;
  dev)
    IDENTITY="${APP_SIGN_IDENTITY:-$(resolve_signing_identity 'Apple Development:' || true)}"
    if [[ -z "$IDENTITY" ]]; then
      echo "[build-app] ERROR: No valid 'Apple Development' identity found." >&2
      exit 1
    fi
    ;;
  app-store)
    IDENTITY="${APP_SIGN_IDENTITY:-$(resolve_signing_identity 'Apple Distribution:' "$TEAM_ID" || true)}"
    if [[ -z "$IDENTITY" ]]; then
      echo "[build-app] ERROR: No valid 'Apple Distribution' identity found for team ${TEAM_ID}." >&2
      exit 1
    fi
    ;;
  adhoc)
    IDENTITY="-"
    TIMESTAMP_FLAG="--timestamp=none"
    RUNTIME_FLAGS=()
    ;;
  *)
    echo "[build-app] ERROR: Unknown SIGN_MODE='$SIGN_MODE' (use developer-id | dev | app-store | adhoc)" >&2
    exit 1
    ;;
esac

echo "[build-app] Building Snowflake v${VERSION} (${BUILD_NUM}) | archs: ${ARCHS} | mode: ${SIGN_MODE}"

rm -rf "$DERIVED_DATA"
mkdir -p "$DIST_DIR"

# Build unsigned first so we control exact nested signing order, entitlements, hardened runtime, and timestamp.
xcodebuild \
  -project "$ROOT_DIR/Snowflake.xcodeproj" \
  -scheme Snowflake \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS="$ARCHS" \
  ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUM" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  clean build

BUILT_APP="$DERIVED_DATA/Build/Products/Release/Snowflake.app"
if [[ ! -d "$BUILT_APP" ]]; then
  echo "[build-app] ERROR: Expected built app at $BUILT_APP" >&2
  exit 1
fi

rm -rf "$APP_OUT"
ditto "$BUILT_APP" "$APP_OUT"

# Unregister and remove the intermediate DerivedData app so PlugInKit never sees duplicate copies.
pluginkit -r "$BUILT_APP/Contents/PlugIns/Snowflake Extension.appex" >/dev/null 2>&1 || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$BUILT_APP" >/dev/null 2>&1 || true
rm -rf "$DERIVED_DATA"

# Strip any extended attributes / Finder metadata before signing.
/usr/bin/xattr -cr "$APP_OUT"

APPEX_PATH="$APP_OUT/Contents/PlugIns/Snowflake Extension.appex"
APP_ENTITLEMENTS="$ROOT_DIR/SafariApp/App/Snowflake.entitlements"
EXT_ENTITLEMENTS="$ROOT_DIR/SafariApp/Extension/SnowflakeExtension.entitlements"

echo "[build-app] Signing embedded Safari Web Extension: $APPEX_PATH"
codesign \
  --force \
  --sign "$IDENTITY" \
  "${RUNTIME_FLAGS[@]}" \
  "$TIMESTAMP_FLAG" \
  --entitlements "$EXT_ENTITLEMENTS" \
  --generate-entitlement-der \
  "$APPEX_PATH"

echo "[build-app] Signing host application: $APP_OUT"
codesign \
  --force \
  --sign "$IDENTITY" \
  "${RUNTIME_FLAGS[@]}" \
  "$TIMESTAMP_FLAG" \
  --entitlements "$APP_ENTITLEMENTS" \
  --generate-entitlement-der \
  "$APP_OUT"

echo "[build-app] Verifying signature..."
codesign --verify --deep --strict --verbose=2 "$APP_OUT"

echo "[build-app] Creating notarization-ready ZIP: $ZIP_OUT"
rm -f "$ZIP_OUT"
ditto -c -k --keepParent "$APP_OUT" "$ZIP_OUT"

echo "[build-app] SUCCESS: $APP_OUT"
