// SPDX-License-Identifier: GPL-2.0-only
/*
 * Ilitek ILI7807S DSI panel driver (OnePlus Nord CE 2 Lite 5G, oscaro)
 *
 * Structure based on panel-novatek-nt36672a.c; DSC handling follows
 * panel-ilitek-ili9882t.c / panel-himax-hx83121a.c.
 *
 * All panel values are traced from OnePlusOSS (branch
 * oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g, fd3d8a9b):
 *   DISP/dsi-panel-oplus21707-dsbj-ili7807s-fhd_plus-144fps-video.dtsi
 *     video mode, 24bpp, burst, 4 lanes          :5-21
 *     reset sequence <1 5>,<0 5>,<1 5>           :24
 *     TE pin + DCS TE, TE gpio23, reset gpio100  :35-38,315-317
 *     1080x2412@120, hfp120 hbp117 hpw20,
 *       vbp36 vfp40 vpw4, 68x153mm              :40-55
 *     standard on-command sequence (LP)          :56-162,273
 *     (M5.31: standard 82-cmd verbatim, vendor PPS inline.
 *      M5.28/30 oplus 65-cmd + spliced vendor PPS = hybrid in
 *      neither official sequence, visible pink, touch works.
 *      M5.29 standard + extra std PPS + 53=20 = black/PLL
 *      fail; PLL always-reprogram fix landed M5.30, so the
 *      standard sequence alone was never cleanly tested.)
 *     off-command sequence                       :241-244
 *     DSC slice 540x12, 2/pkt, 8bpc/8bpp,
 *       block prediction                         :284-290
 *     DCS backlight 13..4095, normal max 3320,
 *       default 1801                             :307-313
 *     supplies vddio 1.8V/62mA, lab/ibb
 *       4.6-6.0V (labibb entry)                  :306 +
 *       holi-sde-display-common.dtsi:123-155
 *   DSC PPS parameters decoded from the standard on-command PPS
 *   payload in the same file                     :121-136
 *     (the oplus on-command omits PPS because the downstream host
 *      sends it; mainline msm does not, so this driver sends PPS +
 *      compression-mode after sleep-out, at the same position the
 *      standard sequence carries the PPS long-write)
 *
 * M5.33 FLICKER interim 60Hz DFPS (FR_sel 0x02, vfp 2532)
 * FAILED on device: noise/static screen. M5.34 reverts FR_sel
 * to 0x00 exact (proven M5.32) and uses the official DFPS
 * 90Hz porch point instead: panel dtsi fps-update is
 * "dfps_immediate_porch_mode_vfp", supported list
 * <120 90 60 50 48 30> (:330-331), and FR_sel has no 90 code
 * (00:120 01:144 02:60, :156) -- 90Hz is vfp-only. vfp
 * 40->871, vtotal 2492->3323, clock 399816kHz + h-timings
 * unchanged: 399816/(1337x3323) = 89.99Hz. llvmpipe (GPU
 * disabled) gets 11.1ms frame budget vs 8.33ms at 120Hz.
 * CABC (0x55) unchanged. If noise persists, revert vfp to 40
 * (exact proven 120Hz). Revert to 120Hz when the GPU lands.
 *
 * UNPROVEN on hardware: fitted panel variant (ILI7807S vs TD4377
 * alternate in the same tree), vddio/lab/ibb physical rails and
 * ENP/ENN bias sequencing (gpio53/99, oscar overlay-common:81-88,
 * 486-541,682-700), PPS insertion point, M5.34 90Hz DFPS porch mode
 * (downstream dfps 120/90/60/50/48/30 at :331, other rates not
 * implemented).
 */

#include <linux/backlight.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/i2c.h>
#include <linux/of.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/regulator/consumer.h>

#include <drm/display/drm_dsc.h>
#include <drm/display/drm_dsc_helper.h>
#include <drm/drm_mipi_dsi.h>
#include <drm/drm_modes.h>
#include <drm/drm_panel.h>

#include <video/mipi_display.h>

/*
 * LCD_CTL_TP_LOAD_FW equivalent (M5.28): touch driver exports
 * ili7807s_touch_load_fw(); weak stub keeps panel linkable
 * without touch. Called in prepare after bias + panel reset,
 * before DCS init -- official display power_on order.
 */
int ili7807s_touch_load_fw(void);
__weak int ili7807s_touch_load_fw(void)
{
	return 0;
}
int ili7807s_touch_unload_fw(void);
__weak int ili7807s_touch_unload_fw(void)
{
	return 0;
}

