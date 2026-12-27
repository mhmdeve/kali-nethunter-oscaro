#!/bin/bash
# Flash repacked NetHunter boot.img to CURRENT slot only (L1 test).
# Usage: flash-boot.sh [--magisk|--rollback]
#   (default) unpatched boot-nethunter.img; --magisk = boot-magisk.img
#   from patch-magisk.sh (PC-patched); --rollback = stock boot.
# Checks device oscaro/holi + unlocked, shows slot, typed confirmation.
# Flashes vbmeta (exact stock, disable verity/verification) + boot.
# Never touches vendor_boot/dtbo/userdata. Rollback = stock boot+vbmeta.
set -euo pipefail
OUT_DIR="${OSCARO_OUT_DIR:-$HOME/oscaro-lineage/out}"
MODE="${1:-flash}"
case "$MODE" in
  flash)    BOOT="$OUT_DIR/boot-nethunter.img" ;;
  --magisk) BOOT="$OUT_DIR/boot-magisk.img" ;;
  --rollback) BOOT="$OUT_DIR/stock-boot.img" ;;
  *) echo "usage: $0 [--magisk|--rollback]"; exit 1 ;;
esac
[ -f "$BOOT" ] || { echo "ERROR $BOOT missing (run repack-boot.sh, and patch-magisk.sh for --magisk)"; exit 1; }
[ -f "$OUT_DIR/stock-vbmeta.img" ] || { echo "ERROR stock-vbmeta.img missing"; exit 1; }
command -v fastboot >/dev/null || { echo "ERROR fastboot not installed"; exit 1; }
echo "Waiting for fastboot device (bootloader mode)..."
# fastboot has no wait-for-device (that's adb); poll `fastboot devices`.
for _ in $(seq 1 120); do
  fastboot devices 2>/dev/null | grep -q . && break
  sleep 1
done
fastboot devices 2>/dev/null | grep -q . || { echo "ERROR no fastboot device after 120s (bootloader mode? cable?)"; exit 1; }
PRODUCT="$(fastboot getvar product 2>&1 | awk -F': ' '/^product:/{print $2}' | tr -d '\r')"
UNLOCKED="$(fastboot getvar unlocked 2>&1 | awk -F': ' '/^unlocked:/{print $2}' | tr -d '\r')"
SLOT="$(fastboot getvar current-slot 2>&1 | awk -F': ' '/^current-slot:/{print $2}' | tr -d '\r')"
echo "product=$PRODUCT unlocked=$UNLOCKED current-slot=$SLOT"
case "$PRODUCT" in oscaro|holi|CPH2409|OP535DL1) ;; *) echo "ERROR wrong device, refusing"; exit 1;; esac
[ "$UNLOCKED" = "yes" ] || { echo "ERROR bootloader locked, refusing"; exit 1; }
case "$SLOT" in a|b) ;; *) echo "ERROR unknown slot '$SLOT', refusing"; exit 1;; esac
echo "Will flash $BOOT -> boot_$SLOT (+ vbmeta disable-verity/verification)"
echo "Battery must be 50%+. Type FLASH to continue:"
read -r ans; [ "$ans" = "FLASH" ] || { echo "aborted"; exit 1; }
fastboot --disable-verity --disable-verification flash vbmeta "$OUT_DIR/stock-vbmeta.img"
fastboot flash "boot_$SLOT" "$BOOT"
echo "OK flashed boot_$SLOT ($MODE). Rebooting..."
fastboot reboot
echo "After boot: adb shell uname -r   (expect 5.4.302-qgki... custom build)"
echo "Rollback: bootloader mode, then bash lineage-nethunter/scripts/flash-boot.sh --rollback"
