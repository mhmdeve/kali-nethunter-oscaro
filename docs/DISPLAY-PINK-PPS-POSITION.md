# Display pink — PPS position restored to official (untested combination)

Symptom: Phosh lockscreen pink/magenta full-width, flickering color
boxes showing real wallpaper, flat white text/spinner white.

## Verified exact (no deviation, no change)

- Oplus on-command payloads (panel dtsi:163-239, 65 cmds) ==
  `ili7807s_init_pre_pps` + `ili7807s_init_post_pps`, byte-for-byte,
  waits 63 ms after sleep-out / 3 ms after display-on included.
  Off-command (:241-244) exact. Vendor PPS payload (:121-136,
  134 B) == driver `vendor_pps[]` byte-for-byte.
- DSC config (:284-290 slice 540x12, 2/pkt, 8bpc/8bpp, block pred)
  == driver config; PPS[4]=0x30 convert_rgb+block_pred. Mainline
  host `dsi_populate_dsc_params` forces convert_rgb=1 and its RC
  recompute yields downstream exact final_offset 4336, nfl 2235,
  slice_bpg 2170, scale_inc 287, dec_delay 526, so packed standard
  PPS == downstream PPS 128/128 and encoder/decoder PPS agree.
- Mode 1080x2412@120 hfp120 hbp117 hpw20 vbp36 vfp40 vpw4
  (:44-55), clock 399816 kHz; DSC-adjusted pclk 184.5 MHz,
  bitclk 1.107 Gbps == dyn-clk list (:338). Burst, 4 lanes,
  rgb_swap_rgb/no swap, BLLP+EOF power stop (host always sets),
  clock non-continuous, LP commands, slice-per-pkt 2
  (bytes_per_pkt 1080, pkt_per_line 1).
- DPU catalog vs holi-sde-common.dtsi: CTL/LM/DSPP/PP/DSC/INTF/
  SSPP offsets all match (downstream offsets are mdp-relative,
  mainline base is mdp+0x1000); PCC 0x1700/GC 0x17c0, VIG CSC
  0x1a00/qseed 0xa00 match; topology 1 LM/1 DSC/1 INTF
  (:386-387 display-topology <1 1 1>). DSI ctrl v2.4
  (holi-sde-common:172) => wide-bus off in mainline
  (>= v2.5 gate), consistent with no downstream wide-bus prop.
- Supplies: vddio L13A 1.8 V/62 mA post-on 20 ms (labibb entry,
  holi-sde-display-common:123-155), lab/ibb replaced by external
  bias ENP53/ENN99 + I2C 0x3e +-5.5 V (overlay-common:81-88,
  486-541, 676-700). Reset <1 5><0 5><1 5> (:24) exact.

## Deviations fixed in patches/m5/panel-ilitek-ili7807s.c

1. **PPS position**: was after display-on (M5.17, sw43408
   precedent). Official standard on-command puts vendor PPS
   after sleep-out, before post regs + display-on (:118-140);
   oplus on-command omits PPS (host sends it, position not in
   tree — downstream display driver source absent locally).
   History: PPS-here + invented DSC MULTIPLEX (M5.15/16) pink;
   PPS-after-display-on + MULTIPLEX (M5.17) pink; PPS-after +
   MULTIPLEX dropped (M5.18+) pink. PPS-here + MULTIPLEX off
   is the untested official combination. Vendor PPS +
   standard PPS + compression selector 1 now sent there, LP.
2. **Init delay**: `qcom,mdss-dsi-init-delay-us=<1000>` (:31)
   was missing after reset; added 1 ms.
3. **Pre-backlight delay**: `oplus,mdss-dsi-pre-bl-delay-ms=
   <30>` (:302-303) was missing; added 30 ms before
   backlight_enable.
4. **Post-panel-on page 0** (:245-247) now after display-on
   (was after vendor PPS).

## Known remaining deviations (not changed, no official API)

- PHY timings: downstream phy-timings [00 24 0A 0A 1A 18 0A 0A
  09 02 04 00 1E 0F], t-clk-pre 0x1E/t-clk-post 0x0F
  (:380-387). Mainline v4 calc at 1.107 Gbps gives clk_pre 32,
  clk_post 25, hs_exit 38 (vs 26), hs_zero 36 (vs 24),
  hs_rqst 6 (vs 9); clk_zero/clk_prepare/hs_prepare/hs_trail
  match. No per-panel phy-timing API in mainline msm; longer
  clk_pre/post is the safe direction, not changed.
- Downstream PHY strength/lane-config/regulator-settings/SSC
  down-spread (blair-sde.dtsi, holi-sde.dtsi) have no mainline
  equivalent; 7nm v4.1 quirk path used.
- DFPS list (:331), ESD status check (:320-325), CABC/gamma
  switching, brightness remapping not implemented; none explain
  magenta+flicker boxes.
- Bias program order (ENP->1 ms->ENN->I2C program) unproven:
  downstream dsi_panel.c/lcd_bias source not in local trees.

## Test (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

Photo lockscreen (colors + flicker boxes), power lock/wake,
photo again. If still pink: `oscaro-color-bars`, photo bands —
that decides green-zeroed vs convert_rgb mismatch vs
compositor-only, per docs/COLOR-BARS.md. Do not change PPS
again without bars evidence.
