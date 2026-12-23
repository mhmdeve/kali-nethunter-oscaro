#!/usr/bin/env bash
# Flash oscaro (Kali NetHunter Pro) to slot A. Slot B untouched.
# Picks the NEWEST boot/vendor_boot in out/ (version-sorted).
# Usage:
#   bash flash.sh                # boot only (userdata untouched)
#   bash flash.sh --userdata     # ALSO flash userdata (ERASES userdata,
#                                # asks explicit confirmation)
#   bash flash.sh --yes          # skip boot confirmation (not userdata)
# Run from the folder containing the .img files (unzipped release),
# or from repo root with images in out/.
set -euo pipefail
cd "$(dirname "$0")"
# Locate images: current dir, parent (scripts/ in repo), or out/
for d in . .. out ../out; do
  if ls "$d"/boot-oscaro-*.img >/dev/null 2>&1; then cd "$d"; break; fi
done
# M5.16: was hardcoded boot-oscaro-m5.14-* -> with reused out/ it
# reflashed the STALE M5.14 images after an M5.15 build ("still pink",
# touch/power unchanged). Always take the newest version present.
BOOT=$(ls boot-oscaro-*.img 2>/dev/null | sort -V | tail -1 || true)
VER=$(echo "$BOOT" | sed -n 's/^boot-oscaro-\(m[0-9.]*\)-.*/\1/p')
VENDOR=$(ls vendor_boot-oscaro-"$VER"-*.img 2>/dev/null | sort -V | tail -1 || true)
USERDATA_IMG=$(ls userdata-kali-*-full.img 2>/dev/null | sort -V | tail -1 || true)
[ -n "$BOOT" ] && [ -n "$VENDOR" ] || {
  echo "ERROR: boot/vendor_boot images not found in $(pwd) (ls boot-oscaro-*.img vendor_boot-oscaro-*.img)"; exit 1; }
echo "== Images: $BOOT / $VENDOR"
# Native build has no vbmeta in repo: generate disabled AVB image (flags=3, same as avbtool --flags 3)
if [ ! -f vbmeta-disabled.img ]; then
  python3 -c "import struct; b=bytearray(4096); b[0:4]=b'AVB0'; struct.pack_into('>I',b,4,1); struct.pack_into('>I',b,0x78,3); b[0x80:0x80+13]=b'avbtool 1.3.0'; open('vbmeta-disabled.img','wb').write(b)"
  echo "generated vbmeta-disabled.img (AVB flags=3)"
fi

FLASH_USERDATA=0; YES=0
for a in "$@"; do case "$a" in
  --userdata) FLASH_USERDATA=1 ;;
  --yes) YES=1 ;;
  -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
  *) echo "unknown option: $a" >&2; exit 2 ;;
esac; done

command -v fastboot >/dev/null || { echo "ERROR: fastboot not in PATH"; exit 1; }

echo "== Checksums"
if ls sha256sums*.txt >/dev/null 2>&1; then
  for s in sha256sums*.txt; do
    # only verify files present in this folder
    grep -E "  ($BOOT|$VENDOR|userdata-kali-[^ ]*-full.img|kali-oscaro-[^ ]*-full-rootfs.tar.gz)$" "$s" \
      | sha256sum -c - || { echo "ERROR: checksum mismatch ($s)"; exit 1; }
  done
else echo "no sha256sums file, skipping"; fi

echo "== Device check (must be oscaro/holi / CPH2409, unlocked)"
fastboot devices | grep -q . || { echo "ERROR: no fastboot device"; exit 1; }
getvar() { fastboot getvar "$1" 2>&1 | sed -n "s/.*$1: *//p" | head -1; }
PRODUCT=$(getvar product); UNLOCKED=$(getvar unlocked); SLOT=$(getvar current-slot)
echo "product=$PRODUCT unlocked=$UNLOCKED current-slot=$SLOT"
case "$PRODUCT" in
  holi|oscaro|CPH2409|OP535DL1) ;;
  *) echo "ERROR: product '$PRODUCT' is not holi/oscaro/CPH2409 - refusing"; exit 1 ;;
esac
[ "$UNLOCKED" = "yes" ] || { echo "ERROR: bootloader not unlocked"; exit 1; }

echo
echo "Will flash slot A only: $BOOT, $VENDOR, erase dtbo_a, vbmeta_a=disabled, set-active a"
[ "$FLASH_USERDATA" = 1 ] && echo "AND userdata: $USERDATA_IMG (ERASES all userdata!)"
if [ "$YES" = 0 ]; then
  printf 'Continue? [y/N] '; read -r ans
  case "$ans" in y|Y|yes) ;; *) echo aborted; exit 1 ;; esac
fi
if [ "$FLASH_USERDATA" = 1 ]; then
  [ -n "$USERDATA_IMG" ] || { echo "ERROR: userdata image not found"; exit 1; }
  echo "WARNING: flashing userdata ERASES Android/Kali data on userdata."
  printf 'Type ERASE-USERDATA to confirm: '; read -r ans
  [ "$ans" = "ERASE-USERDATA" ] || { echo "userdata not confirmed, aborted"; exit 1; }
fi

echo "== Flashing"
fastboot flash boot_a "$BOOT"
fastboot flash vendor_boot_a "$VENDOR"
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
[ "$FLASH_USERDATA" = 1 ] && fastboot flash userdata "$USERDATA_IMG"
fastboot --set-active=a
echo "== Rebooting into Kali (slot a)"
fastboot reboot
cat <<'EOF'
Test: photo GUI; ssh root@172.16.42.1 (USB) - grep GLYCIN /usr/local/sbin/oscaro-phosh-*; cat /var/log/oscaro-phosh.log
Wi-Fi: oscaro-wifi "SSID" "PASSWORD"   Grow rootfs: resize2fs /dev/disk/by-partlabel/userdata
Rollback: fastboot --set-active=b && fastboot reboot   (slot B untouched;
if userdata was flashed, Android on B needs userdata format + restore)
EOF
