# M5.33 test — 60Hz DFPS flicker + wake black-after-prepare

## Device evidence (M5.32)

Colors fixed, touch works. Flicker only on update, static
image stable. Power lock: wake prepare completes
(`prepare (wake) done`) but screen stays black. PLL lock
fail / Lucid latch / `dsi_err` status5 seen on the wake path.

## Flicker: interim official DFPS 60Hz

GPU disabled, phoc renders with llvmpipe: full-screen
updates cannot sustain 120Hz (8.33ms frame budget), static
frames are fine — exactly the reported flicker. Panel now
runs the official DFPS 60Hz point, one variable only:

- FR_sel page02 reg `0x1b`: `0x00` -> `0x02`
- vfp 40 -> 2532, vtotal 2492 -> 4984
  (`vsync_start=2412+2532`, vsync_end +4, vbp 36 kept)
- clock 399816kHz and all h-timings unchanged
  (1337x4984 = 60Hz)
- CABC `0x55=0x01` deliberately unchanged

Revert to 120Hz (FR_sel `0x00`, vfp 40) when the GPU lands;
noted in the panel driver header.

## Wake: black AFTER prepare

Prepare done means LP DCS init/PPS/display-on completed, so
the fault is after prepare: bridge enable / host HS video,
backlight, or DPU frame. Changes, in that order:

1. Panel `.enable` (runs after bridge `.enable`): logs
   brightness + backlight ret; if brightness was left at 0
   by the lock/dim path, restores downstream default 1801
   before `backlight_enable` (otherwise wake is black with
   video running). `.disable` logs ret too.
2. Host/bridge instrumentation (setup transform, log only):
   `M5.33 bridge pre_enable power_on ret=`,
   `bridge enable host_enable ret=`,
   `bridge post_disable host_disable/power_off ret=`, and
   `M5.33 host_enable ctrl=%08x status0=%08x` readback after
   `dsi_op_mode_config` — `msm_dsi_host_enable()` always
   returns 0, so CTRL (ENABLE|VID_MODE_EN) + STATUS0 (video
   engine busy/error) is the real proof HS video started.
3. PLL bias unwind: `dsi_pll_7nm_vco_prepare()` enabled bias
   (+slave) but its error path (lock fail after CX/MX/GDSC
   collapse) never disabled it; clk never calls unprepare
   after failed prepare, so the count leaked per wake. Now
   disables slave+master on error only. Kernel patch
   (fresh trees, `patches/0006-...` note) + idempotent
   setup transform/assert (incremental trees).
4. Explicit display PM hold in initramfs/init: the old
   `/sys/devices/platform/*/power/control` glob misses
   soc@0 children. Now holds `power/control=on` for
   `5e00000.display-subsystem`,
   `5e01000.display-controller`, `5e94000.dsi`,
   `5e94400.phy`, `5f00000.clock-controller`, fb0, logging
   each `pm hold on/MISSING` to console and `/dev/kmsg`.
   Preventive for the HS PLL path, not the whole diagnosis.
5. `apply-rootfs-overlay.sh` logind parity with init
   (power/suspend/hibernate/lid/idle ignore).

Validated here (no full build, Hamza builds): panel +
dsi_phy_7nm + dsi_manager + dsi_host objects compile W=1
zero warnings (LLVM, local 7.2, transforms applied then
re-applied idempotently, tree restored); kernel patch
hunks apply to pristine 7.2 `dsi_phy_7nm.c`; `bash -n`
setup + overlay, `sh -n` init; secret scan clean.

## Build (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test (exact)

1. Boot: lockscreen photo (normal colors expected).
2. Flicker: slide-up unlock, scroll Settings/app list
   continuously ~10s, then leave static ~10s. Photo/video
   if flicker remains; say whether static is stable and
   scrolling is smooth or still flickering/tearing.
3. Wake: power lock, wait 30s, power wake. Repeat 3x.
   Then power lock, wait 2min, power wake once. Note each
   time: image back, black with backlight glow, or fully
   dark (shine a light at the screen / photo it).
4. Capture, after the wake attempts:

```bash
uname -a
dmesg | grep -iE "ili7807s|prepare|unprepare|pll|lucid|dsi_err|pm hold|M5.33 bridge|host_enable|ESD"
cat /sys/kernel/debug/ili7807s/status
cat /sys/class/backlight/*/brightness /sys/class/backlight/*/actual_brightness /sys/class/backlight/*/bl_power
for f in /sys/devices/platform/soc@0/5e00000.display-subsystem/power/control /sys/devices/platform/soc@0/5e00000.display-subsystem/5e01000.display-controller/power/control /sys/devices/platform/soc@0/5e00000.display-subsystem/5e94000.dsi/power/control /sys/devices/platform/soc@0/5e00000.display-subsystem/5e94400.phy/power/control /sys/devices/platform/soc@0/5f00000.clock-controller/power/control /sys/class/graphics/fb0/device/power/control; do echo "$f = $(cat $f 2>/dev/null)"; done
tail -n 80 /var/log/oscaro-phosh.log
```

## Reading the wake result

- No `prepare (wake) start` on power press = phoc/key path.
- `pre_enable power_on ret!=0` or PLL lock fail / Lucid =
  host/phy power (PM hold lines show what was held).
- Prepare done, no `bridge enable`/`host_enable` line =
  commit never reached host video enable (phoc/DPU).
- `host_enable ctrl=` without VID_MODE_EN, or status0
  error bits / `dsi_err` = HS video path.
- `enable backlight brightness=0` restored, or ret!=0 =
  backlight path was the black screen.
- All ret=0, brightness >0, ctrl VID on, still black =
  DPU frame/commit or panel DSC; send full dmesg +
  phosh log tail.

Unproven until device test: 60Hz flicker fix, wake.