#define DSC_BPG_OFFSET(x)	((u8)((x) & DSC_RANGE_BPG_OFFSET_MASK))

struct ili7807s_panel {
	struct drm_panel base;
	struct mipi_dsi_device *dsi;
	struct drm_dsc_config dsc;

	struct regulator *vddio;
	struct regulator *lab;
	struct regulator *ibb;
	struct gpio_desc *reset_gpio;
	/* TE (tlmm23) is claimed as input only: mainline msm DSI has
	 * no TE-gpio consumer; downstream uses TE pin + DCS TE.
	 */
	struct gpio_desc *te_gpio;
	/* LCD bias enables (tlmm53 ENP / tlmm99 ENN), optional until
	 * the WL2868C/bias sequencing is proven.
	 */
	struct gpio_desc *enp_gpio;
	struct gpio_desc *enn_gpio;
	struct i2c_adapter *bias_i2c; /* 0x3e LCD bias, se10 */
};

static inline struct ili7807s_panel *
to_ili7807s_panel(struct drm_panel *panel)
{
	return container_of(panel, struct ili7807s_panel, base);
}

static int ili7807s_reg_enable(struct regulator *reg)
{
	return reg ? regulator_enable(reg) : 0;
}

static void ili7807s_reg_disable(struct regulator *reg)
{
	if (reg)
		regulator_disable(reg);
}

/*
 * DSC config decoded verbatim from the downstream PPS payload
 * (panel file :122-136): DSC 1.1, 8bpc, line_buf_depth 9,
 * convert_rgb + block_pred, 8bpp, pic 1080x2412, slice 540x12,
 * chunk 540, initial_xmit_delay 512, initial_dec_delay 526,
 * initial_scale_value 32, scale_inc 287, scale_dec 7,
 * first_line_bpg_offset 12, nfl_bpg_offset 2235,
 * slice_bpg_offset 2170, initial_offset 6144, final_offset 4336,
 * flatness qp 3..12, rc_model_size 8192, rc_edge_factor 6,
 * rc_quant_incr_limit 11/11, rc_tgt_offset 3/3.
 */
static const struct drm_dsc_config ili7807s_dsc = {
	.dsc_version_major = 1,
	.dsc_version_minor = 1,
	.slice_height = 12,
	.slice_width = 540, /* downstream exact, M5.9 */
	.slice_count = 2,
	.bits_per_component = 8,
	.bits_per_pixel = 8 << 4,
	.block_pred_enable = true,
	.convert_rgb = 1,
	.native_420 = false,
	.native_422 = false,
	.simple_422 = false,
	.vbr_enable = false,
	.pic_width = 1080,
	.pic_height = 2412,
	.rc_buf_thresh = { 14, 28, 42, 56, 70, 84, 98, 105,
			   112, 119, 121, 123, 125, 126 },
	.rc_model_size = 8192,
	.rc_edge_factor = 6,
	.rc_tgt_offset_high = 3,
	.rc_tgt_offset_low = 3,
	.mux_word_size = DSC_MUX_WORD_SIZE_8_10_BPC,
	.line_buf_depth = 9,
	.first_line_bpg_offset = 12,
	.initial_xmit_delay = 512,
	.initial_offset = 6144,
	.rc_quant_incr_limit0 = 11,
	.rc_quant_incr_limit1 = 11,
	.rc_range_params = {
		{ 0,  4, DSC_BPG_OFFSET(2) },
		{ 0,  4, DSC_BPG_OFFSET(0) },
		{ 1,  5, DSC_BPG_OFFSET(0) },
		{ 1,  6, DSC_BPG_OFFSET(-2) },
		{ 3,  7, DSC_BPG_OFFSET(-4) },
		{ 3,  7, DSC_BPG_OFFSET(-6) },
		{ 3,  7, DSC_BPG_OFFSET(-8) },
		{ 3,  8, DSC_BPG_OFFSET(-8) },
		{ 3,  9, DSC_BPG_OFFSET(-8) },
		{ 3, 10, DSC_BPG_OFFSET(-10) },
		{ 5, 11, DSC_BPG_OFFSET(-10) },
		{ 5, 12, DSC_BPG_OFFSET(-12) },
		{ 5, 13, DSC_BPG_OFFSET(-12) },
		{ 7, 13, DSC_BPG_OFFSET(-12) },
		{ 13, 15, DSC_BPG_OFFSET(-12) },
	},
	.slice_chunk_size = 540,
	.initial_dec_delay = 526,
	.final_offset = 4336,
	.scale_increment_interval = 287,
	.scale_decrement_interval = 7,
	.initial_scale_value = 32,
	.nfl_bpg_offset = 2235,
	.slice_bpg_offset = 2170,
	.flatness_max_qp = 12,
	.flatness_min_qp = 3,
};

