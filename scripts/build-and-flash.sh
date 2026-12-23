#!/usr/bin/env bash
# Build M5.14 natively, then flash slot A (boot only by default).
#   bash scripts/build-and-flash.sh              # INCREMENTAL build (default, no clean) + flash boot_a
#   bash scripts/build-and-flash.sh --clean      # clean build (wipe src/out) + flash
#   bash scripts/build-and-flash.sh --build-only
#   bash scripts/build-and-flash.sh --flash-only # flash existing out/ or zip imgs
#   bash scripts/build-and-flash.sh --userdata   # also flash userdata (ERASES, confirm in flash.sh)
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
BUILD=1; FLASH=1; FLASH_ARGS=(); BUILD_ARGS=(--skip-setup)
for a in "$@"; do case "$a" in
  --build-only) FLASH=0 ;;
  --flash-only) BUILD=0 ;;
  --userdata|--yes) FLASH_ARGS+=("$a") ;;
  --clean) BUILD_ARGS+=(--clean) ;;
  -h|--help) sed -n '2,7p' "$0"; exit 0 ;;
  *) echo "unknown option: $a" >&2; exit 2 ;;
esac; done
[ "$BUILD" = 1 ] && bash "$REPO/scripts/setup-and-build.sh" "${BUILD_ARGS[@]}"
[ "$FLASH" = 1 ] && bash "$REPO/scripts/flash.sh" "${FLASH_ARGS[@]}"
echo "build-and-flash done"
