#!/bin/bash
# L4 prepare: download+verify official Kali generic-arm64-minimal zip
# (apps/scripts/minimal chroot), reuse Hamza's existing full rootfs
# tarball instead of 2.3GiB generic-full zip, push all to phone.
# Flashes nothing. See docs/MAGISK-NETHUNTER.md.
set -euo pipefail
ROOTFS="${1:-$HOME/kali-nethunter-rootfs-full-arm64.tar.xz}"
OUT_DIR="${OSCARO_OUT_DIR:-$HOME/oscaro-lineage/out}"
ZIP="kali-nethunter-2026.1-generic-arm64-minimal.zip"
ZIP_SHA256="ab38edc4d97acc63b4cd701028b6ee265db2094d76a0e628f985dbedc38547fe"
ROOTFS_SHA256_2026_1="b8098fc90ed74a553592f7019a1d88dfe3c65b16c60af487b0658860554dc5aa"
BASE="https://old.kali.org/nethunter-images/kali-2026.1"
mkdir -p "$OUT_DIR"
[ -f "$ROOTFS" ] || { echo "ERROR rootfs not found: $ROOTFS"; echo "usage: $0 /path/to/kali-nethunter-rootfs-full-arm64.tar.xz"; exit 1; }
[ -f "$OUT_DIR/boot-nethunter.img" ] || { echo "ERROR $OUT_DIR/boot-nethunter.img missing (run repack-boot.sh)"; exit 1; }
if echo "$ROOTFS_SHA256_2026_1  $ROOTFS" | sha256sum -c - >/dev/null 2>&1; then
  echo "rootfs = official 2026.1 full arm64, sha256 OK"
else
  echo "WARN rootfs sha256 != 2026.1 pinned (other Kali version?) — continuing, not re-downloading:"
  sha256sum "$ROOTFS"
fi
if [ -f "$OUT_DIR/$ZIP" ] && echo "$ZIP_SHA256  $OUT_DIR/$ZIP" | sha256sum -c - >/dev/null 2>&1; then
  echo "$ZIP already present, sha256 OK"
else
  echo "downloading $BASE/$ZIP (321.5 MiB)"
  curl -fL "$BASE/$ZIP" -o "$OUT_DIR/$ZIP.tmp"
  echo "$ZIP_SHA256  $OUT_DIR/$ZIP.tmp" | sha256sum -c - || { echo "ERROR sha256 mismatch, refusing"; rm -f "$OUT_DIR/$ZIP.tmp"; exit 1; }
  mv "$OUT_DIR/$ZIP.tmp" "$OUT_DIR/$ZIP"
  echo "$ZIP sha256 OK"
fi
command -v adb >/dev/null || { echo "ERROR adb not found"; exit 1; }
adb wait-for-device
echo "phone: $(adb shell getprop ro.lineage.version | tr -d '\r') kernel: $(adb shell uname -r | tr -d '\r')"
adb shell df /data | tail -1
adb push "$OUT_DIR/$ZIP" /sdcard/Download/
adb push "$ROOTFS" /sdcard/Download/kalifs-full.tar.xz
adb push "$OUT_DIR/boot-nethunter.img" /sdcard/Download/
echo "OK pushed to Download/: $ZIP kalifs-full.tar.xz boot-nethunter.img"
echo "Next: install Magisk APK (github.com/topjohnwu/Magisk/releases only),"
echo "patch Download/boot-nethunter.img in Magisk, see docs/MAGISK-NETHUNTER.md"