/* standard on-command, part 1: up to sleep-out (panel dtsi:56-119) */
static void ili7807s_init_pre_pps(struct mipi_dsi_multi_context *ctx)
{
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x06);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x08, 0x20);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x03);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x81, 0x14);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x82, 0x15);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x83, 0x20);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x84, 0x01);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x03);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x88, 0xdb);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x89, 0xe5);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x8a, 0xed);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x8b, 0xef);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xb3, 0xe5);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa6, 0xe6);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xac, 0xfa);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa7, 0xf3);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xad, 0xe3);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x8c, 0xad);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x8d, 0xb1);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x8e, 0xb4);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x8f, 0xb7);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x90, 0xbb);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x91, 0xbf);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x92, 0xc3);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x93, 0xc7);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x94, 0xca);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x95, 0xd5);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xb4, 0xd9);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa8, 0xee);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xae, 0xde);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x96, 0x90);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x97, 0x97);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x98, 0x99);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x99, 0x9f);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x9a, 0xa3);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x9b, 0xa6);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x9c, 0xa9);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x9d, 0xbd);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x9e, 0xc2);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x9f, 0xcc);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xb5, 0xd0);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa0, 0xc0);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa1, 0x7e);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa2, 0x7e);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xb6, 0x00);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xb7, 0xd0);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xb8, 0xd0);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xb1, 0x66);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xb2, 0x66);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x86, 0x6c);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x87, 0x6c);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x06);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x3e, 0xe2);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x00);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x53, 0x24);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x55, 0x01);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x35, 0x00);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x11);
	mipi_dsi_msleep(ctx, 63);
}

/* standard on-command, part 2: after PPS, display-on (dtsi:137-162) */
static void ili7807s_init_post_pps(struct mipi_dsi_multi_context *ctx)
{
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x0e);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x21, 0x2e);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x23, 0x2e);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x41, 0x17);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x43, 0x17);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x0c);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x00, 0x3f);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x01, 0xf0);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x02, 0x3f);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x03, 0xf8);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x1e);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa4, 0x00);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa5, 0x82);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa6, 0x82);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xa7, 0x52);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xaa, 0x00);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x02);
	/* FR_sel=0x00 (120Hz base; M5.33 0x02=60Hz gave noise,
	 * M5.34 90Hz is DFPS porch-vfp only, see header) */
	mipi_dsi_dcs_write_seq_multi(ctx, 0x1b, 0x00);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x04);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xbd, 0x01);
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x00);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x29);
	mipi_dsi_msleep(ctx, 3);
}

/* off-command: page 0, display-off (0x28), sleep-in (0x10) */
static void ili7807s_off_cmds(struct mipi_dsi_multi_context *ctx)
{
	mipi_dsi_dcs_write_seq_multi(ctx, 0xff, 0x78, 0x07, 0x00);
	mipi_dsi_msleep(ctx, 1);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x28);
	mipi_dsi_msleep(ctx, 20);
	mipi_dsi_dcs_write_seq_multi(ctx, 0x10);
	mipi_dsi_msleep(ctx, 83);
}

/* M5.22: LCD bias chip I2C 0x3e (oscar overlay-common lcd_bias_i2c@3e
 * on qupv3_se10, ENP53/ENN99). Downstream dsi_panel.c project
 * 21341/21141 ili7807s: lcd_bias_set_vspn(1,0,5500) = +-5.5V, panel
 * regulators skipped. POR default is +-5.4V; program exact:
 * 0x00/0x01 DAC 0x0f = 4.0+15*0.1, 0x03=0x43, 0x04=0x01, 0x21=0.
 * WL2868C@0x2f is camera PMIC, not display/touch. */
