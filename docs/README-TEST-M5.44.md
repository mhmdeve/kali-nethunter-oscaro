# M5.44 test — LP vendor extent offset exact (zap extract)

## M5.42 log verdict (pasted-text-2-2c57de7a.txt, 11.5s-47.2s chunk)
LP metadata now reads correctly: slot0 vendor_a + slot1 vendor_b,
2 extents each, total 555474944 bytes. But vendor erofs mount failed:
`erofs (loop0): cannot find valid erofs superblock`, zap missing,
GPU absent, wlan0 present=1, modem running. No reboot in this chunk;
ends at zap -2 / gpu hw init failed (M5.40 stable state).

## Root cause
Helper computed extent offset as
`(first_logical_sector + target_data) * 512`. Wrong: AOSP
metadata_format.h defines target_data as "the sector on the physical
partition that this extent maps onto" and fs_mgr_dm_linear passes
`extent.target_data` directly to DmTargetLinear. Adding
first_logical_sector double-counted it, so the concatenated vendor
image started ~1MiB late and erofs magic was invalid.
Fix: `offset = target_data * 512`. Build synthetic test now sets
first_logical_sector=2048 (was 0, which hid the bug) and still
expects extent 2097152 — regression-guarded at build time.
Vendor is erofs per fstab.default:41, confirmed.

## Note: M5.43 GPU gate still applies
Default boot has GPU OFF (reboot A/B from M5.41). This LP fix only
matters when GPU is enabled. Test in two steps:
1. Default M5.44: must NOT reboot (leave lockscreen 5 min).
2. Then add `oscaro.gpu=1` to CMDLINE in scripts/setup-and-build.sh,
   rebuild: zap should extract, GPU_OK=1, freedreno renderer.
   If that reboots, GPU/zap is the reboot cause, proven by A/B.

## Build + flash (Hamza, incremental)
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `firmware check OK` + `LP synthetic test OK`.

## Test
```bash
uptime; ip link; ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "OSCARO M5.4|lp:|zap|erofs|gpu|ath10k|wlan0|pstore|watchdog"
oscaro-wifi scan
grep -iE "renderer|pixman|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
```
GPU-enabled expect: vendor extents=2, erofs mount ok, zap all split
files present, GPU_OK=1, no gpu fault. Retest flicker + power wake x3.
Unproven until device test: zap load, GPU render/flicker, wake, reboot.
