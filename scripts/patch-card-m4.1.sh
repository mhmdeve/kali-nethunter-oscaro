#!/bin/bash
# Oscar o M4.1 small card patch - NO card rewrite, NO rootfs tar.
# Fixes 2770/setgid dirs + fstab on existing Kali SD. M4.1 init
# also does this at boot, so this script is optional belt-and-braces.
# Usage: sudo bash patch-card-m4.1.sh [/dev/sdb1]
set -euo pipefail
PART="${1:-/dev/sdb1}"; MNT=/mnt
[ "$(id -u)" = "0" ] || { echo "ERROR: run with sudo"; exit 1; }
[ -b "$PART" ] || { echo "ERROR: $PART not a block device (lsblk)"; exit 1; }
mountpoint -q "$MNT" || mount -t ext4 "$PART" "$MNT"
[ -e "$MNT/etc/oscaro-rootfs" ] || { echo "ERROR: no oscaro marker - wrong card"; exit 1; }
[ -x "$MNT/usr/lib/systemd/systemd" ] || { echo "ERROR: no systemd"; exit 1; }
for d in "$MNT" "$MNT/etc" "$MNT/usr" "$MNT/usr/local" "$MNT/usr/local/sbin" \
         "$MNT/etc/systemd" "$MNT/etc/systemd/system" "$MNT/etc/ssh"; do
  [ -d "$d" ] && chmod 755 "$d" && chmod g-s "$d" || true
done
printf '/dev/mmcblk0p1 / ext4 defaults,noatime 0 1\n' > "$MNT/etc/fstab"
ls -ld "$MNT" "$MNT/etc" "$MNT/usr"; cat "$MNT/etc/fstab"
sync; umount "$MNT"
echo "DONE: card patched, synced, unmounted. No rewrite needed."