static void ili7807s_bias_program(struct ili7807s_panel *pinfo)
{
	static const u8 regs[][2] = {
		{ 0x00, 0x0f }, { 0x01, 0x0f }, { 0x03, 0x43 },
		{ 0x04, 0x01 }, { 0x21, 0x00 },
	};
	int i;

	if (!pinfo->bias_i2c)
		return;
	for (i = 0; i < ARRAY_SIZE(regs); i++) {
		struct i2c_msg msg = {
			.addr = 0x3e, .flags = 0, .len = 2,
			.buf = (u8 *)regs[i],
		};
		int ret = i2c_transfer(pinfo->bias_i2c, &msg, 1);

		dev_info(&pinfo->dsi->dev, "lcd bias reg %02x=%02x ret %d\n",
			 regs[i][0], regs[i][1], ret);
		msleep(1);
	}
	/* Readback diagnostic: DAC regs must read 0x0f (+-5.5V). */
	for (i = 0; i < 2; i++) {
		u8 reg = i, val = 0;
		struct i2c_msg msgs[2] = {
			{ .addr = 0x3e, .flags = 0, .len = 1, .buf = &reg },
			{ .addr = 0x3e, .flags = I2C_M_RD, .len = 1, .buf = &val },
		};
		int ret = i2c_transfer(pinfo->bias_i2c, msgs, 2);

		dev_info(&pinfo->dsi->dev, "lcd bias readback reg %02x=%02x ret %d\n",
			 reg, val, ret);
	}
}

