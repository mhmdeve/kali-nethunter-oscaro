# M5.29 test — touch CS actually asserts + standard panel sequence

## Root causes fixed

Touch (CS never asserted): M5.28 held gpio57 high as GPIO
(LCD_CTL_CS_ON theory), so GENI CS never toggled the pad and
the TDDI never answered. Official overlay-common:443-481
muxes gpio45/46/56/57 all `qup02` (drive6, bias-disable) in
the controller active state, with a sleep state parking
45/56/57 as gpio and gpio46 output-low. DTS now does exactly
that (`pinctrl-names = "default", "sleep"` on `&spi2`,
`ts_spi_active`/`ts_spi_sleep`, `ts_cs_active` deleted,
touchscreen `reg=<1>` + `cs-gpio` prop kept, no CS pinctrl
on the child). Driver forces `spi_set_chipselect(spi, 0, 0)`
before `spi_setup` (official ili7807s_qcom.c:2394-2395), so
GENI CS0 asserts gpio57. `cs_gpio` field/request/log reads
removed (requesting it is strict-pinmux -EINVAL); logs now
show `spi_get_chipselect(spi, 0)`.
Expect: dummy `A55A5AA5`, `chip PID=... id=7807`, upload ok.

Display (official sequence never sent): M5.28 sent the
oplus on-command. M5.29 sends the STANDARD
`qcom,mdss-dsi-on-command` 82 commands verbatim (panel
dtsi:56-162), vendor PPS page 0x17 reg 0x20 inline at its
official position after sleep-out `0x11` + 63 ms, before
display-on `0x29` + 3 ms. Oplus-only extras deleted (ESD
page 0x06 set, SSC page 0x0b, oplus page 0x03 set;
standard `84=01`, not `84=02`). After display-on + 3 ms,
still LP in prepare: `drm_dsc_pps_payload_pack` +
`mipi_dsi_picture_parameter_set_multi` (standard PPS
0x0A, 128 B; official `dsi_panel_update_pps` after ON,
before vid engine). No compression_mode selector.
Packed PPS verified host-side byte-identical to
`vendor_pps[6..134]`; driver also logs
`standard PPS packed ... match_vendor=1`.
Kept: post-on page 0, ESD read log (expect `80 03 06`),
bias program/readback (reg00 readback `4f` expected, DAC
preserved), backlight (now `53=20` before brightness
writes, official), mode, `slice_per_pkt=2`, MULTIPLEX
assert, host-enable in bridge `.enable`, touch early hook
(`TP_LOAD_FW` in panel prepare).

Validated here (no full build, Hamza builds): panel +
touch objects compile `W=1` zero warnings (LLVM/clang 23,
local 7.2 tree), DTB builds (sleep state present in
decompiled DTB), driver init arrays byte-diff 82/82 exact
vs dtsi standard on-command, packed PPS == vendor PPS
bytes host-side, `bash -n scripts/setup-and-build.sh`,
secret scan clean. Version `m5.28 -> m5.29` (VER + config
log line).

## Build (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

Lockscreen photo (colors), slide-up unlock, power wake,
volume up/down, and:

```bash
dmesg | grep -iE "ili7807s|chip PID|touch FW|ESD"
cat /sys/kernel/debug/ili7807s/status
cat /proc/interrupts | grep ili7807s
```

Expect dummy `A55A5AA5`, `chip PID=... id=7807`,
`touch FW uploaded and running ... chipselect=0`,
`standard PPS packed ... match_vendor=1`, ESD `80 03 06`,
reports > 0 and IRQ count rising after touching.
If still pink: `oscaro-color-bars` photo.

Unproven until device test: CS0 assertion answering
(dummy/PID), standard-sequence colors (pink gone?),
standard PPS after display-on, slide-up unlock/report
orientation, power wake, volume keys.
