#!/usr/bin/env bash
# Build M5.14 natively, then flash slot A (boot only by default).
#   bash scripts/build-and-flash.sh              # build + flash boot_a
#   bash scripts/build-and-flash.sh --build-only
#   bash scripts/build-and-flash.sh --flash-only # flash existing out/ or zip imgs
#   bash scripts/build-and-flash.sh --userdata   # also flash userdata (ERASES, confirm in flash.sh)
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
BUILD=1; FLASH=1; FLASH_ARGS=()
for a in "$@"; do case "$a" in
  --build-only) FLASH=0 ;;
  --flash-only) BUILD=0 ;;
  --userdata|--yes) FLASH_ARGS+=("$a") ;;
  -h|--help) sed -n '2,7p' "$0"; exit 0 ;;
  *) echo "unknown option: $a" >&2; exit 2 ;;
esac; done
[ "$BUILD" = 1 ] && bash "$REPO/scripts/setup-and-build.sh" --skip-setup
[ "$FLASH" = 1 ] && bash "$REPO/scripts/flash.sh" "${FLASH_ARGS[@]}"
echo "build-and-flash done"