static int ili7807s_panel_prepare(struct drm_panel *panel)
{
	/* M5.16: power-button wake trace - prepare must rerun on DPMS on */
	pr_info("ili7807s: prepare (wake) start\n");
	struct ili7807s_panel *pinfo = to_ili7807s_panel(panel);
	struct mipi_dsi_multi_context ctx = { .dsi = pinfo->dsi };
	int ret;

	ret = ili7807s_reg_enable(pinfo->vddio);
	if (ret < 0)
		return ret;
	ret = ili7807s_reg_enable(pinfo->lab);
	if (ret < 0)
		goto err_vddio;
	ret = ili7807s_reg_enable(pinfo->ibb);
	if (ret < 0)
		goto err_lab;

	/* Bias enables: ENP then ENN (order/timing UNPROVEN, see header).
	 * vddio post-on sleep is 20ms in the labibb supply entry.
	 */
	msleep(20);
	if (pinfo->enp_gpio)
		gpiod_set_value_cansleep(pinfo->enp_gpio, 1);
	msleep(1); /* ENP before ENN, downstream bias sequence */
	if (pinfo->enn_gpio)
		gpiod_set_value_cansleep(pinfo->enn_gpio, 1);
	ili7807s_bias_program(pinfo);
	msleep(5);
	/* ibb post-on sleep is 20ms in the labibb supply entry. */
	msleep(20);

	/*
	 * Reset sequence <1 5>,<0 5>,<1 5> (panel file :24) with
	 * reset-gpios GPIO_ACTIVE_LOW: high, low, high on tlmm100.
	 */
	gpiod_set_value_cansleep(pinfo->reset_gpio, 0);
	usleep_range(5000, 6000);
	gpiod_set_value_cansleep(pinfo->reset_gpio, 1);
	usleep_range(5000, 6000);
	gpiod_set_value_cansleep(pinfo->reset_gpio, 0);
	usleep_range(5000, 6000);
	/* qcom,mdss-dsi-init-delay-us = <1000> (panel dtsi:31) */
	usleep_range(1000, 2000);

	/*
	 * M5.28 LCD_CTL_TP_LOAD_FW: official uploads touch FW
	 * inside panel power-on, after panel reset + CS_ON,
	 * before on-command DCS. Previously follower uploaded
	 * after display-on + backlight, resetting the TDDI
	 * while it was decoding DSC. Follower stays as fallback.
	 */
	ret = ili7807s_touch_load_fw();
	dev_info(&pinfo->dsi->dev, "TP_LOAD_FW early hook ret=%d\n", ret);

	/* on/off commands are LP mode (panel file :273-275) */
	pinfo->dsi->mode_flags |= MIPI_DSI_MODE_LPM;

	ili7807s_init_pre_pps(&ctx);

	/*
	 * M5.31: standard on-command verbatim (dtsi:56-162).
	 * Vendor PPS page 0x17 inline after sleep-out + 63 ms,
	 * before pages 0x0e/0x0c/0x1e/0x02/0x04 + display-on,
	 * LP. No standard PPS 0x0a / selector / 53=20 added:
	 * those confounded M5.29 (black + PLL fail). M5.30 PLL
	 * always-reprogram fix kept; touch hook kept.
	 */
	{
		static const u8 vendor_pps[] = {
			0x20, 0x00, 0x00, 0x00, 0x00, 0x00,
			0x11, 0x00, 0x00, 0x89, 0x30, 0x80, 0x09, 0x6c,
			0x04, 0x38, 0x00, 0x0c, 0x02, 0x1c, 0x02, 0x1c,
			0x02, 0x00, 0x02, 0x0e, 0x00, 0x20, 0x01, 0x1f,
			0x00, 0x07, 0x00, 0x0c, 0x08, 0xbb, 0x08, 0x7a,
			0x18, 0x00, 0x10, 0xf0, 0x03, 0x0c, 0x20, 0x00,
			0x06, 0x0b, 0x0b, 0x33, 0x0e, 0x1c, 0x2a, 0x38,
			0x46, 0x54, 0x62, 0x69, 0x70, 0x77, 0x79, 0x7b,
			0x7d, 0x7e, 0x01, 0x02, 0x01, 0x00, 0x09, 0x40,
			0x09, 0xbe, 0x19, 0xfc, 0x19, 0xfa, 0x19, 0xf8,
			0x1a, 0x38, 0x1a, 0x78, 0x1a, 0xb6, 0x2a, 0xf6,
			0x2b, 0x34, 0x2b, 0x74, 0x3b, 0x74, 0x6b, 0xf4,
			0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
		};

		mipi_dsi_dcs_write_seq_multi(&ctx, 0xff, 0x78, 0x07, 0x17);
		mipi_dsi_dcs_write_buffer_multi(&ctx, vendor_pps,
						sizeof(vendor_pps));
	}

	ili7807s_init_post_pps(&ctx);
	/* post-panel-on command: back to page 0 (panel dtsi:245-247) */
	mipi_dsi_dcs_write_seq_multi(&ctx, 0xff, 0x78, 0x07, 0x00);

	/*
	 * ESD status read, log-only (panel dtsi:322-327):
	 * cmd 0x09 LP, read 3, expect 80 03 06. Verifies panel
	 * decoder state after init + touch load.
	 */
	if (!ctx.accum_err) {
		u8 esd[3] = { };
		ssize_t n = mipi_dsi_dcs_read(pinfo->dsi, 0x09, esd,
					      sizeof(esd));

		dev_info(&pinfo->dsi->dev,
			 "ESD status read n=%zd %02x %02x %02x (expect 80 03 06)\n",
			 n, esd[0], esd[1], esd[2]);
	}

	pinfo->dsi->mode_flags &= ~MIPI_DSI_MODE_LPM;

	if (ctx.accum_err < 0) {
		dev_err(&pinfo->dsi->dev,
			"prepare failed accum_err=%d, unwinding touch\n",
			ctx.accum_err);
		ili7807s_touch_unload_fw();
		gpiod_set_value_cansleep(pinfo->reset_gpio, 1);
		if (pinfo->enn_gpio)
			gpiod_set_value_cansleep(pinfo->enn_gpio, 0);
		if (pinfo->enp_gpio)
			gpiod_set_value_cansleep(pinfo->enp_gpio, 0);
		ili7807s_reg_disable(pinfo->ibb);
err_lab:
		ili7807s_reg_disable(pinfo->lab);
err_vddio:
		ili7807s_reg_disable(pinfo->vddio);
		return ctx.accum_err;
	}

	/*
	 * Backlight in .enable, not prepare: official
	 * bl-update-flag=delay_until_first_frame (panel
	 * dtsi:29), bl-dsc-cmd-state=dsi_lp_mode (:314).
	 * Host video enable now runs in bridge .enable
	 * (M5.28 dsi_manager), before panel .enable.
	 */
	pr_info("ili7807s: prepare (wake) done\n");
	return 0;
}

static int ili7807s_panel_enable(struct drm_panel *panel)
{

	/* oplus,mdss-dsi-pre-bl-delay-ms = <30> (panel dtsi:302-303) */
	msleep(30);
	/*
	 * M5.33 wake: prepare done but screen black, so the fault
	 * is after prepare (bridge/host video, backlight, or DPU
	 * frame). If brightness was left at 0 by the lock/dim
	 * path, backlight_enable would faithfully write 0 and
	 * wake black with video running: restore the downstream
	 * default 1801. Log brightness + ret either way.
	 */
	/* M5.35: check props directly - backlight_get_brightness()
	 * returns 0 while blank, so M5.33 check always fired and
	 * overwrote user brightness. Core drm_panel_enable()
	 * calls backlight_enable() itself; do not duplicate. */
	if (panel->backlight && !panel->backlight->props.brightness) {
		pr_info("ili7807s: enable brightness 0, restoring 1801\n");
		panel->backlight->props.brightness = 1801;
	}
	pr_info("ili7807s: enable brightness=%d (core enables backlight)\n",
		panel->backlight ? panel->backlight->props.brightness : -1);
	/* M5.50 wake: write DCS brightness explicitly here too.
	 * Core backlight_enable() runs after .enable, but if its
	 * cached power/state already reads unblank it may not
	 * re-send 0x51 after panel sleep-in/reset, leaving wake
	 * black with video running. Duplicate write is harmless. */
	if (panel->backlight)
		backlight_update_status(panel->backlight);
	return 0;
}

