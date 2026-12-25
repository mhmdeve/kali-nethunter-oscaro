#!/usr/bin/env bash
# Manual NetHunter full-chroot install, bypassing the app space check.
# Bug seen on oscaro (LineageOS 24 / Android 17): Chroot Manager said
# "Available size of partition: 6798 MB / not enough space" while
# /data had ~105 GB free (23 GB used of 128 GB). It reads the wrong
# partition/size on this build. This does the same job the app does:
# extract kalifs-full.tar.xz to /data/local/nhsystem/kali-arm64 as root.
#
# Usage (PC, phone booted, USB debugging, Magisk root granted to adb shell):
#   bash lineage-nethunter/scripts/install-chroot.sh [--force]
# Tarball must already be on phone: /sdcard/Download/kalifs-full.tar.xz
# (prepare-nethunter.sh pushed it there) or /sdcard/kalifs-full.tar.xz.
# --force: move an existing non-empty chroot aside (kali-arm64.old.<ts>)
# instead of refusing. Nothing is deleted.
set -euo pipefail

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

command -v adb >/dev/null || { echo "ERROR adb not found"; exit 1; }
adb get-state >/dev/null 2>&1 || { echo "ERROR no adb device (boot phone, enable USB debugging)"; exit 1; }

echo "phone: $(adb shell getprop ro.lineage.version | tr -d '\r') kernel: $(adb shell uname -r | tr -d '\r')"

# Root check first: extraction must run as root or setuid/ownership break.
if ! adb shell su -c id 2>/dev/null | grep -q 'uid=0'; then
  echo "ERROR adb shell has no root. Grant Magisk superuser to Shell, retry."
  exit 1
fi
echo "root OK"

# Real free-space check on /data (the app's 6798 MB figure is wrong here).
FREE_KB=$(adb shell su -c 'df -k /data | tail -1' | tr -d '\r' | awk '{print $4}')
case "$FREE_KB" in ''|*[!0-9]*) echo "ERROR cannot read /data free space"; exit 1;; esac
echo "/data free: $((FREE_KB/1024/1024)) GB"
[ "$FREE_KB" -ge $((12*1024*1024)) ] || { echo "ERROR need 12 GB+ free on /data"; exit 1; }

# Locate tarball on phone.
TARBALL=""
for p in /sdcard/Download/kalifs-full.tar.xz /sdcard/kalifs-full.tar.xz; do
  if adb shell su -c "[ -s $p ] && echo yes" | grep -q yes; then TARBALL=$p; break; fi
done
[ -n "$TARBALL" ] || { echo "ERROR kalifs-full.tar.xz not on phone (run prepare-nethunter.sh)"; exit 1; }
echo "tarball: $TARBALL ($(adb shell su -c "du -h $TARBALL" | tr -d '\r' | awk '{print $1}'))"

# Existing chroot guard: never silently overwrite/delete.
EXISTING=$(adb shell su -c '[ -e /data/local/nhsystem/kali-arm64/etc/os-release ] && echo yes || echo no' | tr -d '\r')
if [ "$EXISTING" = "yes" ] && [ "$FORCE" -ne 1 ]; then
  echo "ERROR chroot already installed at /data/local/nhsystem/kali-arm64"
  echo "Re-run with --force to move it aside and reinstall (nothing deleted)."
  exit 1
fi

echo "extracting full chroot (several minutes, keep phone awake/unlocked)..."
# Single root shell on phone: detect tar layout, extract preserving
# ownership/permissions/setuid (-p), fix top-level perms + SELinux label.
# Layouts: kalifs tarballs normally contain top dir kali-arm64/; if the
# tarball instead contains ./etc/... extract into kali-arm64/ directly.
adb shell su -c "
set -e
BB=\$(command -v busybox || true)
[ -n \"\$BB\" ] || BB=/system/xbin/busybox
[ -x \"\$BB\" ] || BB=\$(ls /data/adb/modules/*/system/xbin/busybox 2>/dev/null | head -1)
[ -n \"\$BB\" ] && [ -x \"\$BB\" ] || { echo 'ERROR busybox not found (NetHunter module installed?)'; exit 1; }
echo \"busybox: \$BB\"
mkdir -p /data/local/nhsystem
chmod 755 /data/local/nhsystem
if [ -e /data/local/nhsystem/kali-arm64/etc/os-release ]; then
  OLD=/data/local/nhsystem/kali-arm64.old.\$(date +%Y%m%d%H%M%S)
  echo \"moving existing chroot to \$OLD\"
  mv /data/local/nhsystem/kali-arm64 \"\$OLD\"
fi
FIRST=\$(\$BB tar -tJf $TARBALL 2>/dev/null | head -1)
echo \"tar first entry: \$FIRST\"
case \"\$FIRST\" in
  kali-arm64/*|./kali-arm64/*)
    \$BB tar -xpJf $TARBALL -C /data/local/nhsystem
    ;;
  *)
    mkdir -p /data/local/nhsystem/kali-arm64
    \$BB tar -xpJf $TARBALL -C /data/local/nhsystem/kali-arm64
    ;;
esac
CH=/data/local/nhsystem/kali-arm64
[ -f \$CH/etc/os-release ] || { echo 'ERROR extract finished but etc/os-release missing'; exit 1; }
[ -x \$CH/bin/bash ] || [ -x \$CH/usr/bin/bash ] || { echo 'ERROR bash missing in chroot'; exit 1; }
chown 0:0 /data/local/nhsystem \$CH
chmod 755 /data/local/nhsystem \$CH
[ -d \$CH/tmp ] && chmod 1777 \$CH/tmp
[ -d \$CH/root ] && chmod 700 \$CH/root
chcon -R u:object_r:system_data_file:s0 /data/local/nhsystem 2>/dev/null || true
echo '--- chroot verify ---'
cat \$CH/etc/os-release | head -3
du -sh \$CH
ls -ld /data/local/nhsystem \$CH
"
echo "OK full chroot installed. Open NetHunter -> Kali Chroot Manager"
echo "(should now show installed), start chroot, then in terminal:"
echo "  uname -a; id; apt update"
