#!/usr/bin/env bash
# Stop Android MediaScanner indexing the Kali chroot on oscaro.
#
# Symptom (logcat): ModernMediaScanner walks the chroot bind mount
# (/storage/<uuid>/usr/lib/locale/...) and spams
#   SQLiteConstraintException: UNIQUE constraint failed: files._data
# for thousands of Kali files. Wastes CPU/battery, pollutes media DB.
#
# Fix: .nomedia markers. MediaScanner skips a directory containing
# .nomedia and everything under it. Put one at the chroot root and its
# parent, so whichever path the scanner reaches it by, it stops there.
# Re-run after a chroot reinstall (markers inside kali-arm64 are wiped
# with it; the nhsystem one survives).
#
# Usage (PC, phone booted, USB debugging, Magisk root for Shell):
#   bash lineage-nethunter/scripts/fix-media-scanner.sh
set -euo pipefail

command -v adb >/dev/null || { echo "ERROR adb not found"; exit 1; }
adb get-state >/dev/null 2>&1 || { echo "ERROR no adb device"; exit 1; }
# Whole root command as ONE quoted argument (see fix-chroot-space-check.sh).
rootsh() { adb shell "su -c '$1'"; }
rootsh id 2>/dev/null | grep -q 'uid=0' || {
  echo "ERROR adb shell has no root. Grant Magisk superuser to Shell."; exit 1; }

rootsh "ls -d /data/local/nhsystem/kali-arm64" >/dev/null 2>&1 || {
  echo "ERROR /data/local/nhsystem/kali-arm64 not found (install chroot first)"; exit 1; }

rootsh "set -e; touch /data/local/nhsystem/.nomedia /data/local/nhsystem/kali-arm64/.nomedia; chmod 644 /data/local/nhsystem/.nomedia /data/local/nhsystem/kali-arm64/.nomedia" \
  || { echo "ERROR creating .nomedia failed"; exit 1; }

echo "verify on phone:"
VERIFY=$(rootsh "ls -l /data/local/nhsystem/.nomedia /data/local/nhsystem/kali-arm64/.nomedia" | tr -d '\r')
echo "$VERIFY"
[ "$(echo "$VERIFY" | grep -c '.nomedia')" -eq 2 ] || {
  echo "ERROR .nomedia markers NOT on phone"; exit 1; }
echo "OK MediaScanner will skip the chroot on its next scan (reboot to force one)."
echo "Old bogus rows already in the media DB are harmless; if Gallery still"
echo "shows Kali files, clear Media Storage data once (Settings -> Apps ->"
echo "Media Storage -> Storage -> Clear storage) and let it rescan."
