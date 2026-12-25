#!/bin/bash
# Verify required NetHunter CONFIGs in defconfig or /proc/config.gz dump.
set -uo pipefail
CFG="${1:-$HOME/oscaro-lineage/kernel/arch/arm64/configs/vendor/holi-qgki_defconfig}"
REQ="USB_CONFIGFS_F_HID MAC80211 CFG80211 NAMESPACES ATH9K_HTC RT2800USB MT76x0U RTL8187 ZD1211RW USB_SERIAL CAN SYSVIPC USER_NS BT_HCIBTUSB"
fail=0
for c in $REQ; do
  if grep -q "^CONFIG_$c=y" "$CFG"; then echo "OK  CONFIG_$c=y";
  else echo "MISS CONFIG_$c"; fail=1; fi
done
[ "$fail" = 0 ] && echo "ALL OK" || { echo "FAIL: run apply-config.sh"; exit 1; }
