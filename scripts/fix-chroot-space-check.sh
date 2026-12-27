#!/usr/bin/env bash
# Fix NetHunter Chroot Manager space check on oscaro / Android 17, so the
# app's own Install works (no manual extract needed).
#
# Root cause (assets/scripts/chrootmgr in kali-nethunter-app, restore):
#   SDCARD_PARTITION=$(mount | grep sdcardfs | awk '{print $1}' | head -n1)
#   AVAILABLESIZE=$(df $SDCARD_PARTITION | tail -n1 | awk '{s=$4} ...')
# Android 17 has no sdcardfs mount (FUSE media provider instead), so
# SDCARD_PARTITION is empty, `df` with no argument lists every mount and
# tail -n1 picks an unrelated small mount: "Available size of  partition:
# 6798 MB" (note blank partition) while /data has ~105 GB free.
# Fix: df the actual install target /data/local/nhsystem.
#
# The app copies assets/scripts to /data/data/com.offsec.nethunter/scripts
# once (files_copied pref); patching that copy persists until app update
# or data clear, then just re-run this. Backup kept as chrootmgr.orig.
#
# Usage (PC, phone booted, USB debugging, Magisk root for Shell):
#   bash lineage-nethunter/scripts/fix-chroot-space-check.sh
# Then in NetHunter app: Kali Chroot Manager -> Install -> Full.
set -euo pipefail

APP_SCRIPT=/data/data/com.offsec.nethunter/scripts/chrootmgr
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

command -v adb >/dev/null || { echo "ERROR adb not found"; exit 1; }
adb get-state >/dev/null 2>&1 || { echo "ERROR no adb device"; exit 1; }
# NOTE: adb shell su -c "a; b" runs b as shell user (';' splits outside su
# on the phone) -- that gave Permission denied + false OK. Always pass the
# whole root command as ONE quoted argument: adb shell "su -c '...'"
rootsh() { adb shell "su -c '$1'"; }
rootsh id 2>/dev/null | grep -q 'uid=0' || {
  echo "ERROR adb shell has no root. Grant Magisk superuser to Shell."; exit 1; }

adb exec-out "su -c 'cat $APP_SCRIPT'" > "$TMP/chrootmgr" 2>/dev/null || true
[ -s "$TMP/chrootmgr" ] || { echo "ERROR cannot read $APP_SCRIPT (open NetHunter app once first)"; exit 1; }

if grep -q 'SDCARD_PARTITION=/data/local/nhsystem' "$TMP/chrootmgr"; then
  echo "already patched, nothing to do"
else
  python3 - "$TMP/chrootmgr" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
old = "SDCARD_PARTITION=$(mount | grep sdcardfs | $BUSYBOX awk '{print $1}' | head -n1)"
new = "SDCARD_PARTITION=/data/local/nhsystem # oscaro fix: no sdcardfs on Android 17, df install target"
assert s.count(old) == 1, f"expected exactly 1 sdcardfs line, found {s.count(old)}; app version changed, not patching blind"
p.write_text(s.replace(old, new)); print("patched space-check line")
PY
  adb push "$TMP/chrootmgr" /sdcard/Download/chrootmgr.patched >/dev/null
  # Backup once, then overwrite in place (cat > keeps owner/mode/SELinux).
  # set -e inside root shell + exit code checked: fail loud, no false OK.
  rootsh "set -e; [ -e $APP_SCRIPT.orig ] || cp -a $APP_SCRIPT $APP_SCRIPT.orig; cat /sdcard/Download/chrootmgr.patched > $APP_SCRIPT; rm /sdcard/Download/chrootmgr.patched" \
    || { echo "ERROR root copy onto phone failed (see above)"; exit 1; }
fi

echo "verify on phone:"
VERIFY=$(rootsh "grep -n SDCARD_PARTITION= $APP_SCRIPT" | tr -d '\r')
echo "$VERIFY"
echo "$VERIFY" | grep -q 'SDCARD_PARTITION=/data/local/nhsystem' || {
  echo "ERROR patched line NOT on phone (still sdcardfs?) -- not fixed"; exit 1; }
rootsh "df /data/local/nhsystem | tail -1" | tr -d '\r'
FREE_MB=$(rootsh 'df /data/local/nhsystem | tail -1' | tr -d '\r' | awk '{print int($4/1024)}')
echo "app will now see: $FREE_MB MB (needs > 8000)"
[ "$FREE_MB" -gt 8000 ] || { echo "ERROR still not enough real space"; exit 1; }
echo "OK now NetHunter app -> Kali Chroot Manager -> Install -> Full"
echo "(kalifs-full.tar.xz in Download; keep screen awake while extracting)"
