#!/usr/bin/env bash
set -euo pipefail

# Notarize and staple a signed .dmg, .pkg, or .app with Apple's notarytool.
#
# Usage:
#   NOTARY_PROFILE=snowflake-notary ./scripts/notarize.sh dist/Snowflake-2.4.0.dmg
#   APPLE_ID=... APPLE_TEAM_ID=3Y37VQ6H2R APPLE_APP_PASSWORD=... ./scripts/notarize.sh dist/Snowflake-2.4.0.pkg

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <path-to-.dmg|.pkg|.app> [...]" >&2
  exit 1
fi

AUTH_ARGS=()
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  AUTH_ARGS=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_PASSWORD:-}" ]]; then
  AUTH_ARGS=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD")
else
  cat >&2 <<'EOF'
[notarize] ERROR: Missing notarization credentials.
Configure a keychain profile once:
  xcrun notarytool store-credentials snowflake-notary \
    --apple-id "<apple-id>" --team-id "3Y37VQ6H2R" --password "<app-specific-password>"
Then run:
  NOTARY_PROFILE=snowflake-notary ./scripts/notarize.sh dist/Snowflake-*.dmg dist/Snowflake-*.pkg
EOF
  exit 1
fi

for TARGET in "$@"; do
  if [[ ! -e "$TARGET" ]]; then
    echo "[notarize] ERROR: Target not found: $TARGET" >&2
    exit 1
  fi

  SUBMIT_PATH="$TARGET"
  TMP_ZIP=""

  if [[ -d "$TARGET" && "$TARGET" == *.app ]]; then
    TMP_ZIP="$(mktemp -u "${TMPDIR:-/tmp}/snowflake-notary.XXXXXX").zip"
    echo "[notarize] Zipping $TARGET for submission..."
    ditto -c -k --keepParent "$TARGET" "$TMP_ZIP"
    SUBMIT_PATH="$TMP_ZIP"
  fi

  echo "[notarize] Submitting $SUBMIT_PATH to Apple notary service..."
  xcrun notarytool submit "$SUBMIT_PATH" "${AUTH_ARGS[@]}" --wait

  if [[ -n "$TMP_ZIP" ]]; then
    rm -f "$TMP_ZIP"
  fi

  echo "[notarize] Stapling notarization ticket to $TARGET..."
  xcrun stapler staple "$TARGET"
  xcrun stapler validate "$TARGET"
  echo "[notarize] SUCCESS: Notarized & stapled $TARGET"
done
