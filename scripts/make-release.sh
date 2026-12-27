#!/bin/bash
# Assemble easy-install release zip for other oscaro users.
# Run on the PC where the kernel was built + repacked:
#   bash lineage-nethunter/scripts/build-kernel.sh
#   bash lineage-nethunter/scripts/repack-boot.sh
#   bash lineage-nethunter/scripts/make-release.sh [boot-nethunter.img]
#
# Bundles ONLY our work, complete current tree:
#   boot-nethunter.img        unpatched NetHunter kernel boot image
#   README.md                 easy-install guide (docs/EASY-INSTALL.md)
#   VERSION.txt               version / exact builds / source commit
#   DOWNLOADS.txt             official downloads + pinned sha256
#   SHA256SUMS.txt            sha256 of every file in the zip
#   lineage-nethunter/        ALL scripts (incl. patch-magisk.sh
#                             auto-Magisk, flash-boot.sh, build/repack,
#                             prepare/fix-chroot/install-chroot),
#                             ALL docs, config fragment, kernel patches
# Does NOT bundle LineageOS ROM, Magisk APK, NetHunter zip/rootfs, or
# any Magisk-patched image: users download those from official sources
# and patch boot themselves (patch-magisk.sh on PC, or Magisk app).
# See docs/EASY-INSTALL.md "Why not bundled".
set -euo pipefail
OUT_DIR="${OSCARO_OUT_DIR:-$HOME/oscaro-lineage/out}"
BOOT="${1:-$OUT_DIR/boot-nethunter.img}"
VERSION="${OSCARO_VERSION:-v1.1-lineage24-20261221}"
LINEAGE_BUILD="24.0-20261221-NIGHTLY-oscaro"
KERNEL_VER="5.4.302-qgki (LineageOS android_kernel_oneplus_sm6375 lineage-24.0)"
MAGISK_VER="v31.1"
NETHUNTER_VER="kali-2026.1 generic arm64 (minimal zip + full rootfs)"
# Exact-build oscaro boot partition image size (repack pads to stock).
BOOT_SIZE_EXPECTED=167772160
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SRC="$ROOT/lineage-nethunter"
REL_NAME="oscaro-nethunter-$VERSION"
REL="$OUT_DIR/$REL_NAME"
ZIP="$OUT_DIR/$REL_NAME.zip"

[ -f "$BOOT" ] || { echo "ERROR boot image not found: $BOOT (build+repack first)"; exit 1; }
[ -d "$SRC/scripts" ] || { echo "ERROR $SRC not found (run from repo checkout)"; exit 1; }
command -v zip >/dev/null || { echo "ERROR zip not installed"; exit 1; }
command -v sha256sum >/dev/null || { echo "ERROR sha256sum not installed"; exit 1; }

# Refuse Magisk-patched images by name AND content: a renamed patched
# image must not slip into a release other users flash for root.
case "$(basename "$BOOT")" in
  *magisk_patched*|boot-magisk.img|*magisk*.img)
    echo "ERROR refusing Magisk-patched image: users must patch their own"; exit 1;;
esac
if grep -aq "Magisk" "$BOOT"; then
  echo "ERROR boot image contains Magisk payload (already patched?): $BOOT"
  echo "Bundle the UNPATCHED boot-nethunter.img; users run patch-magisk.sh."
  exit 1
fi
# Android boot image magic + exact-build size, fail loud on wrong file.
MAGIC="$(head -c 8 "$BOOT")"
[ "$MAGIC" = "ANDROID!" ] || { echo "ERROR not an Android boot image (magic '$MAGIC'): $BOOT"; exit 1; }
BOOT_SIZE="$(stat -c %s "$BOOT")"
if [ "$BOOT_SIZE" != "$BOOT_SIZE_EXPECTED" ] && [ "${OSCARO_ALLOW_BOOT_SIZE:-0}" != "1" ]; then
  echo "ERROR boot size $BOOT_SIZE != expected $BOOT_SIZE_EXPECTED (exact build $LINEAGE_BUILD)"
  echo "Wrong/repacked-for-other-build image? Override: OSCARO_ALLOW_BOOT_SIZE=1"
  exit 1
fi

# Complete tree check: every script/doc/config/patch must be present,
# and no binaries/secrets may hide in the source tree we copy whole.
REQUIRED="
README.md
config/nethunter.fragment
docs/EASY-INSTALL.md
docs/MAGISK-NETHUNTER.md
docs/PLAN.md
docs/REPACK-FLASH.md
patches/0001-mac80211-injection.patch
patches/README.md
scripts/apply-config.sh
scripts/build-kernel.sh
scripts/check-config.sh
scripts/fetch-sources.sh
scripts/fix-chroot-space-check.sh
scripts/fix-media-scanner.sh
scripts/install-wifi-firmware.sh
scripts/flash-boot.sh
scripts/install-chroot.sh
scripts/make-release.sh
scripts/patch-magisk.sh
scripts/prepare-nethunter.sh
scripts/repack-boot.sh
"
for f in $REQUIRED; do
  [ -f "$SRC/$f" ] || { echo "ERROR missing required file: lineage-nethunter/$f"; exit 1; }
