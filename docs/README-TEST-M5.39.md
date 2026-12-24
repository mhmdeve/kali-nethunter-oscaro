# M5.39 test — zap LP parser offsets, pixman GPU-absent fallback

## M5.38 log verdict
WiFi FIXED: modem up, ath10k wcn3990, `wlan0 present=1`, auth attempted
(random MAC, DMS ret=17 known). Touch/display/phosh path reached.
Zap still -2: `LP vendor extent not found`, GPU_OK=0, then phoc gles2
opened GPU anyway -> gpu fault/hangcheck storm, hw init -22.

## Root cause
`oscaro-lp-vendor.c` read LP table descriptors at hdr+48/60/84 — that
is inside `tables_checksum[32]`@48. Exact AOSP metadata_format.h:
descriptors partitions@80 extents@92 groups@104 block_devices@116;
extent target_data@12 target_source@20 (packed, 24B), not 16/24.
Vendor was never found on any boot; zap copy never ran.

## Fix
- LP helper: exact offsets, bounds checks, scans all metadata slots,
  picks largest nonzero vendor_a/b (vendor_b preferred), prints one
  offset/size line per extent (multi-extent supported).
- init: multi-extent vendor concatenated via dd to tmpfs, loop-mounted
  erofs ro, zap copied; second extract site reuses same function.
- GPU absent: phoc `WLR_RENDERER=pixman` (init + overlay parity) so
  phosh boots clean instead of GPU fault storm. GPU present: gles2
  freedreno unchanged.

## Build + flash (Hamza, incremental)
```bash
git pull
bash scripts/build-and-flash.sh
```
## Test
```bash
ip link; ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "M5.39|zap|gpu hw|gpu fault|ath10k|wlan0|not found"
oscaro-wifi scan
grep -iE "renderer|adreno|llvmpipe|freedreno|pixman|GPU absent" /var/log/oscaro-phosh.log | tail
```
Expect: vendor extents found, zap extract rc=0, GPU_OK=1, no gpu fault,
phosh freedreno, wlan0 scan. Retest flicker + power wake x3.
Unproven until device test: zap load, GPU render, flicker, wake.
