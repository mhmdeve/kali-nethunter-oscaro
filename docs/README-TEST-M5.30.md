# M5.30 test — restore visible display, keep working touch

## Device evidence (M5.29)

- Touch works: chip PID + reports. CS fix proven, kept entire
  (qup02 mux gpio45/46/56/57 + sleep state,
  `spi_set_chipselect(spi,0,0)`, early `TP_LOAD_FW` hook).
- Display black right when boot log started, PLL lock fail,
  `dsi_err status5`. In mainline `dsi_host.c` err-state bits
  status 5 = TIMEOUT(0x1) | FIFO(0x4); PLL-unlocked is 0x20,
  not set. Host never produced HS video.
- M5.28 display (oplus on-command 65 cmds + vendor PPS only)
  was visible pink. M5.29 display deltas were only: standard
  82-cmd on-command, standard PPS 0x0A LP after display-on,
  backlight `53=20`. No phy/pll/clock/supply/OPP/config delta.

## Changes

- Panel driver restored to exact M5.28 display: oplus
  pre/post on-command (ESD page06, SSC page0b, `84=02`),
  vendor PPS page17 only after sleep-out, no standard PPS
  0x0A, no `53=20` backlight write. Header note added.
- DSI PLL: `dsi_phy_7nm` vco_prepare now always reprograms
  the cached VCO rate before starting the PLL, mirroring
  `dsi_pll_10nm_vco_prepare` (always `vco_set_rate`). Before,
  it only reprogrammed when the decimal divider read back 0;
  stale nonzero regs after GDSC/CX collapse or MX vote change
  across the long prepare (real touch FW upload now executes)
  start a stale PLL and lock fails. Kernel patch (fresh
  trees) + idempotent setup transform + assert (incremental
  trees, no clean build).
- Version m5.29 -> m5.30.

Validated here (no full build, Hamza builds): panel file is
byte-identical to M5.28 (5465f15) except header note;
`bash -n scripts/setup-and-build.sh`; secret scan clean.

## Build (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

Lockscreen photo (colors), slide-up unlock (touch proven),
power wake, volume up/down, and:

```bash
dmesg | grep -iE "ili7807s|chip PID|touch FW|ESD|pll|dsi_err"
cat /sys/kernel/debug/ili7807s/status
cat /proc/interrupts | grep ili7807s
```

Expect visible lockscreen (pink may remain — color fix is
separate, send `oscaro-color-bars` photo), no PLL lock fail,
no `dsi_err status5`, ESD `80 03 06`, reports > 0.
If still black + PLL lock fail: display sequence is
exonerated; next is host MX vote / runtime-PM across prepare.
Send full dmesg with timestamps either way.

Unproven until device test: PLL always-reprogram lock,
visible display with working touch, unlock, colors.