static int ili7807s_panel_disable(struct drm_panel *panel)
{
	/* M5.35: core drm_panel_disable() disables backlight. */
	pr_info("ili7807s: disable (core disables backlight)\n");
	return 0;
}

static int ili7807s_panel_unprepare(struct drm_panel *panel)
{
	pr_info("ili7807s: unprepare (screen off) start\n");
	struct ili7807s_panel *pinfo = to_ili7807s_panel(panel);
	struct mipi_dsi_multi_context ctx = { .dsi = pinfo->dsi };

	/* M5.35: no backlight_disable here (core already did). */
	pinfo->dsi->mode_flags |= MIPI_DSI_MODE_LPM;
	ili7807s_off_cmds(&ctx);
	pinfo->dsi->mode_flags &= ~MIPI_DSI_MODE_LPM;

	/* downstream reset-gpio-always-on (:317): assert, keep claimed */
	gpiod_set_value_cansleep(pinfo->reset_gpio, 1);

	if (pinfo->enn_gpio)
		gpiod_set_value_cansleep(pinfo->enn_gpio, 0);
	msleep(5); /* official bias off: ENN -> 5 ms -> ENP */
	if (pinfo->enp_gpio)
		gpiod_set_value_cansleep(pinfo->enp_gpio, 0);

	ili7807s_reg_disable(pinfo->ibb);
	ili7807s_reg_disable(pinfo->lab);
	ili7807s_reg_disable(pinfo->vddio);

	pr_info("ili7807s: unprepare (screen off) done\n");
	return 0;
}

/*
 * 1080x2412, traced 120Hz timings (panel file :44-55):
 * htotal = 1080+120+20+117 = 1337, clock 399816 kHz
 * (pre-DSC pixel clock; msm DSI adjusts the link clock for
 * 8bpp DSC).
 * M5.34 DFPS 90Hz porch point (see header): clock +
 * h-timings unchanged, vfp 40->871 so vtotal 2492->3323:
 * 399816kHz / (1337*3323) = 89.99Hz, FR_sel stays 0x00.
 * Revert vfp to 40 for exact proven 120Hz.
 */
static const struct drm_display_mode ili7807s_mode = {
	.clock = 399816,
	.hdisplay = 1080,
	.hsync_start = 1080 + 120,
	.hsync_end = 1080 + 120 + 20,
	.htotal = 1080 + 120 + 20 + 117,
	.vdisplay = 2412,
	.vsync_start = 2412 + 871, /* M5.34 vfp, 90Hz DFPS porch */
	.vsync_end = 2412 + 871 + 4,
	.vtotal = 2412 + 871 + 4 + 36, /* = 3323 */
	.type = DRM_MODE_TYPE_DRIVER | DRM_MODE_TYPE_PREFERRED,
};

static int ili7807s_panel_get_modes(struct drm_panel *panel,
				    struct drm_connector *connector)
{
	struct drm_display_mode *mode;

	mode = drm_mode_duplicate(connector->dev, &ili7807s_mode);
	if (!mode)
		return -ENOMEM;

	drm_mode_set_name(mode);
	drm_mode_probed_add(connector, mode);

	connector->display_info.width_mm = 68;
	connector->display_info.height_mm = 153;
	connector->display_info.bpc = 8;

	return 1;
}

static const struct drm_panel_funcs ili7807s_panel_funcs = {
	.unprepare = ili7807s_panel_unprepare,
	.prepare = ili7807s_panel_prepare,
	.enable = ili7807s_panel_enable,
	.disable = ili7807s_panel_disable,
	.get_modes = ili7807s_panel_get_modes,
};

/*
 * DCS backlight (bl_ctrl_dcs, panel file :307-313):
 * raw range 13..4095, normal max 3320, default 1801.
 * M5.28: max_brightness = normal max 3320 (remap/HBM absent);
 * nonzero values below the downstream minimum clamp to 13.
 */
