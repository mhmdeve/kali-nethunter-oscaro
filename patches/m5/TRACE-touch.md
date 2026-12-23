# M5 part B — ILI7807S touch trace (2026-12-23)

Overlay = `src/oneplusoss-devicetree/vendor/qcom/proprietary/devicetree/oscar/holi-oscar-overlay-common.dtsi`
(docs/ONEPLUSOSS-REFERENCE.md:70-81 summary confirmed against source).

## Traced facts (overlay file:line)

- SPI bus `&qupv3_se2_spi`, status ok, pinctrl active/sleep — :544-553
- Two alternates, same wiring: `synaptics,td4377@0` 9.6 MHz — :555-562;
  `ilitek,ili7807s@1` **15 MHz** — :614-621
- reset-gpio tlmm21, interrupts <22 0x0> (trigger unspecified),
  irq-gpio tlmm22, cs-gpio tlmm57 — :622-626
- max-num-support 10, tx-rx 16x36, panel-coords 4320x9648,
  display-coords 1080x2412, touchmajor-limit 0..216 — :630-636
- firmware_name `AB258_DS_ILI001` — :640; flags incl. incell_screen,
  noflash_support, fw_update_in_probe_with_headfile,
  lcd_trigger_load_tp_fw_support — :654-670
- SPI pins gpio45/56/57 + gpio46(mosi), function qup02, drive 6,
  bias-disable — :428-475 (mosi config block typo pins="gpio06" :466)
- irq pin gpio22: gpio fn, drive 8, bias-disable, input-enable — :233-244
- reset pin gpio21: poweron output-low drive 8 — :266-278;
  poweroff bias-pull-down drive 2 — :282-293
- Firmware headfile included at :552 (`oscar-21707-tp.dtsi`, 21531 lines,
  header-array blob) — do not commit/copy into repo.

## Downstream tp driver: NOT present

`src/downstream-kernel/` contains only `arch/` + top-level build files —
no `drivers/`. Only evidence of the driver is config:
`arch/arm64/configs/vendor/holi-qgki_defconfig:405,409`
CONFIG_TOUCHPANEL_ILITEK=y, CONFIG_TOUCHPANEL_ILITEK_ILITEK7807S=y
(=m in oplus_GKI.config:28-29). Mainline `ilitek_ts_i2c.c` covers
ili213x/23xx/25xx only (of_match :656-665), I2C — not usable as protocol
source for 7807S SPI. **Protocol, SPI mode, report format, reset/boot
timings, IRQ trigger, and firmware-upload requirement are all unknown.**

## Deliverables in patches/m5/

- `ilitek-ili7807s-spi.c` — probe/reset/input_mt(10 slots,1080x2412)/
  threaded IRQ + debugfs raw capture (off by default; `raw_capture`
  module param / debugfs toggle, `raw_report`, `trigger_read`, `reset`).
  `ili7807s_parse_report()` is an honest -ENOTSUPP TODO; no invented
  protocol, no input events until real captures/docs land.
- `touch-ili7807s.dtsi.snippet` — DTS correction: 9.6→15 MHz (M4.1 node
  had the td4377 value), adds missing qup02 pinmux + irq/reset pin
  states. reg=<1>/duplicated cs-gpios and EDGE_FALLING kept with
  documented reasons/uncertainty.
- `oscaro-m5-touch.config.fragment` — CONFIG_TOUCHSCREEN_ILITEK_ILI7807S_SPI=y
  (+ Kconfig/Makefile lines to add), guards for already-=y symbols
  (INPUT_EVDEV, SPI_QCOM_GENI, QCOM_GENI_SE, PINCTRL_MSM, DEBUG_FS in
  config/oscaro-m4.config).

## Validation (local only, no flashing/push, kernel tree unedited)

- Driver compiled out-of-tree against src/linux-7.2 (ARCH=arm64 LLVM=1
  W=1): `CC [M] ilitek-ili7807s-spi.o`, zero warnings. Full .ko modpost
  blocked only by missing Module.symvers in the built-in tree
  (28 unresolved-symbol warnings, expected) — compile-check only.
- checkpatch.pl --no-tree: 0 errors, 0 warnings.
- DTS: snippet appended to copy of m4.1 DTS → cpp+dtc OK (only
  pre-existing sm6375.dtsi unique_unit_address warnings); decompiled
  DTB shows touchscreen@1 spi-max-frequency <0xe4e1c0>=15000000,
  interrupts tlmm22 type2, reset tlmm21 active-low, pinctrl applied.

## Next steps to real touch

1. Boot M5 with driver built-in; check probe log + debugfs irq_count
   while touching (validates IRQ wiring/trigger; try LEVEL_LOW if wrong).
2. Enable raw_capture, capture reports at known finger positions
   (corners/centre, 1 vs 2 fingers); decode format, then implement
   parse_report. If captures are all 0x00/0xff, suspect firmware
   upload (AB258_DS_ILI001 headfile) or SPI mode — try mode 3 via
   spi-cpha/spi-cpol before assuming dead IC. Also confirm fitted
   variant is really ili7807s, not td4377 (docs/...:134).
