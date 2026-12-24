# Oscar o hardware map — display / touch / keys / cameras

Traced 2026-12-24 from OnePlusOSS (`oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g`)
+ Lineage downstream DT (identical panel/camera files). Hamza unit:
prjname 21341, dtsi_no 21707, CPH2409, SM6375/holi. Downstream touch/display/
camera driver sources are NOT in either tree (devicetree + arch only), so
protocol-level items are marked unknown, not guessed.

## Display — ILI7807S (works, color wrong)

- Panel `dsi-panel-oplus21707-dsbj-ili7807s-fhd_plus-144fps-video.dtsi`:
  video mode, 24bpp, `rgb_swap_rgb` (no swap), burst, 4 lanes (:5-21);
  1080x2412@120, hfp120 hbp117 hpw20, vbp36 vfp40 vpw4 (:44-55);
  reset gpio100 seq <1 5><0 5><1 5>, TE gpio23 (:24,315-317);
  DCS backlight 13..4095, default 1801 (:307-313); ENP gpio53/ENN gpio99
  LCD bias (overlay-common lcd_client).
- DSC: slice 540x12, slice-per-pkt 2, 8bpc/8bpp, block prediction
  (:284-290). PPS in standard on-command via vendor page 0x17 reg 0x20
  (:121-136): DSC1.1, convert_rgb=1 (PPS[4]=0x30), pic 1080x2412.
  Packed PPS from our driver config verified byte-identical 128/128;
  msm host forces encoder convert_rgb=1 too. Magenta is therefore
  decoder PPS *selection*, not PPS values: M5.16 sends verbatim vendor
  PPS + compression selector 1 (il79900a precedent), was selector 0.
  If still magenta: move PPS after display-on, then drop soft-slice
  MULTIPLEX bit, then `oscaro-color-bars` photo decides transform.
- Two on-commands: `qcom,mdss-dsi-on-command` (with vendor PPS) and
  `qcom,oplus-mdss-dsi-on-command` (no PPS; our driver base + inserted PPS).
- State: Phosh lockscreen full-width (M5.14+), magenta, jerky llvmpipe
  (GPU/GMU disabled, zap missing). Power locks, wake unproven —
  prepare/unprepare now log to dmesg for wake trace.

## Touch — Ilitek ILI7807S SPI (IRQ 0)

- Overlay-common:614-673: `ilitek,ili7807s@1` qupv3_se2_spi, 15 MHz,
  reset gpio21, irq gpio22, cs gpio57, 10 touches, tx-rx 16x36,
  panel coords 4320x9648, display 1080x2412, incell.
  Alternate td4377@0 9.6 MHz same wiring (fitted IC unconfirmed).
- M5.16 fixes vs M5.15: reset polarity ACTIVE_HIGH (overlay reset-gpio
  flags 0 :622, poweron pinctrl output-low :266-278; M5.15 ACTIVE_LOW
  held IC in reset), SPI gpio46 qup02 mux added (was 45/56/57 only,
  overlay :427-468), irq gpio level logged correctly.
- Firmware extracted+CRC-verified 2026-12-24: ilitek@1
  firmware-data-0 = 139520 bytes, crc32 `4151335b`, sha256
  `1c0f9a4c...d6a4b`; synaptics@0 (td4377 alt) = 153759 bytes,
  crc32 `3d38a026`. `scripts/extract-touch-fw.py <tp.dtsi>`
  extracts to `src/firmware-cache/` (never commit blobs); build
  copies ilitek blob into initramfs `lib/firmware/ilitek/`.
  Driver loads+CRC-checks it and registers a drm_panel_follower
  (panel_prepared: reset+fw load, unpreparing: assert reset) per
  `lcd_trigger_load_tp_fw_support`. Upload protocol still unknown.
- Still missing/unknown: firmware upload protocol, `noflash_support`
  + `fw_update_in_probe_with_headfile` + `lcd_trigger_load_tp_fw_support`
  (:640,663,669-670) — IC likely needs FW upload (blob in
  oscar-21707-tp.dtsi, do not commit) before it reports/IRQ. SPI mode,
  report format, IRQ trigger (overlay interrupts=<22 0x0>) unknown.
  Touch power = panel rails (incell, no supplies in touch node).

## Keys — exact mapping (21707)

- Power: PM6125 PON pwrkey = KEY_POWER (mainline pm6125.dtsi:52-60).
- Volume Up: pmr735a gpio1 (overlay-common:56-64; node named vol_down,
  code KEY_VOLUMEUP is authoritative).
- Volume Down: PON resin (overlay-common:96-100, KEY_VOLUMEDOWN).
- The 21141-21341 overlay flips both codes but is dtsi_no 21141, not
  Hamza's 21707 — do not apply. M5.16 swaps our codes to the above.
- All three IRQs fire on device (pwrkey/resin/vol in /proc/interrupts).
  No visible vol response on lockscreen = userspace (no audio/gsd),
  verify with evtest. Power wake = Phosh blank/unblank or panel
  re-prepare, not PON DT (logind HandlePowerKey=ignore, phosh locks).

## Cameras — mapped, no mainline path yet

Source `oscar/camera/holi-camera-sensor-qrd.dtsi` (OnePlusOSS = Lineage).
Sensor models/I2C addresses/lane counts are NOT in DT (generic
`qcom,cam-sensor`, CamX userspace holds identity) — unknown, not guessed.

| cell | position | CSIPHY | CCI | MCLK | reset | extras |
|---|---|---|---|---|---|---|
| 0 | rear main | 1 | cci0 m0 gpio39/40 | MCLK0 gpio29 | gpio34 | actuator, eeprom, flash |
| 1 | rear aux wide | 2 | cci0 m1 gpio41/42 | MCLK2 gpio31 | gpio36 | eeprom, flash |
| 2 | front | 3 | cci0 m1 gpio41/42 | MCLK3 gpio32 | gpio37 | eeprom |
| 3 | rear aux2 | 0 | cci1 m0 gpio43/44 | MCLK1 gpio30 | gpio35 | eeprom, flash |

- All MCLK 24 MHz. Flash I2C 0x63 on cci1, FLASH_EN gpio51,
  FLASH_NOW gpio119, cam_vdig pm6125_l3 1.1V. No OIS. Actuator only
  rear main. Sensor rails commented out downstream; orphan
  camera_vana_rear 1.8V gpio89, WL2868C i2c@2f qupv3_se10 en gpio58
  (consumer unproven: camera and/or panel bias).
- SoC: 4x CSIPHY v1.2.1 0x05C52000+, CCI0 0x05C1B000 / CCI1 0x05C1C000,
  TFE530/CSID530 ISP. Mainline 7.2: no SM6375 CAMSS (TFE530 unsupported),
  no sm6375 CCI compatible (i2c-qcom-cci driver exists), GCC camss
  MCLK/GDSC + pinctrl cam_mclk/cci_i2c present. Our DTS: zero camera
  nodes. Unblock: sensor IDs from vendor CamX modules / stock dumpsys,
  then CCI compatible + CAMSS TFE work (large).
