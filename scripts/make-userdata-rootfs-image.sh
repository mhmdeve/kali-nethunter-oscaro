#!/bin/bash
# M4.3: build ext4 Kali rootfs image from tar Hamza already has. No download.
# Fix vs M4.2: 4G (not 16G sparse), NO journal (^has_journal) so JBD2
# journal-superblock load cannot fail after fastboot sparse flashing
# (zero/don't-care chunks may leave old userdata bytes in place).
# Add journal later inside Kali after resize2fs: tune2fs -j <dev>
# Usage: bash make-userdata-rootfs-image.sh kali-oscaro-m4-rootfs.tar.gz [4G]
set -euo pipefail
TAR="${1:?usage: $0 kali-rootfs.tar.gz [4G]}"
SIZE="${2:-4G}"
OUT="userdata-kali-m4.3.img"
[ -f "$TAR" ] || { echo "tar not found: $TAR"; exit 1; }
for t in mke2fs e2fsck dumpe2fs debugfs; do
  command -v "$t" >/dev/null || { echo "install e2fsprogs ($t missing)"; exit 1; }
done
TMP="$(mktemp -d -p .)"; trap 'rm -rf "$TMP"' EXIT
echo "Extracting $TAR ..."
tar -xzf "$TAR" -C "$TMP"
[ -f "$TMP/etc/oscaro-rootfs" ] || { echo "ERROR: no etc/oscaro-rootfs marker - wrong tar?"; exit 1; }
[ -x "$TMP/usr/lib/systemd/systemd" ] || { echo "ERROR: no systemd in tar"; exit 1; }
[ -x "$TMP/bin/sh" ] || [ -x "$TMP/usr/bin/sh" ] || { echo "ERROR: no sh in tar"; exit 1; }
# Fix 2770 traverse bug from M4 tar (all overlay dirs, not just top 3)
find "$TMP" -type d -perm -2000 -exec chmod g-s {} + 2>/dev/null || true
chmod 755 "$TMP" "$TMP/etc" "$TMP/usr"
# proot chroot leaves etc/ld.so.preload mode 000; mke2fs -d populate_fs
# then dies "Permission denied while opening ld.so.preload". It is a
# build-host artifact, never ship it. Also make every staged file
# owner-readable/writable so no other 000 file breaks populate_fs.
rm -f "$TMP/etc/ld.so.preload"
find "$TMP" -type f ! -perm -u+rw -exec chmod u+rw {} + 2>/dev/null || true
find "$TMP" -type d ! -perm -u+rwx -exec chmod u+rwx {} + 2>/dev/null || true
printf '/dev/disk/by-partlabel/userdata / ext4 defaults,noatime 0 1\n' > "$TMP/etc/fstab"
echo "Building $OUT ($SIZE ext4, 4K blocks, NO journal, label OSCARO_ROOT) ..."
rm -f "$OUT"
mke2fs -q -t ext4 -b 4096 -O ^has_journal -L OSCARO_ROOT -d "$TMP" "$OUT" "$SIZE"
echo "Validating (fsck + no-journal + marker/systemd in image) ..."
e2fsck -fn "$OUT"
if dumpe2fs -h "$OUT" 2>/dev/null | grep -q 'has_journal'; then
  echo "ERROR: image still has journal"; exit 1
fi
debugfs -R 'cat /etc/oscaro-rootfs' "$OUT" >/dev/null 2>&1 || { echo "ERROR: marker not in image"; exit 1; }
debugfs -R 'stat /usr/lib/systemd/systemd' "$OUT" 2>/dev/null | grep -q 'Inode:' || { echo "ERROR: systemd not in image"; exit 1; }
dumpe2fs -h "$OUT" 2>/dev/null | grep -Ei 'Block size|Block count|Filesystem features|Filesystem state'
ls -lh "$OUT"; du -h "$OUT"; sha256sum "$OUT"
echo "DONE. Flash: fastboot flash userdata $OUT   (ERASES Android userdata!)"
echo "Grow later in Kali: resize2fs /dev/disk/by-partlabel/userdata && tune2fs -j /dev/disk/by-partlabel/userdata"
