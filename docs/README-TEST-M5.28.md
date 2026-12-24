# M5.28 test — read all official touch + display, copy exact

Hamza instruction: read whole official structure, no guessing,
copy same driver and use. Sources read whole 2026-12-24:
`vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/`
(ilitek7807s qcom/ic/fw + common driver, branch
`oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g`), oscar
overlay-common, panel dtsi, display-common/sde dtsi.
Literal 985 KB oplus framework (proc 0666, netlink, /sdcard
paths, health/prevention/autotest) is not copied into Kali —
attack surface Android never exposed; core protocol in our
driver was verified line-for-line identical (framing, ICE,
dummy/PID, container, IRAM chunking/CRC, report decode).
Every deviation found around it is fixed below.

## Touch fixes (official exact)

- CS gpio57: official requests it as GPIO and drives high
  (`tp_control_cs_gpio`, LCD_CTL_CS_ON; common_driver.c:
  1733-1741,3891-3895,4324-4348). Ours let GENI CS0 toggle
  it. Now: reg=<1> (official ilitek@1), gpio57 out of qup02
  mux, GPIO output-high at probe.
- Upload timing: official TP_LOAD_FW inside panel power-on,
  after bias + panel reset + CS_ON, before on-command.
  Ours uploaded after display-on + backlight (TDDI reset
  while decoding DSC). Now panel prepare calls
  `ili7807s_touch_load_fw()` at the official point;
  follower remains fallback.
- No post-upload SPI info queries (official info_from_hex:
  fw_info[] only). Removed ours (0xF6 x4).
- Dummy/PID failure logs only, upload anyway, retry 3x
  (official). eng_flow dummy readback skips upload.
- ignore_first_irq set before reset (official).
- operate_mode_switch 5 writes after upload (oscar
  defaults): edge_palm, charger, ear_phone, smooth,
  sensitive.
- SPI ACK error -> full FW re-upload recovery (official
  DO_SPI_RECOVER), rate-limited 5 s.
- touch_major max 255 (216 was a margin). No irq wake
  (gesture off). Fresh-tree Kconfig/Makefile insert +
  asserts in setup script.

## Display fixes (official exact)

- Vendor-PPS-only: standard on-command carries only vendor
  PPS (dtsi:121-136); standard PPS 0x0a + selector 1 were
  in neither official sequence. Removed.
- Host video enable moved from bridge pre_enable to
  .enable (dsi_manager): panel prepare completes before
  HS timing. Kernel patch + idempotent setup transform.
- DSC MULTIPLEX soft-slice hard assert in setup (fail
  loud if still present).
- TE gpio23 muxed MDP_VSYNC drive2 pull-down (official),
  not GPIO-claimed. Bias ENP/ENN pull-up on-state, off
  ENN -> 5 ms -> ENP, bias DAC readback log.
- Backlight: LP brightness (bl-dsc-cmd-state), enable in
  panel .enable (delay_until_first_frame), max 3320.
- L13/L4 regulator-allow-set-load (62 mA + 200 mA loads
  silently failed before).
- ESD status read log-only after init: cmd 0x09 LP,
  expect 80 03 06 (dtsi:322-327).
- Version string fixed: VER was stuck at m5.24, now m5.28.

Validated here (no full build, Hamza builds): panel +
touch + dsi_manager objects compile W=1 zero warnings
(LLVM 23, local 7.2 tree), DTB builds, bash -n setup,
setup python transforms tested on pristine dsi_manager.

## Build (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

Lockscreen photo (colors), slide-up unlock, power wake,
volume up/down, and:

```bash
dmesg | grep -iE "ili7807s|chip PID|touch FW|TP_LOAD_FW|ESD|bias"
cat /sys/kernel/debug/ili7807s/status
cat /proc/interrupts | grep ili7807s
```

Expect `TP_LOAD_FW early hook ret=0`, `chip PID=... id=7807`,
`touch FW uploaded and running ... cs raw=1`, ESD
`80 03 06`, reports > 0 after touching. If still pink:
`oscaro-color-bars` photo.

Unproven until device test: CS-high answer, early upload,
vendor-PPS-only colors, host-enable order, report
orientation. Downstream display techpack (dsi_panel.c
host PPS position, bias program order) is not in the
official repos — marked unproven, not guessed.
