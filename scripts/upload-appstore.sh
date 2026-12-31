#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/signing-helpers.sh"

XCCONFIG="$ROOT_DIR/Config/Version.xcconfig"
VERSION="${MARKETING_VERSION:-$(read_xcconfig_var MARKETING_VERSION "$XCCONFIG")}"
BUILD_NUM="${CURRENT_PROJECT_VERSION:-$(read_xcconfig_var CURRENT_PROJECT_VERSION "$XCCONFIG")}"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"
ARCHIVE_PATH="$DIST_DIR/Snowflake-${VERSION}.xcarchive"
EXPORT_PATH="$DIST_DIR/appstore-upload"
EXPORT_PLIST="$ROOT_DIR/Config/ExportOptions-AppStore.plist"

echo "[appstore] Building WebExtension and regenerating Snowflake.xcodeproj..."
node "$ROOT_DIR/scripts/build-webext.mjs"
(cd "$ROOT_DIR" && xcodegen generate --quiet)

rm -rf "$ARCHIVE_PATH" "$EXPORT_PATH"
mkdir -p "$DIST_DIR"

echo "[appstore] Archiving Universal Snowflake v${VERSION} (${BUILD_NUM}) for Mac App Store..."
xcodebuild \
  -project "$ROOT_DIR/Snowflake.xcodeproj" \
  -scheme Snowflake \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -archivePath "$ARCHIVE_PATH" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUM" \
  ONLY_ACTIVE_ARCH=NO \
  -allowProvisioningUpdates \
  clean archive

echo "[appstore] Validating and uploading archive to App Store Connect..."
xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist "$EXPORT_PLIST" \
  -exportPath "$EXPORT_PATH" \
  -allowProvisioningUpdates

echo "[appstore] SUCCESS: Uploaded Snowflake v${VERSION} (${BUILD_NUM}) to App Store Connect."
