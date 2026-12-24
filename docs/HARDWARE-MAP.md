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
  msm host forces encoder convert_rgb=1 too, and its RC recompute
  yields downstream exact values (final_offset 4336, nfl 2235,
  slice_bpg 2170, scale_inc 287, dec_delay 526 — recomputed
  2026-12-24, stale 4300 claim dropped). Magenta is therefore
  decoder PPS *selection/latching*, not PPS values: M5.16 verbatim
  vendor PPS + selector 1 still pink, plus flickering color boxes
  in detailed background, flat white text/spinner white, video wake
  OK. M5.17 moves PPS+compression after display-on, LP (oplus
  on-command :163-239 has no PPS — downstream host sends it after
  panel enable; bl-dsc-cmd-state LP :314; sw43408 precedent).
  M5.17 PPS-after-display-on still pink. M5.18 drops the
  soft-slice MULTIPLEX bit (invented M5.9, upstream sets it only
  for DSC merge topology; setup script reverts it in existing
  incremental trees too). If still magenta/flicker, or width
  regresses, `oscaro-color-bars` photo decides transform.
- Two on-commands: `qcom,mdss-dsi-on-command` (with vendor PPS) and
  `qcom,oplus-mdss-dsi-on-command` (no PPS; our driver base + inserted PPS).
- State: Phosh lockscreen full-width (M5.14+), magenta, jerky llvmpipe
  (GPU/GMU disabled, zap missing). Power locks, wake unproven —
  prepare/unprepare now log to dmesg for wake trace.

## Touch — Ilitek ILI7807S SPI (full driver, device test pending)

- Overlay-common:614-673: `ilitek,ili7807s@1` qupv3_se2_spi, 15 MHz,
  reset gpio21, irq gpio22, cs gpio57, 10 touches, tx-rx 16x36,
  panel coords 4320x9648, display 1080x2412, incell.
  Alternate td4377@0 9.6 MHz same wiring (fitted IC unconfirmed;
  driver now reads chip PID and fails loud if not 0x7807).
- Downstream driver found 2026-12-24 in OnePlusOSS
  `android_kernel_modules_and_devicetree_oneplus_sm6375` branch
  `oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g`,
  `vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/ilitek/ilitek7807s/`
  (the msm-5.4 repo only has a symlink to it). Protocol, all traced
  file:line in the driver header: SPI mode 0, effective 10 MHz
  (freq[SPI_CLK=9] overrides DT 15 MHz), write `[82 len_be16 payload]`,
  read `[83 0..]` ACK 0xA3 at rx[1] payload rx[3..], ICE mode for
  chip-ID/IRAM, IRQ falling (irq-gpio flags 0x2002), reset physical
  active-low 1/5/10 ms (M5.16 ACTIVE_HIGH held IC in reset = IRQ 0;
  DTS fixed back to ACTIVE_LOW).
- No-flash: AP firmware host-downloaded to IRAM on every panel
  power-on (`lcd_trigger_load_tp_fw_support` -> drm_panel_follower
  re-upload; unprepare = sleep-deep cmd + assert reset). Blob
  AB258_DS_ILI001 139520 B crc32 `4151335b` is an ILI container:
  AP 81920 B -> IRAM 0, DATA 8192 B -> 0x20900, TUNING 512 B ->
  0x20700 (MP/GESTURE blocks not uploaded in AP mode), per-block
  MSB-CRC32 + HW DMA CRC verify, code reset 0x40040=0xAE.
  Core 1.6.0.0, protocol 5.6.0, report-by-pixel.
- Report: 72 B id 0x5B, 10x5 B points at offset 4 (id byte + 3
  info bytes; x/y be16 panel pixels, major), negated-sum
  checksum; scaled to 1080x2412 input. 43 B id 0x5A low-res
  format decoded as fallback. M5.17 offset 3 = one-byte shift =
  rotated/garbage touch on device; fixed M5.18. No swap/invert
  downstream (common driver straight to ABS_MT_POSITION_X/Y,
  abs max panel-coords; overlay has no swap/invert props).
- Build is automatic: `setup-and-build.sh` fetches
  `oscar-21707-tp.dtsi` from OnePlusOSS once into
  `src/firmware-cache/` (gitignored), runs
  `scripts/extract-touch-fw.py` (CRC-verified) every build, puts
  the blob in initramfs `lib/firmware/ilitek/`, fails loud if
  missing. Just `git pull && bash scripts/build-and-flash.sh`.
  Never commit the blob/dtsi.
- Unproven until Hamza tests: chip PID answer, DMA CRC pass,
  info-query INT pulses, first report id/checksum, coordinate
  orientation/scale, wake re-upload. Debug: `dmesg | grep -i ili7807`,
  `/sys/kernel/debug/ili7807s/status`, `reload_fw`, `trigger_read`.

## Keys — exact mapping (21707)

- Power: PM6125 PON pwrkey = KEY_POWER (mainline pm6125.dtsi:52-60).
- Volume Down: pmr735a gpio1 (overlay-common:56-64 node vol_down /
  label volume_down, but code KEY_VOLUMEUP there is flipped).
- Volume Up: PON resin (overlay-common:96-100 code KEY_VOLUMEDOWN,
  also flipped).
- The 21141-21341 overlay flips both codes back to physical.
  M5.16 followed overlay-common codes; M5.17 device test volume
  inverted (dummy output), so M5.18 swaps back to physical above.
- All three IRQs fire on device; volume dummy output shows in
  Phosh. Power wake works (M5.16 video).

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
