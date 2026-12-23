# Oscar o M5 part A — panel / DPU (staged, not integrated, not flashed)

Files:
- `panel-ilitek-ili7807s.c` — mainline-style panel driver, based on
  `panel-novatek-nt36672a.c` structure + DSC from
  `panel-ilitek-ili9882t.c`/`panel-himax-hx83121a.c`.
- `mdss-dsi.dtsi.txt` — dispcc/mdss/dpu/dsi0/dsi-phy/panel DTS
  fragment with downstream→mainline mapping in the header.
- `oscaro-m5.fragment` — config symbols (below).

## Traced facts (OnePlusOSS fd3d8a9b)
Panel `DISP/dsi-panel-oplus21707-dsbj-ili7807s-fhd_plus-144fps-video.dtsi`:
video/burst/24bpp/4-lane :5-21, reset seq <1 5>,<0 5>,<1 5> :24,
TE pin+DCS :35-38, 1080x2412@120 hfp120/hbp117/hpw20
vbp36/vfp40/vpw4 68x153mm :40-55, oplus on-cmds :163-239 (65 pkts,
LP :273-275), off-cmds :241-244, DSC 540x12/2-per-pkt/8bpc/8bpp/
block-pred :284-290, DCS backlight 13..4095 normal-max 3320
default 1801 :307-313, TE gpio23/reset gpio100 always-on :315-317,
labibb supply :306, dfps 120/90/60/50/48/30 :331, phy-timings :382,
vddi/vddr 1.65/1.8/1.95V :391-394.
DSC PPS decoded from standard on-cmd PPS payload :121-136
(1.1, convert_rgb, chunk 540, rc params — full list in driver).
SDE: `DISP/holi-sde-common.dtsi` mdp@5e00000/irq186 :4-18,
dsi0@5e94000 irq4 :171-181, phy@5e94400 :212-221;
`DISP/holi-sde.dtsi` mdp clocks/sde-vdd :90-107, dsi0
vdda-1p2=L22A/refgen/byte-pixel clocks :132-143, phy vdda-0p9
:145-151; `DISP/blair-sde.dtsi` vdda-1p2=L4A :3-5, phy v4.1 regs
0x5e94400/0x800,0x5e94900/0x264,0x5f01004/0x8,0x5e94200/0x100,
lane-config, vdda-0p9=S1E_LEVEL SVS_L1..TURBO_L1 :7-39.
dispcc `DT/qcom/blair.dtsi:1238-1249` 0x5f00000/0x20000,
vdd_cx=S2E, clocks xo+gpll0_div. Bias ENP53/ENN99 + WL2868C@2f:
`DT/oscar/holi-oscar-overlay-common.dtsi:81-88,486-541,682-700`.
Supplies vddio 1.8V/62mA, lab/ibb 4.6–6.0V:
`DISP/holi-sde-display-common.dtsi:123-155`.

Mainline already has: `qcom,sm6375-mdss` (msm_mdss data_76k8),
`qcom,sm6375-dpu` catalog (DSC_0, INTF_1 DSI, 1 LM/CTL),
`qcom,sm6375-dsi-phy-7nm` with V4_1 quirk + io_start 0x5e94400,
`qcom,sm6375-dispcc`, binding examples with exact sm6375 regs.
Templates used: sm6350.dtsi + kodiak.dtsi (sc7280) mdss blocks.

## Driver decisions
- oplus on-command verbatim (generated from file, 65 packets);
  PPS + compression-mode inserted after sleep-out because mainline
  msm host does not send PPS (downstream host does; standard
  sequence carries PPS at that position). UNPROVEN.
- Single 120Hz mode, clock 399816kHz = 1337×2492×120.
  dfps/60Hz not implemented (panel FR_sel reg in init is 120).
- DCS backlight raw 13..4095, default 1801, nonzero <13 clamps.
- Supplies optional (rails untraced); enp/enn toggled ENP→ENN,
  20ms post-on sleeps from labibb entry. UNPROVEN sequencing.
- TE gpio claimed input only (no mainline consumer).

## Integration snippets (kernel tree not edited)
Kconfig `drivers/gpu/drm/panel/Kconfig`:
```
config DRM_PANEL_ILITEK_ILI7807S
	tristate "Ilitek ILI7807S DSI panel"
	depends on GPIOLIB && OF && DRM_MIPI_DSI
	depends on BACKLIGHT_CLASS_DEVICE
	select DRM_DISPLAY_DSC_HELPER
	help
	  Say Y here to enable support for Ilitek ILI7807S panels,
	  e.g. the DSJM 1080x2412 DSC video panel in the OnePlus
	  Nord CE 2 Lite 5G.
```
Makefile `drivers/gpu/drm/panel/Makefile`:
```
obj-$(CONFIG_DRM_PANEL_ILITEK_ILI7807S) += panel-ilitek-ili7807s.o
```
Binding: new `Documentation/devicetree/bindings/display/panel/
ilitek,ili7807s.yaml` needed (compatible dsjm,ili7807s /
ilitek,ili7807s; reset/te/enp/enn gpios; vddio/lab/ibb supplies;
port endpoint). Not written — do with integration.

## Config symbols
See `oscaro-m5.fragment`: DRM_MSM, DRM_MSM_DPU, DRM_MSM_DSI,
DRM_MSM_DSI_7NM_PHY, SM_DISPCC_6375 (already y),
DRM_PANEL_ILITEK_ILI7807S (new), BACKLIGHT_CLASS_DEVICE,
DRM_DISPLAY_DSC_HELPER, DRM_MIPI_DSI, DRM_FBDEV_EMULATION,
FRAMEBUFFER_CONSOLE — all =y. M4 config has DRM_MSM unset.

## Unproven / risks
1. Fitted panel variant on Hamza unit (ILI7807S vs TD4377 alt).
2. MDSS irq SPI186 (downstream) vs SPI83 (binding example).
3. vddio/lab/ibb physical rails + WL2868C/ENP/ENN sequencing;
   panel may only work while bootloader bias state persists.
4. PPS insertion + DSC link rate (downstream dyn-clk list
   1107046080/1117009376 at panel :336 vs computed ~800Mbps/lane
   at 120Hz DSC — host may need the higher rate).
5. No interconnect nodes in sm6375.dtsi → no BW voting.
6. vdda-1p2 (L4A) and phy vdda-0p9 (S1E/MX) have no direct
   mainline consumer; refgen always-on kept from M4.1.
7. Panel driver compile-checked and DTS fragment dtc-checked
   merged with M4.1 DTS (in /tmp, staged dispcc removed);
   no boot, no flashing.
