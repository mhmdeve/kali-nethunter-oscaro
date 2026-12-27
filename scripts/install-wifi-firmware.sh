#!/bin/bash
# Install external USB Wi-Fi firmware as a Magisk module overlaying
# /vendor/firmware (Android firmware loader path; /vendor itself is
# read-only). Firmware from official linux-firmware repo only.
# Covers rtl8xxxu (incl RTL8192EU 0bda:818b), ath9k_htc, rt2800usb,
# zd1211rw, mt7601u/mt76x0u/mt76x2u. Reboot after install, replug adapter.
set -euo pipefail
BASE="https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain"
# src:dst pairs (linux-firmware path : name driver requests)
FILES="rtlwifi/rtl8192eu_nic.bin:rtlwifi/rtl8192eu_nic.bin rtlwifi/rtl8188eufw.bin:rtlwifi/rtl8188eufw.bin rtlwifi/rtl8192cufw_A.bin:rtlwifi/rtl8192cufw_A.bin rtlwifi/rtl8192cufw_B.bin:rtlwifi/rtl8192cufw_B.bin rtlwifi/rtl8192cufw_TMSC.bin:rtlwifi/rtl8192cufw_TMSC.bin ath9k_htc/htc_9271-1.4.0.fw:ath9k_htc/htc_9271.fw ath9k_htc/htc_7010-1.4.0.fw:ath9k_htc/htc_7010.fw rt2870.bin:rt2870.bin rt73.bin:rt73.bin mediatek/mt7601u.bin:mt7601u.bin mediatek/mt7610u.bin:mediatek/mt7610u.bin mediatek/mt7662u.bin:mediatek/mt7662u.bin mediatek/mt7662_rom_patch.bin:mediatek/mt7662_rom_patch.bin"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/mod/vendor/firmware"
cat > "$TMP/mod/module.prop" <<'EOF'
id=oscaro-wifi-fw
name=oscaro external Wi-Fi firmware
version=1.0
versionCode=1
author=mhmdeve
description=linux-firmware for external USB Wi-Fi adapters (rtl8xxxu/ath9k_htc/rt2800/zd1211/mt76)
EOF
ok=0; miss=""
for pair in $FILES; do f="${pair%%:*}"; d="${pair##*:}"
  mkdir -p "$TMP/mod/vendor/firmware/$(dirname "$d")"
  if curl -fsSL "$BASE/$f" -o "$TMP/mod/vendor/firmware/$d" && [ -s "$TMP/mod/vendor/firmware/$f" ]; then
    echo "OK  $d $(stat -c%s "$TMP/mod/vendor/firmware/$d")"; ok=$((ok+1))
  else echo "MISS $f"; miss="$miss $f"; rm -f "$TMP/mod/vendor/firmware/$d"; fi
done
[ "$ok" -gt 0 ] || { echo "ERROR no firmware downloaded"; exit 1; }
[ -z "$miss" ] || echo "WARN missing:$miss"
SERIAL="${ANDROID_SERIAL:-$(adb devices | awk '$2=="device"{print $1; exit}')}"
[ -n "$SERIAL" ] || { echo "ERROR no adb device"; exit 1; }
echo "adb device: $SERIAL"
adb -s "$SERIAL" push "$TMP/mod" /data/local/tmp/oscaro-wifi-fw >/dev/null
adb -s "$SERIAL" shell "su -c 'set -e; rm -rf /data/adb/modules/oscaro-wifi-fw; mkdir -p /data/adb/modules; cp -r /data/local/tmp/oscaro-wifi-fw /data/adb/modules/oscaro-wifi-fw; chmod -R 755 /data/adb/modules/oscaro-wifi-fw; find /data/adb/modules/oscaro-wifi-fw/vendor -type f | sort'"
echo "OK Magisk module installed. Reboot, replug adapter, then: iw dev"