done
if find "$SRC" -type f \( -name '*.img' -o -name '*.apk' -o -name '*.zip' \
     -o -name '*.xz' -o -name '*.tar' -o -name '*.key' -o -name '*.pem' \) | grep -q .; then
  echo "ERROR binary/secret file inside lineage-nethunter/ tree, refusing to bundle:"
  find "$SRC" -type f \( -name '*.img' -o -name '*.apk' -o -name '*.zip' \
       -o -name '*.xz' -o -name '*.tar' -o -name '*.key' -o -name '*.pem' \)
  exit 1
fi

# Source commit for VERSION.txt (GPL source offer = this repo/branch).
SRC_COMMIT="${OSCARO_SRC_COMMIT:-}"
if [ -z "$SRC_COMMIT" ] && command -v git >/dev/null; then
  SRC_COMMIT="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
fi
[ -n "$SRC_COMMIT" ] || SRC_COMMIT="unknown (set OSCARO_SRC_COMMIT)"

rm -rf "$REL" "$ZIP"
mkdir -p "$REL"
cp "$BOOT" "$REL/boot-nethunter.img"
# Whole lineage-nethunter tree: all scripts, docs, config, patches.
cp -a "$SRC" "$REL/lineage-nethunter"
chmod +x "$REL"/lineage-nethunter/scripts/*.sh
cp "$SRC/docs/EASY-INSTALL.md" "$REL/README.md"

cat > "$REL/VERSION.txt" <<EOF
oscaro NetHunter release $VERSION
Device: OnePlus Nord CE 2 Lite 5G (oscaro, CPH2381/CPH2409, SM6375)
LineageOS: $LINEAGE_BUILD (Android 17) - exact build only
Kernel: $KERNEL_VER + NetHunter config/patches in lineage-nethunter/
Magisk: $MAGISK_VER (official APK, patch your own boot - not bundled)
NetHunter: $NETHUNTER_VER (official Kali - not bundled)
Source: https://github.com/mhmdeve/kali-nethunter-oscaro branch main
Source commit: $SRC_COMMIT
Boot image: boot-nethunter.img UNPATCHED, $BOOT_SIZE bytes
Verify: sha256sum -c SHA256SUMS.txt
Guide: README.md (auto-Magisk: lineage-nethunter/scripts/patch-magisk.sh)
EOF

cat > "$REL/DOWNLOADS.txt" <<'EOF'
Download these yourself from official sources only (not bundled):
1. LineageOS 24.0-20261221 oscaro (exact build; keep boot.img,
   vendor_boot.img, dtbo.img, vbmeta.img for rollback):
   https://download.lineageos.org/devices/oscaro/builds
   Install guide: https://wiki.lineageos.org/devices/oscaro/install/
   stock boot.img sha256 8144008791ad0e8e1a3ce58c81ab4e04d62cb6a2e0ff938d19c08cc78c67afe4
   stock vbmeta.img sha256 36f8f5196b48b9751581bceccf28f7de106c6227156ba3a9cae4a7c53a483cc5
2. Magisk APK v31.1 (pinned; scripts/patch-magisk.sh downloads +
   sha256-verifies it for PC auto-patching, install same APK on phone):
   https://github.com/topjohnwu/Magisk/releases/download/v31.1/Magisk-v31.1.apk
   sha256 89cefac0a318afa39fb3880c45c87b036c05bc1ebf02a7a715b7f8d7c26ac6e7
3. NetHunter generic arm64 (minimal zip + full rootfs, or full zip):
   https://old.kali.org/nethunter-images/kali-2026.1/
   kali-nethunter-2026.1-generic-arm64-minimal.zip
   sha256 ab38edc4d97acc63b4cd701028b6ee265db2094d76a0e628f985dbedc38547fe
   kali-nethunter-rootfs-full-arm64.tar.xz
   sha256 b8098fc90ed74a553592f7019a1d88dfe3c65b16c60af487b0658860554dc5aa
EOF

# Checksums for EVERY bundled file (except the sums file itself).
( cd "$REL" && find . -type f ! -name SHA256SUMS.txt -print0 \
    | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS.txt )
( cd "$REL" && sha256sum -c SHA256SUMS.txt >/dev/null ) \
  || { echo "ERROR checksum self-verify failed"; exit 1; }

# Deterministic zip: normalized mtimes, sorted entries, no extra attrs.
find "$REL" -exec touch -t 202612250000 {} +
( cd "$OUT_DIR" && find "$REL_NAME" -type f | LC_ALL=C sort \
    | zip -X -D -q "$REL_NAME.zip" -@ )
[ -f "$ZIP" ] || { echo "ERROR zip not created: $ZIP"; exit 1; }

echo "Release contents:"
( cd "$OUT_DIR" && zipinfo -1 "$REL_NAME.zip" )
sha256sum "$ZIP"
ls -lh "$ZIP"
echo "OK release zip: $ZIP"
echo "Upload to GitHub Release of kali-nethunter-oscaro (branch main source = GPL kernel source offer)."
echo "Users: unzip, sha256sum -c SHA256SUMS.txt, follow README.md"
echo "       (auto-Magisk: OSCARO_OUT_DIR=\$PWD bash lineage-nethunter/scripts/patch-magisk.sh boot-nethunter.img)"
