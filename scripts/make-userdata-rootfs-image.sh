#!/bin/bash
# Build ext4 Kali rootfs image from tar Hamza already has. No download.
# Usage: bash make-userdata-rootfs-image.sh kali-oscaro-m4-rootfs.tar.gz [size]
# Default size 16G (sparse file; grow later in Kali: resize2fs /dev/disk/by-partlabel/userdata)
set -euo pipefail
TAR="${1:?usage: $0 kali-rootfs.tar.gz [16G]}"
SIZE="${2:-16G}"
OUT="userdata-kali-m4.2.img"
[ -f "$TAR" ] || { echo "tar not found: $TAR"; exit 1; }
command -v mke2fs >/dev/null || { echo "install e2fsprogs"; exit 1; }
TMP="$(mktemp -d -p .)"; trap 'rm -rf "$TMP"' EXIT
echo "Extracting $TAR ..."
tar -xzf "$TAR" -C "$TMP"
[ -f "$TMP/etc/oscaro-rootfs" ] || { echo "ERROR: no etc/oscaro-rootfs marker - wrong tar?"; exit 1; }
[ -x "$TMP/usr/lib/systemd/systemd" ] || { echo "ERROR: no systemd in tar"; exit 1; }
# Fix 2770 traverse bug from M4 tar
chmod 755 "$TMP" "$TMP/etc" "$TMP/usr" 2>/dev/null || true
chmod g-s "$TMP" "$TMP/etc" "$TMP/usr" 2>/dev/null || true
printf '/dev/disk/by-partlabel/userdata / ext4 defaults,noatime 0 1\n' > "$TMP/etc/fstab"
echo "Building $OUT ($SIZE ext4, label OSCARO_ROOT) ..."
rm -f "$OUT"
mke2fs -q -t ext4 -L OSCARO_ROOT -d "$TMP" "$OUT" "$SIZE"
ls -lh "$OUT"; du -h "$OUT"
echo "DONE. Flash: fastboot flash userdata $OUT   (ERASES Android userdata!)"
