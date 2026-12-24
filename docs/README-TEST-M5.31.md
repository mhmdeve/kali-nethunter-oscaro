# M5.31 test — standard on-command verbatim, pink display

## Device evidence (M5.30)

Touch works (PID + reports). Display visible 1080x2412@120
but pink/magenta flat areas, detailed wallpaper boxes show
real colors flickering, white text white.

## Read official whole, no guessing

Panel dtsi (OnePlusOSS sm6375 nord_ce_2_lite branch):
standard on-command 82 cmds (dtsi:56-162, vendor PPS page
0x17 inline after sleep-out), oplus on-command 65 cmds
(dtsi:163-239, no PPS, ESD page06 + SSC page0b, different
page03 CABC/gamma table). Downstream dsi_panel/techpack
code is absent from official repos, so which sequence the
host selects is unproven — not guessed.

M5.28/M5.30 sent a hybrid in neither sequence: oplus 65 +
vendor PPS spliced in. M5.29 sent standard 82 plus extra
standard PPS 0x0A + 53=20 and went black with PLL lock
fail; M5.30 added the PLL always-reprogram fix but
reverted to the oplus hybrid in the same step. So the
standard sequence alone was never cleanly tested.

DSC/PPS/encoder traced exact: 540x12, slice-per-pkt 2,
8bpc/8bpp, convert_rgb=1, block_pred, RGB888, vendor PPS
byte-identical, host recomputes RC to downstream values.
Pink transform (white stays white, flat pink, detail
colorful) does not fit green-loss or convert_rgb mismatch.

## Change (one variable vs M5.30)

Panel prepare sends the standard 82 commands verbatim in
order, vendor PPS inline at official position. Oplus-only
regs removed (ESD 48/4d/4e/c7, 84=02, 86=47/87=56/af=18,
oplus 8c..9f table, SSC e7/e8). No standard PPS 0x0A, no
compression selector, no 53=20 added. Touch early hook,
bias, supplies, backlight, ESD log, PLL fix all kept.

Validated here (no full build, Hamza builds): driver init
payloads parsed and compared vs official dtsi standard
on-command: 82/82 byte-exact; `bash -n` setup script;
secret scan clean. Version m5.30 -> m5.31.

## Build (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

Lockscreen photo (colors), slide-up unlock, power wake,
volume, then `oscaro-color-bars` photo (decisive: RED/
BLUE swapped + WHITE white = R/B swap; all bands correct
= phoc format only; GREEN black = green zeroed), and:

```bash
dmesg | grep -iE "ili7807s|chip PID|touch FW|ESD|pll|dsi_err"
cat /sys/kernel/debug/ili7807s/status
```

Expect visible lockscreen, ESD 80 03 06, reports > 0, no
PLL lock fail. If still pink + color-bars correct, fault
is phoc buffer format, not panel/DSC — send bars photo +
phoc log fourcc line. If still pink + bars swapped, next
is oplus 65 verbatim + standard PPS 0x0A only.

Unproven until device test: standard-sequence colors,
unlock, wake/volume.
