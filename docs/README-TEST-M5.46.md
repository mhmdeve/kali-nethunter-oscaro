# M5.46 test — GPU + zap ON by default (hardware render)

## Why
M5.45 (GPU disabled in DT) booted clean, no flicker, touch/WiFi ok
— but pixman software render is slow. Hamza: enable GPU.

## Fix
Default build is now the GPU build, no flag needed:
- DTS gpu + GMU-wrapper `status="okay"` (setup gate normalized
  every build, asserted; build log `M5.46 GPU DT status=okay`).
- Cmdline carries `oscaro.gpu=1` by default, so init extracts zap
  first, before banner/USB/modem.
- Zap exact: M5.44 LP offset fix (`target_data` is already the
  absolute physical sector; synthetic-super test in setup guards
  it) -> vendor erofs loop-mount ro -> copy `a615_zap.*`.
  M5.46: zap counts as present only when ALL split PIL files are
  non-empty (`mdt elf b00 b01 b02`, proprietary-files:1087-1091);
  a partial copy no longer short-circuits extraction or GPU_OK.
- If DRM probed before zap landed (`gpu hw init failed`), init
  rebinds msm once pre-phosh; `GPU_OK=1` only if card+render
  nodes exist and no new hw-init failure. Only then freedreno
  gles2; otherwise pixman fallback + renderD128 blocked.
- Escape hatch (M5.45 behaviour): `OSCARO_GPU=0` build flips
  gpu+gmu to disabled and omits `oscaro.gpu=1`.

Unproven until this device test: vendor erofs mount with the
M5.44 offset, zap PIL load, freedreno render speed/flicker,
power wake. If zap extract fails, expect pixman fallback log
lines naming the failing step — send the short grep below.

## Test
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `M5.46 GPU DT status=okay`,
`firmware check OK`, `LP synthetic test OK`.
Then on phone (short log only):
```bash
uptime; ip link; ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "OSCARO M5.4|lp:|zap|erofs|gpu|adreno|ath10k|wlan0"
oscaro-wifi scan
grep -iE "renderer|pixman|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
```
Expect: `GPU_ENABLE=1`, vendor extents, erofs mount ok,
`zap: all split files present`, `GPU_OK=1`, renderer
Adreno/freedreno (not pixman/llvmpipe), scroll fast, no
flicker boxes. Retest power lock->wake x3 and volume.
If it reboots/fault-storms: `OSCARO_GPU=0 bash
scripts/build-and-flash.sh` restores M5.45, send grep above.
