#!/bin/bash
# Verify required NetHunter CONFIGs in defconfig or /proc/config.gz dump.
# NOTE: defconfig check only proves merge; resolved .config / device
# /proc/config.gz is truth (vendor gates drop leaf drivers silently).
set -uo pipefail
CFG="${1:-$HOME/oscaro-lineage/kernel/arch/arm64/configs/vendor/holi-qgki_defconfig}"
REQ="WLAN_VENDOR_ATH WLAN_VENDOR_RALINK WLAN_VENDOR_REALTEK WLAN_VENDOR_MEDIATEK WLAN_VENDOR_ZYDAS USB_CONFIGFS_F_HID USB_CONFIGFS_MASS_STORAGE USB_CONFIGFS_RNDIS USB_CONFIGFS_ECM MAC80211 CFG80211 NAMESPACES ATH9K_HTC RT2800USB MT76x0U MT76x2U MT7601U RTL8XXXU RTL8187 ZD1211RW USB_SERIAL CAN CAN_GS_USB CAN_PEAK_USB MODULE_FORCE_LOAD BT_HCIBTUSB BT_BNEP NF_NAT"
fail=0
for c in $REQ; do
  if grep -q "^CONFIG_$c=y" "$CFG"; then echo "OK  CONFIG_$c=y";
  else echo "MISS CONFIG_$c"; fail=1; fi
done
[ "$fail" = 0 ] && echo "ALL OK" || { echo "FAIL: run apply-config.sh"; exit 1; }
