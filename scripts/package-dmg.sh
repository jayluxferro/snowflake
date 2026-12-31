#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/signing-helpers.sh"

XCCONFIG="$ROOT_DIR/Config/Version.xcconfig"
VERSION="${MARKETING_VERSION:-$(read_xcconfig_var MARKETING_VERSION "$XCCONFIG")}"
TEAM_ID="${DEVELOPMENT_TEAM:-$(read_xcconfig_var DEVELOPMENT_TEAM "$XCCONFIG")}"

SIGN_MODE="${SIGN_MODE:-developer-id}"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"
APP_PATH="${APP_PATH:-$DIST_DIR/Snowflake.app}"
DMG_OUT="${DMG_OUT:-$DIST_DIR/Snowflake-${VERSION}.dmg}"
VOL_NAME="${VOL_NAME:-Snowflake}"

if [[ ! -d "$APP_PATH" ]]; then
  echo "[package-dmg] ERROR: $APP_PATH does not exist. Run scripts/build-app.sh first." >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/snowflake-dmg-stage.XXXXXX")"
RW_DMG="$(mktemp -u "${TMPDIR:-/tmp}/snowflake-rw.XXXXXX").dmg"
MOUNT_POINT=""

cleanup() {
  if [[ -n "$MOUNT_POINT" && -d "$MOUNT_POINT" ]]; then
    hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
  fi
  rm -rf "$STAGE_DIR" "$RW_DMG"
}
trap cleanup EXIT

echo "[package-dmg] Staging DMG contents..."
ditto "$APP_PATH" "$STAGE_DIR/Snowflake.app"
ln -s /Applications "$STAGE_DIR/Applications"

# Copy app icon as volume icon if present
APP_ICNS="$APP_PATH/Contents/Resources/AppIcon.icns"
if [[ -f "$APP_ICNS" ]]; then
  cp "$APP_ICNS" "$STAGE_DIR/.VolumeIcon.icns"
fi

# Estimate size with comfortable headroom (at least 40 MB)
STAGE_KB="$(du -sk "$STAGE_DIR" | awk '{print $1}')"
DMG_MB="$(( (STAGE_KB / 1024) + 32 ))"
if (( DMG_MB < 40 )); then
  DMG_MB=40
fi

echo "[package-dmg] Creating read-write disk image (${DMG_MB}MB)..."
hdiutil create \
  -srcfolder "$STAGE_DIR" \
  -volname "$VOL_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size "${DMG_MB}m" \
  "$RW_DMG" >/dev/null

# Attach to mark custom volume icon attribute cleanly (no Finder UI popups required).
ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen -nobrowse "$RW_DMG")"
MOUNT_POINT="$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [[ -n "$MOUNT_POINT" && -f "$MOUNT_POINT/.VolumeIcon.icns" ]]; then
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -c icnC "$MOUNT_POINT/.VolumeIcon.icns" || true
    SetFile -a C "$MOUNT_POINT" || true
  fi
fi

sync
hdiutil detach "$MOUNT_POINT" -quiet
MOUNT_POINT=""

echo "[package-dmg] Compressing DMG to UDZO: $DMG_OUT"
rm -f "$DMG_OUT"
hdiutil convert "$RW_DMG" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -o "$DMG_OUT" >/dev/null

if [[ "$SIGN_MODE" != "adhoc" ]]; then
  case "$SIGN_MODE" in
    developer-id)
      IDENTITY="${APP_SIGN_IDENTITY:-$(resolve_signing_identity 'Developer ID Application:' "$TEAM_ID" || true)}"
      ;;
    dev)
      IDENTITY="${APP_SIGN_IDENTITY:-$(resolve_signing_identity 'Apple Development:' || true)}"
      ;;
    app-store)
      IDENTITY="${APP_SIGN_IDENTITY:-$(resolve_signing_identity 'Apple Distribution:' "$TEAM_ID" || true)}"
      ;;
    *)
      IDENTITY=""
      ;;
  esac

  if [[ -n "$IDENTITY" ]]; then
    echo "[package-dmg] Signing DMG with identity $IDENTITY..."
    codesign --force --sign "$IDENTITY" --timestamp "$DMG_OUT"
    codesign --verify --verbose=2 "$DMG_OUT"
  else
    echo "[package-dmg] WARNING: No signing identity found for SIGN_MODE=${SIGN_MODE}; leaving DMG unsigned." >&2
  fi
fi

hdiutil verify "$DMG_OUT" >/dev/null
echo "[package-dmg] SUCCESS: $DMG_OUT"
