# M5.35 test — GPU+zap, wake symmetry, Plasma Mobile, WiFi

## Changes
- GPU: Adreno 619 + GMU-wrapper `status=okay` (was disabled
  M5.8, zap missing then). Zap exact: `a615_zap.*` from
  vendor erofs by init, SQE `a630_sqe.fw` initramfs+rootfs,
  catalog GMU-less wrapper funcs asserted. Speed-bin 148
  added (blair max 700MHz; unknown fuse would allow 900MHz)
  + DTS OPP masks 0xf/0x7/0x3, opp-700 added.
- Rendering: removed `LIBGL_ALWAYS_SOFTWARE=1
  GALLIUM_DRIVER=llvmpipe` (both wrapper copies) so phoc
  gles2 uses freedreno hardware; ALLOW_SOFTWARE kept as
  first-boot fallback. Flicker boxes presumed software.
- Wake: bridge `.disable` host_disable before panel
  unprepare off-cmds (symmetry with M5.28 `.enable`);
  panel backlight duplicate enable/disable removed (core
  does it), brightness restore checks props directly,
  every backlight write logged.
- KDE Plasma Mobile option: launcher + plasma session +
  `oscaro-session phosh|plasma|status`, default phosh,
  fallback to phosh if Plasma absent.
  Guide: docs/KDE-PLASMA-MOBILE.md,
  installer: scripts/install-kde-plasma.sh (phone, root).
- WiFi wlan0 missing/ath10k no probe: pd-mapper sm6375
  assert in setup; init logs wifi device/driver/deferred,
  binds ath10k_snoc once if no wlan0; rmtfs/tqftpserv
  installed into rootfs + oscaro-modem.service so modem
  wlan_pd survives switch_root.

## Build (Hamza, incremental)
```bash
git pull
bash scripts/build-and-flash.sh
```

## Test
1. Boot Phosh: colors, touch, scroll flicker boxes?
2. GPU/WiFi capture:
```bash
ls -l /dev/dri; ls -lh /usr/lib/firmware/qcom/a615_zap.* /usr/lib/firmware/qcom/a630_sqe.fw
ip link; ls /sys/class/net/
dmesg | grep -iE "adreno|zap|sqe|speed-bin|ath10k|wlfw|remoteproc|ili7807s|M5.35|M5.33 bridge|host_enable|pll|lucid|dsi_err|bl write"
cat /sys/kernel/debug/ili7807s/status
grep -iE "renderer|adreno|llvmpipe|freedreno" /var/log/oscaro-phosh.log | tail
```
Expect renderD128, renderer Adreno/freedreno not llvmpipe,
wlan0 present.
3. Wake: power lock, wait 30s, power wake x3. Note glow
   vs fully dark each time.
4. Plasma (optional, after GPU+WiFi proven):
```bash
bash install-kde-plasma.sh
oscaro-session plasma
# back: oscaro-session phosh
```
Unproven: GPU zap load, flicker fix, wake, wlan0, Plasma.
