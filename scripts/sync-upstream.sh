#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${SNOWFLAKE_SRC_DIR:-$ROOT_DIR/src}"
REPO_URL="${SNOWFLAKE_REPO_URL:-https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/snowflake-webext.git}"
REF="${SNOWFLAKE_REF:-main}"

if [[ -d "$SRC_DIR/.git" ]]; then
  echo "[sync] Updating existing snowflake-webext checkout in $SRC_DIR (ref: $REF)..."
  git -C "$SRC_DIR" fetch --tags --prune origin
  if git -C "$SRC_DIR" rev-parse --verify "origin/$REF" >/dev/null 2>&1; then
    git -C "$SRC_DIR" checkout -q "$REF"
    git -C "$SRC_DIR" reset --hard "origin/$REF"
  else
    git -C "$SRC_DIR" checkout -q "$REF"
  fi
else
  echo "[sync] Cloning snowflake-webext into $SRC_DIR..."
  rm -rf "$SRC_DIR"
  git clone "$REPO_URL" "$SRC_DIR"
  if [[ "$REF" != "main" ]]; then
    git -C "$SRC_DIR" checkout -q "$REF"
  fi
fi

echo "[sync] Updating translation submodule inside $SRC_DIR..."
git -C "$SRC_DIR" submodule sync --recursive
git -C "$SRC_DIR" submodule update --init --recursive -- translation

COMMIT="$(git -C "$SRC_DIR" rev-parse --short HEAD)"
PKG_VER="$(node -e "console.log(require('$SRC_DIR/package.json').version)")"
echo "[sync] Ready: snowflake-webext v${PKG_VER} (${COMMIT})"