static int ili7807s_bl_update_status(struct backlight_device *bl)
{
	struct mipi_dsi_device *dsi = bl_get_data(bl);
	u16 brightness = backlight_get_brightness(bl);

	int ret;

	if (brightness && brightness < 13)
		brightness = 13;

	/* bl-dsc-cmd-state = "dsi_lp_mode" (panel dtsi:314).
	 * M5.55: on-cmd sets WRCTRLD 0x53=0x24 (BCTRL+BL, DD off);
	 * sibling ili7807s/TD4377 panels use 0x2c (+DD dimming).
	 * Re-assert 0x2c before WRDISBV so brightness control is
	 * provably on, then read back 0x52/0x54: log shows whether
	 * panel accepted the value (userspace vs DCS verdict). */
	dsi->mode_flags |= MIPI_DSI_MODE_LPM;
	{ u8 ctrl = 0x2c; mipi_dsi_dcs_write(dsi, MIPI_DCS_WRITE_CONTROL_DISPLAY, &ctrl, 1); }
	ret = mipi_dsi_dcs_set_display_brightness_large(dsi, brightness);
	{
		u8 rb[2] = { 0, 0 }, ctrl = 0;
		int r1 = mipi_dsi_dcs_read(dsi,
			MIPI_DCS_GET_DISPLAY_BRIGHTNESS, rb, sizeof(rb));
		int r2 = mipi_dsi_dcs_read(dsi,
			MIPI_DCS_GET_CONTROL_DISPLAY, &ctrl, sizeof(ctrl));
		pr_info("ili7807s: bl write brightness=%u power=%d state=%d ret=%d readback=%u (r=%d) ctrl=0x%02x (r=%d)\n",
			brightness, bl->props.power, bl->props.state, ret,
			(rb[0] << 8) | rb[1], r1, ctrl, r2);
	}
	dsi->mode_flags &= ~MIPI_DSI_MODE_LPM;
	return ret;
}

static int ili7807s_bl_get_brightness(struct backlight_device *bl)
{
	return bl->props.brightness;
}

static const struct backlight_ops ili7807s_bl_ops = {
	.options = BL_CORE_SUSPENDRESUME,
	.update_status = ili7807s_bl_update_status,
	.get_brightness = ili7807s_bl_get_brightness,
};

static struct backlight_device *
ili7807s_create_backlight(struct mipi_dsi_device *dsi)
{
	struct device *dev = &dsi->dev;
	const struct backlight_properties props = {
		/* M5.50: PLATFORM, not RAW - powerdevil/logind
		 * brightness (Plasma slider) prefers platform/
		 * firmware backlights and can ignore RAW. */
		.type = BACKLIGHT_PLATFORM,
		.brightness = 1801,
		.max_brightness = 3320, /* normal max, panel dtsi:308-313;
					 * HBM range needs remap table, absent */
		.scale = BACKLIGHT_SCALE_NON_LINEAR,
	};

	return devm_backlight_device_register(dev, dev_name(dev), dev, dsi,
					      &ili7807s_bl_ops, &props);
}

