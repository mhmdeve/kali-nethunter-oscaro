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

## Touch — Novatek NT36672C SPI (M5.19, device test pending)

- Identity corrected 2026-12-24 from Hamza unit log: cmdline
  `oplus_bsp_tp_custom...ili7807s...:tp_nt36672c_tm`. The 21707
  overlay describes ilitek@1 + synaptics@0 alternates, but the
  fitted IC is NT36672C Tianma: Ilitek ICE dummy read returned
  0x00000000, FW upload failed -19, IRQ22 pulsed every ~4.39 s
  with zero reports. Ilitek driver replaced (file kept in repo,
  unused; snapshot pushes cannot delete).
- Downstream driver: OnePlusOSS modules repo
  `oplus_touchscreen_v2/Novatek/NT36672C_noflash/` + util_interface
  SPI framing. Compatible `novatek,nf_nt36672c`, reg 0, SPI mode 0,
  15 MHz (colombo novatek@0 DT, tp_type=7 TM), irq gpio22,
  reset gpio21 physical active-low, cs gpio57, 1080x2412, 10 touches.
- SPI framing exact: write first byte |= 0x80; read first byte
  &= 0x7F, len+1 transfer, payload at rx[2..]. Page set
  `[0xFF, addr>>15, addr>>7]`, offset addr&0x7F.
- Chip trim id at page 0x1F600 offset 0x4E after bootloader reset
  (0x3F0FE=0x69): {0x0C,*,*,0x72,0x66,0x03}. Event buf 0x22D00,
  host cmd 0x50, reset-complete 0x60 (0xA0..0xAF), fw-info 0x78.
- No-flash FW: stock `odm/firmware/tp/21708/FW_NF_NT36672C_TIANMA.img`
  (Lineage proprietary-files; 21707 dir has only ILI/TD4377).
  FwUp container: 0x50 header, inner size at +0x0c, 0x80 sig tail;
  inner 139264 B, NVT end flag, bin checksum verified.
  `scripts/extract-touch-fw.py` strips/verifies at build, blob
  never committed. Upload: bin-header partitions (ILM SRAM 0,
  DLM SRAM 0x27040, info sections), 512 B chunks, HW CRC banks
  (ILM/DLM des/len/golden 0x3F1xx), BLD CRC enable 0x3F30E bit7,
  fw-crc cmd 0xAE, boot-ready 0x3F10D, reset-state poll, fw-info.
  Panel follower re-uploads on wake; unprepare = sleep cmd 0x11
  + assert reset.
- Report: 79 B read, checksum byte 65 (negated sum of bytes 1..64),
  10x6 B records at offset 1: id=byte>>3 -1, state byte&7 in
  {1,2}; normal x=(b1<<4)|(b3>>4) y=(b2<<4)|(b3&0xF) w=b4
  p=b5 (+hi bytes 63/64 for fingers 0/1, cap 1000); high-reso
  (fw_eventbuf_prot 0xF1) x/y be16 panel coords 4320x9648 scaled
  to display; normal protocol assumed display pixels.
  WDT pattern 0xFD/0xFE x6 -> reload; ESD 0x77 x6 -> ignore.
- M5.19/M5.20 device: chip id 00x6, CRC 0, IRQ periodic, reports 0
  (15MHz native CS and 9.6MHz GPIO CS both zero). Root suspect
  M5.21: panel vddio L13A (holi-sde-display vddio-supply, labibb
  1.8V/62mA) was never connected in our DTS, so touch IO rail had
  no consumer; downstream touch power is vcc_1v8 1.8V/200mA +
  vdd_2v8 (common driver), reset release = gpio21 high, SPI mode 0
  chip_select 0, CS gpio57 qup02 hardware (cs-gpio prop is display
  LCD_CTL_CS bookkeeping). M5.21 wires L13A to panel vddio + touch
  vcc_1v8, native CS restored.
- Unproven until Hamza tests: chip-id answer, CRC/reset-state,
  fw-info, orientation, wake re-upload. Debug:
  `dmesg | grep -i nt36672c`, `/sys/kernel/debug/nt36672c/status`,
  `reload_fw`, `trigger_read`.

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
