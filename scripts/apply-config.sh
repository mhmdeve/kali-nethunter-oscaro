#!/bin/bash
# Merge NetHunter fragment into kernel defconfig (idempotent).
set -euo pipefail
KERNEL="${1:-$HOME/oscaro-lineage/kernel}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DEF="$KERNEL/arch/arm64/configs/vendor/holi-qgki_defconfig"
[ -f "$DEF" ] || { echo "ERROR defconfig not found: $DEF"; exit 1; }
grep -v '^#' "$HERE/config/nethunter.fragment" | grep -E '^CONFIG_' | while IFS='=' read -r k v; do
  if grep -q "^$k=" "$DEF"; then sed -i "s|^$k=.*|$k=$v|" "$DEF";
  elif grep -q "^# $k is not set" "$DEF"; then sed -i "s|^# $k is not set|$k=$v|" "$DEF";
  else echo "$k=$v" >> "$DEF"; fi
done
# Unmerge ABI-breaking configs merged by older fragment versions:
# vendor_dlkm modules (adsp/apr/q6/machine/camera/rmnet) are not rebuilt
# by us and CONFIG_MODVERSIONS=y rejects them on CRC mismatch.
for c in USER_NS SYSVIPC POSIX_MQUEUE PID_NS DEVTMPFS FHANDLE NF_TABLES \
         MEDIA_SDR_SUPPORT MEDIA_DIGITAL_TV_SUPPORT VIDEO_V4L2 DVB_CORE \
         DVB_USB_V2 I2C_MUX DVB_USB_RTL28XXU USB_AIRSPY USB_HACKRF USB_MSI2500; do
  sed -i "s|^CONFIG_$c=y|# CONFIG_$c is not set|" "$DEF"
done
# Repair qcacld patch misapply (2026-12-27): old wma_utils.c hunk context
# matched wma_mon_mlme_vdev_stop_send, so resp decl landed there while use
# landed in wma_mon_mlme_vdev_down_send (resp undeclared build error).
# Move decl to down_send; idempotent, no-op on pristine/correct trees.
python3 - "$KERNEL" <<'PYEOF'
import pathlib, sys
f = pathlib.Path(sys.argv[1])/"drivers/staging/qcacld-3.0/core/wma/src/wma_utils.c"
if f.exists():
    s = f.read_text()
    stop = s.find("wma_mon_mlme_vdev_stop_send")
    down = s.find("wma_mon_mlme_vdev_down_send")
    decl = "\tstruct del_bss_resp *resp;\n"
    if stop != -1 and down != -1 and decl in s[stop:down] and decl not in s[down:down+800]:
        s = s[:stop] + s[stop:down].replace(decl, "", 1) + s[down:]
        down = s.find("wma_mon_mlme_vdev_down_send")
        anchor = "\tQDF_STATUS status;\n"
        i = s.find(anchor, down)
        assert i != -1, "wma_utils down_send anchor missing"
        s = s[:i+len(anchor)] + decl + s[i+len(anchor):]
        f.write_text(s)
        print("repaired qcacld wma_utils resp declaration location")
PYEOF
# Repair qcacld frame-inject enum cast (2026-12-27): WMI_HOST_MODE_* is
# WMI_HOST_WLAN_PHY_MODE, channel.phy_mode is enum wlan_phymode; clang
# -Werror=implicit-enum-enum-cast. Convert via wma_fw_to_host_phymode().
python3 - "$KERNEL" <<'PYEOF'
import pathlib, sys
f = pathlib.Path(sys.argv[1])/"drivers/staging/qcacld-3.0/core/wma/src/wma_frame_inject.c"
if f.exists():
    s = f.read_text()
    old = "vstart.channel.phy_mode   = (chanfreq < 4000) ? WMI_HOST_MODE_11G : WMI_HOST_MODE_11A;"
    new = "vstart.channel.phy_mode   = wma_fw_to_host_phymode((chanfreq < 4000) ? WMI_HOST_MODE_11G : WMI_HOST_MODE_11A);"
    if old in s:
        f.write_text(s.replace(old, new))
        print("repaired qcacld wma_frame_inject phy_mode enum conversion")
PYEOF
for p in "$HERE"/patches/*.patch; do
  [ -e "$p" ] || continue
  if git -C "$KERNEL" apply --reverse --check "$p" 2>/dev/null; then echo "already applied $p";
  elif git -C "$KERNEL" apply --check "$p"; then git -C "$KERNEL" apply "$p" && echo "applied $p";
  else echo "ERROR patch does not apply: $p"; exit 1; fi
done
echo "OK NetHunter config merged into $DEF"