static int ili7807s_panel_probe(struct mipi_dsi_device *dsi)
{
	struct device *dev = &dsi->dev;
	struct ili7807s_panel *pinfo;
	int ret;

	pinfo = devm_drm_panel_alloc(dev, struct ili7807s_panel, base,
				     &ili7807s_panel_funcs,
				     DRM_MODE_CONNECTOR_DSI);
	if (IS_ERR(pinfo))
		return PTR_ERR(pinfo);

	pinfo->dsi = dsi;
	/*
	 * Oscar o M5.4: prepare() sends DCS over the link, so the DSI
	 * host bridge must pre_enable (host power_on) first. Default
	 * bridge chain pre_enable order is last-to-first (panel before
	 * DSI host), which made every DCS write fail -EINVAL
	 * (!power_on in dsi_host_transfer). Same flag as
	 * panel-novatek-nt36672e.c:562.
	 */
	pinfo->base.prepare_prev_first = true;
	pinfo->dsc = ili7807s_dsc;
	dsi->dsc = &pinfo->dsc;
	dsi->lanes = 4;
	/* qcom,mdss-dsc-slice-per-pkt = <2> (panel dtsi) */
	dsi->slice_per_pkt = 2; /* downstream slice-per-pkt */
	dsi->format = MIPI_DSI_FMT_RGB888;
	dsi->mode_flags = MIPI_DSI_MODE_VIDEO | MIPI_DSI_MODE_VIDEO_BURST |
			  MIPI_DSI_CLOCK_NON_CONTINUOUS;

	/* vddio 1.8V/62mA, lab/ibb 4.6-6.0V: labibb supply entry.
	 * Optional until the physical rails are identified in DT.
	 */
	pinfo->vddio = devm_regulator_get_optional(dev, "vddio");
	if (PTR_ERR(pinfo->vddio) == -ENODEV)
		pinfo->vddio = NULL;
	if (IS_ERR(pinfo->vddio))
		return dev_err_probe(dev, PTR_ERR(pinfo->vddio),
				     "failed to get vddio supply\n");
	pinfo->lab = devm_regulator_get_optional(dev, "lab");
	if (PTR_ERR(pinfo->lab) == -ENODEV)
		pinfo->lab = NULL;
	if (IS_ERR(pinfo->lab))
		return dev_err_probe(dev, PTR_ERR(pinfo->lab),
				     "failed to get lab supply\n");
	pinfo->ibb = devm_regulator_get_optional(dev, "ibb");
	if (PTR_ERR(pinfo->ibb) == -ENODEV)
		pinfo->ibb = NULL;
	if (IS_ERR(pinfo->ibb))
		return dev_err_probe(dev, PTR_ERR(pinfo->ibb),
				     "failed to get ibb supply\n");
	if (pinfo->vddio) {
		/* labibb entry: 1.8V exact, 62mA load (L13A init
		 * voltage downstream is 1.65V, panel entry raises) */
		regulator_set_voltage(pinfo->vddio, 1800000, 1800000);
		regulator_set_load(pinfo->vddio, 62000);
	}

	pinfo->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(pinfo->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(pinfo->reset_gpio),
				     "failed to get reset gpio\n");

	pinfo->te_gpio = devm_gpiod_get_optional(dev, "te", GPIOD_IN);
	if (IS_ERR(pinfo->te_gpio))
		return dev_err_probe(dev, PTR_ERR(pinfo->te_gpio),
				     "failed to get te gpio\n");

	pinfo->enp_gpio = devm_gpiod_get_optional(dev, "enp", GPIOD_OUT_LOW);
	if (IS_ERR(pinfo->enp_gpio))
		return dev_err_probe(dev, PTR_ERR(pinfo->enp_gpio),
				     "failed to get enp gpio\n");

	pinfo->enn_gpio = devm_gpiod_get_optional(dev, "enn", GPIOD_OUT_LOW);
	if (IS_ERR(pinfo->enn_gpio))
		return dev_err_probe(dev, PTR_ERR(pinfo->enn_gpio),
				     "failed to get enn gpio\n");

	{
		struct device_node *np = of_parse_phandle(dev->of_node,
							 "bias-i2c", 0);

		if (np) {
			pinfo->bias_i2c = of_find_i2c_adapter_by_node(np);
			of_node_put(np);
		}
		dev_info(dev, "lcd bias i2c adapter %p\n", pinfo->bias_i2c);
	}

	pinfo->base.backlight = ili7807s_create_backlight(dsi);
	if (IS_ERR(pinfo->base.backlight))
		return dev_err_probe(dev, PTR_ERR(pinfo->base.backlight),
				     "failed to create backlight\n");

	drm_panel_add(&pinfo->base);
	mipi_dsi_set_drvdata(dsi, pinfo);

	ret = mipi_dsi_attach(dsi);
	if (ret < 0) {
		drm_panel_remove(&pinfo->base);
		return ret;
	}

	return 0;
}

static void ili7807s_panel_remove(struct mipi_dsi_device *dsi)
{
	struct ili7807s_panel *pinfo = mipi_dsi_get_drvdata(dsi);

	mipi_dsi_detach(dsi);
	drm_panel_remove(&pinfo->base);
}

static const struct of_device_id ili7807s_of_match[] = {
	{ .compatible = "dsjm,ili7807s" },
	{ .compatible = "ilitek,ili7807s" },
	{ }
};
MODULE_DEVICE_TABLE(of, ili7807s_of_match);

static struct mipi_dsi_driver ili7807s_panel_driver = {
	.driver = {
		.name = "panel-ilitek-ili7807s",
		.of_match_table = ili7807s_of_match,
	},
	.probe = ili7807s_panel_probe,
	.remove = ili7807s_panel_remove,
};
module_mipi_dsi_driver(ili7807s_panel_driver);

MODULE_DESCRIPTION("Ilitek ILI7807S DSI panel driver");
MODULE_LICENSE("GPL");
