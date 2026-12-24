// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Synaptics/OmniVision TD4377 TouchComm no-flash SPI touchscreen -- oscaro
 * (OnePlus Nord CE 2 Lite, CPH2409, project 21341, dtsi 21707)
 *
 * Structure copied from OnePlusOSS branch
 * oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g, read whole 2026-12-24:
 * vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/
 *   Synaptics/TD4377_noflash/synaptics_tcm_core.c (4942 lines)
 *   Synaptics/TD4377_noflash/synaptics_tcm_zeroflash.c (1020 lines)
 *   Synaptics/TD4377_noflash/synaptics_tcm_core.h
 *   touchpanel_common_driver.c (4392 lines)
 *   util_interface/touch_interfaces.c
 * plus oscar overlay-common synaptics@0 (holi-oscar-overlay-common.dtsi
 * :553-614): reg 0, 9.6 MHz, reset-gpio tlmm21 flags 0, interrupts
 * <22 0>, irq-gpio tlmm22 flags 0x2008, cs-gpio tlmm57 flags 0,
 * panel-coords 4320x9648, display-coords 1080x2412, max 10 touches,
 * firmware_name AB258_DS_TD01, incell/noflash/lcd_trigger_load_tp_fw/
 * fw_update_in_probe_with_headfile.
 *
 * Downstream flow reproduced (mainline API adaptation only):
 * - probe: SPI mode 3, bits 8, spi_setup (core:4744-4765),
 *   irq_flags_cover 0x2008 = IRQF_ONESHOT|IRQF_TRIGGER_LOW (core:4749),
 *   parse irq/reset/cs gpios (common:1702-1741), regulator_get
 *   vcc_1v8/vdd_2v8 + set 1.8V/200mA (common:2384-2443; overlay has
 *   no supply props, so downstream get fails and panel rails power
 *   the TDDI -- our DTS wires vcc_1v8 to panel vddio L13A so the
 *   rail has a consumer), power_control = syna_hw_reset
 *   (core:3149-3161, common tp_power_init:2801-2840): reset raw
 *   false (physical low) 20 ms, raw true (physical high) 200 ms.
 *   Our reset-gpios is GPIO_ACTIVE_LOW, so logical 1 = physical
 *   low = asserted, logical 0 = physical high = released.
 * - IRQ threaded, level-low, one read_message per IRQ
 *   (common tp_irq_thread_fn:1276-1375, syna_trigger_reason:
 *   core:2802-2820); level re-fires while ATTN stays asserted.
 * - read_message (core:1805-1968): predictive sizing from 9,
 *   marker/padding check, one retry after 5-10 ms on read/marker
 *   error, IDLE/BUSY/CONTINUED_READ payload forced 0, other
 *   status <= 0x0f except STATUS_ERROR is -EIO, continued read
 *   a5 03, total-1 == read_length fakes padding. Low level read
 *   (core:274-336 syna_tcm_read) clocks TX = 0xff in the same
 *   transfer as RX -- NOT spi_read() with a NULL TX buffer.
 * - write_message_zeroflash (core:2185-2372): [cmd,len16,payload]
 *   chunked at wr_chunk_size (1024, resized to min(max_write,1024)
 *   on identify, core:1173-1182), CMD_CONTINUE_WRITE chunks,
 *   usleep 1 ms after each chunk when chunked, ROMBOOT_DOWNLOAD
 *   unchunked, response completion timeout 3000 ms, success only
 *   on STATUS_OK; unsolicited reports are dispatched separately
 *   (core:1335-1400 dispatch_message/report), identify report
 *   completes CMD_ROMBOOT_RUN_BOOTLOADER_FIRMWARE.
 * - HDL (zeroflash.c): identify report mode must be
 *   MODE_ROMBOOTLOADER (0x04) else no download
 *   (zeroflash_download_firmware); CMD_ROMBOOT_DOWNLOAD 0x45 with
 *   14 reserved bytes (buf[0] = size >> 16) + ROMBOOT_APP_CODE;
 *   CMD_ROMBOOT_RUN_BOOTLOADER_FIRMWARE 0x42 (core:2559-2610);
 *   REPORT_HDL_STATUS 0x1b firmware_status bit1 need_disp,
 *   bit2 need_app, bits3-6 hdl_version (core.h firmware_status);
 *   config work downloads app config first, else display, then
 *   re-checks updated fw_status and repeats until neither needed
 *   (zeroflash_download_config_work/check_download_config);
 *   CMD_DOWNLOAD_CONFIG 0x30 payload [hdl_version(0/1->1, 2->2),
 *   type 1=app/2=disp, data], app config padded to 8, retry only
 *   on STATUS_ERROR up to 10 (DOWNLOAD_RETRY_COUNT).
 * - hdl_done (core:4389-4422): identify(true) = CMD_IDENTIFY +
 *   app_info (FW mode) or boot_info, get_default_report_config
 *   (CMD_GET_TOUCH_REPORT_CONFIG), normal_mode =
 *   set_input_reporting(false): set_normal_report_config
 *   (CMD_SET_TOUCH_REPORT_CONFIG, length =
 *   app_info.max_touch_report_config_size, FOREACH_ACTIVE_OBJECT
 *   index4/class4/x16/y16/x_width8/y_width8) + get_input_params
 *   (CMD_GET_TOUCH_REPORT_CONFIG again), then enable_irq.
 * - Firmware container parse = zeroflash_parse_fw_image exact
 *   (magic 0x4818472b, area magic 0x7c05e516, crc32(~0)^~0,
 *   strncmp id_string). AB258_DS_TD01 extracted at build time by
 *   scripts/extract-touch-fw.py, never committed.
 *
 * Mainline substitutions for downstream display coupling:
 * lcd_trigger_load_tp_fw + LCD_CTL_RST_ON/OFF/CS_ON/OFF are
 * display-driver events (lcd_trigger work itself is a no-op reset,
 * common:4109-4145; syna_tcm_reset returns 0, core:2781-2784; HDL
 * is driven by the identify IRQ after display releases tp reset).
 * Here drm_panel_follower panel_prepared is that trigger and the
 * upload work pulses reset itself; IRQ stays disabled during HDL
 * and is enabled only after hdl_done (downstream enable_irq in
 * syna_tcm_hdl_done), which also prevents the level-low storm.
 * cs-gpio (tlmm57) is NOT requested: downstream parses it
 * (common:1733-1741) only as display LCD_CTL_CS bookkeeping,
 * while GENI hardware CS0 (reg 0, gpio57 muxed qup02 in
 * qupv3_se2_spi_active, overlay-common:428-441) drives the pad.
 * Mainline pinctrl rejects a GPIO request on a pin already
 * muxed to qup02 (-EINVAL, proven M5.25 probe failure), and
 * requesting it would fight the hardware CS. The DTS prop is
 * kept for downstream parity; never spi cs-gpios.
 */

#include <linux/crc32.h>
#include <linux/debugfs.h>
#include <linux/delay.h>
#include <linux/firmware.h>
#include <linux/gpio/consumer.h>
#include <linux/input.h>
#include <linux/input/mt.h>
#include <linux/interrupt.h>
#include <linux/ktime.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/regulator/consumer.h>
#include <linux/seq_file.h>
#include <linux/slab.h>
#include <linux/spi/spi.h>
#include <linux/unaligned.h>
#include <linux/workqueue.h>
#include <drm/drm_panel.h>

#define TD_FW_NAME	"synaptics/AB258_DS_TD01.bin"
#define TD_MAX_TOUCHES	10
#define TD_PANEL_X	4320
#define TD_PANEL_Y	9648
#define TD_MIN_READ	9	/* MIN_READ_LENGTH, core:28 */
#define TD_WR_CHUNK	1024	/* WR_CHUNK_SIZE, core.h:48 */

#define TCM_MARKER	0xa5
#define TCM_PADDING	0x5a
#define CMD_CONTINUE_WRITE	0x01
#define CMD_IDENTIFY		0x02
#define CMD_GET_BOOT_INFO	0x10
#define CMD_GET_APPLICATION_INFO 0x20
#define CMD_GET_TOUCH_REPORT_CONFIG 0x25
#define CMD_SET_TOUCH_REPORT_CONFIG 0x26
#define CMD_DOWNLOAD_CONFIG	0x30
#define CMD_ROMBOOT_RUN_BOOTLOADER 0x42
#define CMD_ROMBOOT_DOWNLOAD	0x45
#define STATUS_IDLE	0x00
#define STATUS_OK	0x01
#define STATUS_BUSY	0x02
#define STATUS_CONTINUED_READ 0x03
#define STATUS_ERROR	0x0f
#define STATUS_INVALID	0xff
#define RPT_IDENTIFY	0x10
#define RPT_TOUCH	0x11
#define RPT_HDL_STATUS	0x1b
#define RPT_ROMBOOT	0xfd
#define MODE_APPLICATION	0x01
#define MODE_HOST_DOWNLOAD	0x02
#define MODE_ROMBOOTLOADER	0x04

struct td_area {
	const u8 *data;
	u32 len;
};

struct td4377 {
	struct spi_device *spi;
	struct input_dev *input;
	struct gpio_desc *reset_gpio;
	struct gpio_desc *irq_gpio;
	struct regulator *vcc_1v8;
	struct drm_panel_follower follower;
	struct dentry *debugfs;
	struct mutex lock;
	struct work_struct upload_work;
	bool running;
	bool uploading;
	bool irq_enabled;
	bool hdl_status_valid;
	unsigned int uploads, irqs, reports, errors;
	unsigned int read_len;	/* predictive read sizing, core:4724 */
	u16 max_write;
	u16 fw_status;
	u16 app_status;
	u16 max_report_cfg;
	u8 mode;
	u8 last_code;
	char part[17];
	u8 last_msg[64];
	unsigned int last_len;
};

/* syna_tcm_read, core:274-336: single transfer, TX clocked 0xff. */
static int td_spi_read_raw(struct td4377 *ts, u8 *buf, unsigned int len)
{
	struct spi_transfer xfer = { .len = len, .rx_buf = buf };
	struct spi_message msg;
	u8 *tx;
	int ret;

	tx = kmalloc(len, GFP_KERNEL);
	if (!tx)
		return -ENOMEM;
	memset(tx, 0xff, len);
	xfer.tx_buf = tx;
	spi_message_init(&msg);
	spi_message_add_tail(&xfer, &msg);
	ret = spi_sync(ts->spi, &msg);
	kfree(tx);
	return ret;
}

/*
 * syna_tcm_read_message, core:1805-1968. Returns payload length
 * or <0; code/payload filled. One retry after 5-10 ms on SPI
 * read or marker error, exactly as downstream.
 */
static int td_read_msg(struct td4377 *ts, u8 *code, u8 *payload,
		       unsigned int max_payload)
{
	unsigned int first = max(ts->read_len, (unsigned int)TD_MIN_READ);
	unsigned int total, plen;
	u8 *buf;
	int ret, attempt;

	buf = kmalloc(max(first, max_payload + 16), GFP_KERNEL);
	if (!buf)
		return -ENOMEM;

	for (attempt = 0; attempt < 2; attempt++) {
		ret = td_spi_read_raw(ts, buf, first);
		if (ret) {
			if (attempt == 0) {
				usleep_range(5000, 10000);
				continue;
			}
			goto out;
		}
		if (buf[0] != TCM_MARKER) {
			ts->last_len = min(first,
					   (unsigned int)sizeof(ts->last_msg));
			memcpy(ts->last_msg, buf, ts->last_len);
			dev_info(&ts->spi->dev,
				 "msg marker %02x %02x %02x %02x irq_asserted=%d irq_physical=%d reset_logical=%d\n",
				 buf[0], buf[1], buf[2], buf[3],
				 gpiod_get_value_cansleep(ts->irq_gpio),
				 gpiod_get_raw_value_cansleep(ts->irq_gpio),
				 gpiod_get_value_cansleep(ts->reset_gpio));
			ret = -ENXIO;
			if (attempt == 0) {
				usleep_range(5000, 10000);
				continue;
			}
			goto out;
		}
		break;
	}

	*code = buf[1];
	ts->last_code = *code;
	plen = get_unaligned_le16(buf + 2);
	/* core:1870-1893 status handling */
	if (*code <= STATUS_ERROR || *code == STATUS_INVALID) {
		switch (*code) {
		case STATUS_OK:
		case STATUS_ERROR:
			break;
		case STATUS_CONTINUED_READ:
		case STATUS_IDLE:
		case STATUS_BUSY:
			plen = 0;
			memcpy(payload, buf + 4, 0);
			ret = 0;
			goto out;
		default:
			ret = -EIO;
			goto out;
		}
	}
	total = plen + 5;
	if (plen > max_payload) {
		ret = -E2BIG;
		goto out;
	}
	if (total > first && total - 1 != first) {
		/* syna_tcm_continued_read, core:1407-1544 */
		unsigned int rem = total - first;
		u8 *cont = kmalloc(rem + 2, GFP_KERNEL);

		if (!cont) {
			ret = -ENOMEM;
			goto out;
		}
		ret = td_spi_read_raw(ts, cont, rem + 2);
		if (!ret && (cont[0] != TCM_MARKER ||
			     cont[1] != STATUS_CONTINUED_READ))
			ret = -EIO;
		if (!ret)
			memcpy(buf + first, cont + 2, rem);
		kfree(cont);
		if (ret)
			goto out;
	} else if (total - 1 == first) {
		buf[total - 1] = TCM_PADDING; /* core:1899-1901 */
	}
	if (buf[4 + plen] != TCM_PADDING) {
		dev_warn(&ts->spi->dev, "msg padding %02x code %02x len %u\n",
			 buf[4 + plen], *code, plen);
		ret = -EIO;
		goto out;
	}
	memcpy(payload, buf + 4, plen);
	/* core:1938-1945: read_length = max(total, MIN_READ_LENGTH) */
	ts->read_len = max(total, (unsigned int)TD_MIN_READ);
	ts->last_len = min(total, (unsigned int)sizeof(ts->last_msg));
	memcpy(ts->last_msg, buf, ts->last_len);
	ret = plen;
out:
	kfree(buf);
	return ret;
}

/*
 * ATTN wait for the polled (IRQ-disabled) HDL path. irq-gpios is
 * GPIO_ACTIVE_LOW: logical 1 = asserted = physical low, matching
 * downstream irq_flags_cover 0x2008 (IRQF_TRIGGER_LOW).
 * Downstream waits on response_complete signalled from the IRQ
 * handler instead; the wire behaviour is the same.
 */
static int td_wait_irq(struct td4377 *ts, unsigned int timeout_ms)
{
	unsigned int waited = 0;

	while (!gpiod_get_value_cansleep(ts->irq_gpio)) {
		if (waited >= timeout_ms)
			return -ETIMEDOUT;
		usleep_range(1000, 2000);
		waited++;
	}
	return 0;
}

static void td_report_touch(struct td4377 *ts, const u8 *p,
			    unsigned int len)
{
	unsigned int i, n = len / 7;

	for (i = 0; i < n; i++) {
		const u8 *o = p + i * 7;
		unsigned int idx = o[0] & 0x0f, cls = o[0] >> 4;
		int x = get_unaligned_le16(o + 1);
		int y = get_unaligned_le16(o + 3);
		int w = (o[5] + o[6]) / 2;

		if (idx >= TD_MAX_TOUCHES)
			continue;
		input_mt_slot(ts->input, idx);
		if (cls == 0) {
			input_mt_report_slot_state(ts->input,
						   MT_TOOL_FINGER, false);
			continue;
		}
		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, true);
		input_report_abs(ts->input, ABS_MT_POSITION_X, x);
		input_report_abs(ts->input, ABS_MT_POSITION_Y, y);
		input_report_abs(ts->input, ABS_MT_TOUCH_MAJOR, w);
		input_report_abs(ts->input, ABS_MT_WIDTH_MAJOR, w);
	}
	input_mt_sync_frame(ts->input);
	input_sync(ts->input);
	ts->reports++;
}

/* syna_tcm_dispatch_message/report, core:1195-1400 (subset). */
static void td_dispatch(struct td4377 *ts, u8 code, const u8 *p,
			unsigned int len)
{
	switch (code) {
	case RPT_IDENTIFY:
		if (len >= 24) {
			ts->mode = p[1];
			memcpy(ts->part, p + 2, 16);
			ts->part[16] = 0;
			ts->max_write = get_unaligned_le16(p + 22);
			dev_info(&ts->spi->dev,
				 "identify report mode %02x part %s max_write %u\n",
				 ts->mode, ts->part, ts->max_write);
		} else {
			dev_info(&ts->spi->dev, "identify report len %u\n",
				 len);
		}
		break;
	case RPT_HDL_STATUS:
		if (len >= 2) {
			ts->fw_status = get_unaligned_le16(p);
			ts->hdl_status_valid = true;
			dev_info(&ts->spi->dev, "hdl_status %04x\n",
				 ts->fw_status);
		}
		break;
	case RPT_TOUCH:
		if (ts->running)
			td_report_touch(ts, p, len);
		else
			dev_info(&ts->spi->dev,
				 "touch report len %u before HDL done\n", len);
		break;
	default:
		dev_info(&ts->spi->dev, "report code %02x len %u\n",
			 code, len);
		break;
	}
}

/*
 * syna_tcm_write_message_zeroflash chunking, core:2238-2320:
 * chunk_space = wr_chunk_size - 1, remaining = len + 2, first
 * transfer [cmd,len16,payload...], continuations
 * [CMD_CONTINUE_WRITE,payload...], usleep 1 ms after each chunk
 * when chunked. CMD_ROMBOOT_DOWNLOAD is never chunked.
 */
static int td_write_cmd(struct td4377 *ts, u8 cmd, const u8 *payload,
			unsigned int len, bool unchunked)
{
	unsigned int wr = ts->max_write ?
		min_t(unsigned int, ts->max_write, TD_WR_CHUNK) : TD_WR_CHUNK;
	unsigned int chunk_space = wr - 1;
	unsigned int remaining = len + 2;
	unsigned int sent = 0;
	bool chunked;
	u8 *buf;
	int ret = 0;

	if (unchunked || cmd == CMD_ROMBOOT_DOWNLOAD)
		chunk_space = remaining;
	chunked = remaining > chunk_space;
	buf = kmalloc(chunk_space + 1, GFP_KERNEL);
	if (!buf)
		return -ENOMEM;

	while (remaining) {
		unsigned int xfer = min(remaining, chunk_space);

		if (sent == 0) {
			buf[0] = cmd;
			put_unaligned_le16(len, buf + 1);
			if (xfer > 2)
				memcpy(buf + 3, payload, xfer - 2);
		} else {
			buf[0] = CMD_CONTINUE_WRITE;
			memcpy(buf + 1, payload + sent - 2, xfer);
		}
		ret = spi_write(ts->spi, buf, xfer + 1);
		if (ret)
			break;
		sent += xfer;
		remaining -= xfer;
		if (chunked)
			usleep_range(1000, 1000);
	}
	kfree(buf);
	return ret;
}

/*
 * Command + response, downstream completion semantics
 * (core:2324-2372 zeroflash / 2124-2178 write_message): only
 * STATUS_OK completes successfully, STATUS_ERROR completes with
 * -EIO, unsolicited reports are dispatched and waiting
 * continues, IDLE/BUSY do not complete. An identify report
 * completes CMD_ROMBOOT_RUN_BOOTLOADER_FIRMWARE (core:1340-1355).
 * Returns payload length, or <0; *rcode gets the status code.
 */
static int td_cmd(struct td4377 *ts, u8 cmd, const u8 *payload,
		  unsigned int len, bool unchunked, u8 *rcode,
		  u8 *resp, unsigned int max_resp, unsigned int timeout_ms)
{
	u8 *buf;
	s64 deadline;
	int ret;

	buf = kmalloc(512, GFP_KERNEL);
	if (!buf)
		return -ENOMEM;
	ret = td_write_cmd(ts, cmd, payload, len, unchunked);
	if (ret)
		goto out;
	deadline = ktime_to_ms(ktime_get()) + timeout_ms;
	for (;;) {
		s64 remain = deadline - ktime_to_ms(ktime_get());
		u8 code;

		if (remain < 0)
			remain = 0;
		ret = td_wait_irq(ts, (unsigned int)remain);
		if (ret)
			goto out;
		ret = td_read_msg(ts, &code, buf, 512);
		if (ret < 0) {
			if (ktime_to_ms(ktime_get()) >= deadline)
				goto out;
			continue;
		}
		if (code == STATUS_OK || code == STATUS_ERROR) {
			*rcode = code;
			memcpy(resp, buf, min_t(unsigned int, ret, max_resp));
			if (code == STATUS_ERROR) {
				dev_warn(&ts->spi->dev,
					 "cmd %02x STATUS_ERROR %*ph\n",
					 cmd, min(ret, 8), buf);
				ret = -EIO;
			}
			goto out;
		}
		if (code >= RPT_IDENTIFY) {
			td_dispatch(ts, code, buf, ret);
			if (code == RPT_IDENTIFY &&
			    cmd == CMD_ROMBOOT_RUN_BOOTLOADER) {
				*rcode = STATUS_OK;
				ret = 0;
				goto out;
			}
			continue;
		}
		/* IDLE/BUSY/CONTINUED_READ: no completion downstream */
		if (ktime_to_ms(ktime_get()) >= deadline) {
			ret = -ETIMEDOUT;
			goto out;
		}
	}
out:
	kfree(buf);
	return ret;
}

/* Wait for REPORT_HDL_STATUS (zeroflash_download_config trigger). */
static int td_wait_hdl_status(struct td4377 *ts, unsigned int timeout_ms)
{
	u8 *buf;
	s64 deadline = ktime_to_ms(ktime_get()) + timeout_ms;
	int ret = 0;

	buf = kmalloc(512, GFP_KERNEL);
	if (!buf)
		return -ENOMEM;
	while (!ts->hdl_status_valid) {
		s64 remain = deadline - ktime_to_ms(ktime_get());
		u8 code;

		if (remain <= 0) {
			ret = -ETIMEDOUT;
			break;
		}
		ret = td_wait_irq(ts, (unsigned int)remain);
		if (ret)
			break;
		ret = td_read_msg(ts, &code, buf, 512);
		if (ret < 0)
			continue;
		if (code >= RPT_IDENTIFY)
			td_dispatch(ts, code, buf, ret);
		ret = 0;
	}
	kfree(buf);
	return ret;
}

static int td_parse_fw(const struct firmware *fw, struct td_area *app,
		       struct td_area *cfg, struct td_area *disp)
{
	u32 n, i;

	if (fw->size < 8 || get_unaligned_le32(fw->data) != 0x4818472b)
		return -EINVAL;
	n = get_unaligned_le32(fw->data + 4);
	memset(app, 0, sizeof(*app));
	memset(cfg, 0, sizeof(*cfg));
	memset(disp, 0, sizeof(*disp));
	for (i = 0; i < n; i++) {
		u32 off, len, crc;
		const u8 *d;
		char id[17];

		if (8 + i * 4 + 4 > fw->size)
			return -EINVAL;
		off = get_unaligned_le32(fw->data + 8 + i * 4);
		if (off + 36 > fw->size)
			return -EINVAL;
		d = fw->data + off;
		if (get_unaligned_le32(d) != 0x7c05e516)
			continue; /* trailing area, downstream ignores */
		memcpy(id, d + 4, 16);
		id[16] = 0;
		len = get_unaligned_le32(d + 28);
		crc = get_unaligned_le32(d + 32);
		if (off + 36 + len > fw->size)
			return -EINVAL;
		/* zeroflash_parse_fw_image: crc32(~0, content, len) ^ ~0 */
		if ((crc32(~0, d + 36, len) ^ ~0) != crc)
			return -EBADMSG;
		/* id_string space-padded; downstream strncmp exact */
		if (!strncmp(id, "ROMBOOT_APP_CODE", 16)) {
			app->data = d + 36; app->len = len;
		} else if (!strncmp(id, "APP_CONFIG", 10)) {
			cfg->data = d + 36; cfg->len = len;
		} else if (!strncmp(id, "DISPLAY", 7)) {
			disp->data = d + 36; disp->len = len;
		}
	}
	if (!app->data || !cfg->data || !disp->data)
		return -EINVAL;
	return 0;
}

/* syna_tcm_identify(id=true) first half, core:2487-2545. */
static int td_identify_cmd(struct td4377 *ts)
{
	u8 code, resp[64];
	int ret = td_cmd(ts, CMD_IDENTIFY, NULL, 0, false, &code, resp,
			 sizeof(resp), 1000);

	if (ret < 0)
		return ret;
	if (ret >= 24)
		td_dispatch(ts, RPT_IDENTIFY, resp, ret);
	else
		dev_info(&ts->spi->dev, "identify len %d %*ph\n",
			 ret, ret, resp);
	return 0;
}

/* syna_tcm_get_app_info / get_boot_info, core:2374-2485. */
static int td_get_info(struct td4377 *ts)
{
	u8 code, resp[128];
	int ret;

	if (ts->mode == MODE_APPLICATION ||
	    ts->mode == MODE_HOST_DOWNLOAD) {
		ret = td_cmd(ts, CMD_GET_APPLICATION_INFO, NULL, 0, false,
			     &code, resp, sizeof(resp), 1000);
		dev_info(&ts->spi->dev, "app_info ret %d %*ph\n",
			 ret, min(max(ret, 0), 48), resp);
		if (ret >= 14) {
			ts->app_status = get_unaligned_le16(resp + 2);
			ts->max_report_cfg =
				get_unaligned_le16(resp + 12);
		}
	} else {
		ret = td_cmd(ts, CMD_GET_BOOT_INFO, NULL, 0, false,
			     &code, resp, sizeof(resp), 1000);
		dev_info(&ts->spi->dev, "boot_info ret %d %*ph\n",
			 ret, min(max(ret, 0), 32), resp);
	}
	return ret < 0 ? ret : 0;
}

static int td_get_report_config(struct td4377 *ts)
{
	u8 code, *resp;
	int ret;

	resp = kmalloc(512, GFP_KERNEL);
	if (!resp)
		return -ENOMEM;
	ret = td_cmd(ts, CMD_GET_TOUCH_REPORT_CONFIG, NULL, 0, false,
		     &code, resp, 512, 1000);
	dev_info(&ts->spi->dev, "report_config ret %d %*ph\n",
		 ret, min(max(ret, 0), 64), resp);
	kfree(resp);
	return ret < 0 ? ret : 0;
}

/*
 * syna_set_normal_report_config, core:958-1024. Config ids from
 * core.h touch_report_code: FOREACH_ACTIVE_OBJECT=1,
 * OBJECT_N_INDEX=6, CLASSIFICATION=7, X=8, Y=9, X_WIDTH=11,
 * Y_WIDTH=12, FOREACH_END=3, END=0. Payload length is
 * app_info.max_touch_report_config_size, zero padded.
 */
static int td_set_normal_report_config(struct td4377 *ts)
{
	static const u8 cfg[] = {
		1,		/* TOUCH_FOREACH_ACTIVE_OBJECT */
		6, 4,		/* INDEX, 4 bits */
		7, 4,		/* CLASSIFICATION, 4 bits */
		8, 16,		/* X_POSITION, 16 bits */
		9, 16,		/* Y_POSITION, 16 bits */
		11, 8,		/* X_WIDTH, 8 bits */
		12, 8,		/* Y_WIDTH, 8 bits */
		3,		/* TOUCH_FOREACH_END */
		0,		/* TOUCH_END */
	};
	u8 code, resp[16], *buf;
	unsigned int len = ts->max_report_cfg;
	int ret;

	if (len < 128 || len > 1024) {
		dev_warn(&ts->spi->dev,
			 "max_touch_report_config_size %u invalid\n", len);
		return -EINVAL;
	}
	buf = kzalloc(len, GFP_KERNEL);
	if (!buf)
		return -ENOMEM;
	memcpy(buf, cfg, sizeof(cfg));
	ret = td_cmd(ts, CMD_SET_TOUCH_REPORT_CONFIG, buf, len, false,
		     &code, resp, sizeof(resp), 1000);
	kfree(buf);
	dev_info(&ts->spi->dev, "set_normal_report_config ret %d\n", ret);
	return ret < 0 ? ret : 0;
}

/* syna_tcm_hdl_done, core:4389-4422 (enable_irq by caller). */
static int td_hdl_done(struct td4377 *ts)
{
	int ret = td_identify_cmd(ts);

	if (ret) {
		dev_err(&ts->spi->dev, "hdl_done identify %d\n", ret);
		return ret;
	}
	ret = td_get_info(ts);
	if (ret)
		dev_warn(&ts->spi->dev, "hdl_done get_info %d\n", ret);
	ret = td_get_report_config(ts);
	if (ret)
		dev_warn(&ts->spi->dev,
			 "hdl_done get_default_report_config %d\n", ret);
	/* syna_set_input_reporting(false), core:1115-1171 */
	if ((ts->mode == MODE_APPLICATION ||
	     ts->mode == MODE_HOST_DOWNLOAD) && ts->app_status == 0) {
		ret = td_set_normal_report_config(ts);
		if (!ret) {
			ret = td_get_report_config(ts);
			if (ret)
				dev_warn(&ts->spi->dev,
					 "get_input_params %d\n", ret);
		}
	} else {
		dev_warn(&ts->spi->dev,
			 "normal_mode skipped mode %02x app_status %u\n",
			 ts->mode, ts->app_status);
	}
	return 0;
}

/*
 * zeroflash_download_app/disp_config: hdl_version from
 * fw_status bits3-6 (0/1 -> 1, 2 -> 2, else -EINVAL), type
 * 1 = HDL_TOUCH_CONFIG_TO_PMEM (app, padded to 8),
 * 2 = HDL_DISPLAY_CONFIG_TO_PMEM (no pad), retry only on
 * STATUS_ERROR, DOWNLOAD_RETRY_COUNT = 10.
 */
static int td_download_config(struct td4377 *ts, u8 type,
			      const struct td_area *area)
{
	unsigned int pad = (type == 1) ? ((8 - (area->len % 8)) % 8) : 0;
	unsigned int len = 2 + area->len + pad;
	unsigned int hdl_version = (ts->fw_status >> 3) & 0xf;
	u8 *buf = kzalloc(len, GFP_KERNEL);
	u8 code, resp[16];
	int ret, tries;

	if (!buf)
		return -ENOMEM;
	switch (hdl_version) {
	case 0:
	case 1:
		buf[0] = 1;
		break;
	case 2:
		buf[0] = 2;
		break;
	default:
		dev_err(&ts->spi->dev, "invalid HDL version %u\n",
			hdl_version);
		kfree(buf);
		return -EINVAL;
	}
	buf[1] = type;
	memcpy(buf + 2, area->data, area->len);
	for (tries = 0; ; tries++) {
		code = STATUS_INVALID;
		ret = td_cmd(ts, CMD_DOWNLOAD_CONFIG, buf, len, false,
			     &code, resp, sizeof(resp), 3000);
		if (ret >= 2) {
			ts->fw_status = get_unaligned_le16(resp);
			ts->hdl_status_valid = true;
			dev_info(&ts->spi->dev,
				 "download_config type %u fw_status %04x\n",
				 type, ts->fw_status);
			ret = 0;
			break;
		}
		dev_warn(&ts->spi->dev,
			 "download_config type %u try %d ret %d code %02x\n",
			 type, tries, ret, code);
		if (code != STATUS_ERROR || tries >= 10) {
			if (ret >= 0)
				ret = -EIO;
			break;
		}
	}
	kfree(buf);
	return ret;
}

/* syna_hw_reset, core:3149-3161 (logical 1 = physical low). */
static void td_hw_reset(struct td4377 *ts)
{
	gpiod_set_value_cansleep(ts->reset_gpio, 1);
	msleep(20);
	gpiod_set_value_cansleep(ts->reset_gpio, 0);
	msleep(200);
}

static int td_upload(struct td4377 *ts)
{
	const struct firmware *fw;
	struct td_area app, cfg, disp;
	u8 code, resp[128], *buf;
	s64 deadline;
	int ret, iter;

	ret = request_firmware(&fw, TD_FW_NAME, &ts->spi->dev);
	if (ret)
		return ret;
	ret = td_parse_fw(fw, &app, &cfg, &disp);
	if (ret) {
		dev_err(&ts->spi->dev, "fw parse %d size %zu\n",
			ret, fw->size);
		goto out_fw;
	}
	dev_info(&ts->spi->dev, "fw app %u cfg %u disp %u\n",
		 app.len, cfg.len, disp.len);

	/*
	 * Display LCD_CTL_RST_OFF/ON + TP_LOAD_FW equivalent:
	 * hw_reset, then the identify report IRQ would dispatch
	 * (core dispatch_report -> zeroflash_download_firmware).
	 * Level-low ATTN re-enters the downstream handler while
	 * asserted, so keep reading until identify or deadline
	 * instead of failing the whole upload on one marker 00.
	 */
	ts->hdl_status_valid = false;
	ts->mode = 0;
	td_hw_reset(ts);
	deadline = ktime_to_ms(ktime_get()) + 3000;
	for (;;) {
		s64 remain = deadline - ktime_to_ms(ktime_get());

		if (remain <= 0) {
			dev_err(&ts->spi->dev,
				"no identify after reset irq_asserted=%d irq_physical=%d reset_logical=%d last_code=%02x\n",
				gpiod_get_value_cansleep(ts->irq_gpio),
				gpiod_get_raw_value_cansleep(ts->irq_gpio),
				gpiod_get_value_cansleep(ts->reset_gpio),
				ts->last_code);
			ret = -ETIMEDOUT;
			goto out_fw;
		}
		ret = td_wait_irq(ts, (unsigned int)remain);
		if (ret)
			continue;
		ret = td_read_msg(ts, &code, resp, sizeof(resp));
		if (ret < 0) {
			usleep_range(5000, 10000);
			continue;
		}
		dev_info(&ts->spi->dev, "first msg code %02x len %d %*ph\n",
			 code, ret, min(ret, 32), resp);
		if (code == RPT_IDENTIFY) {
			td_dispatch(ts, code, resp, ret);
			break;
		}
		if (code == RPT_ROMBOOT) {
			td_dispatch(ts, code, resp, ret);
			ret = td_identify_cmd(ts);
			if (ret)
				goto out_fw;
			break;
		}
		if (code >= RPT_IDENTIFY)
			td_dispatch(ts, code, resp, ret);
	}
	/* zeroflash_download_firmware: only ROMBOOT downloads */
	if (ts->mode != MODE_ROMBOOTLOADER) {
		dev_err(&ts->spi->dev,
			"identify mode %02x not ROMBOOTLOADER, no HDL\n",
			ts->mode);
		ret = -EIO;
		goto out_fw;
	}

	/* zeroflash_do_romboot_firmware_download */
	buf = kzalloc(14 + app.len, GFP_KERNEL);
	if (!buf) {
		ret = -ENOMEM;
		goto out_fw;
	}
	buf[0] = app.len >> 16;
	memcpy(buf + 14, app.data, app.len);
	ret = td_cmd(ts, CMD_ROMBOOT_DOWNLOAD, buf, 14 + app.len, true,
		     &code, resp, sizeof(resp), 3000);
	kfree(buf);
	dev_info(&ts->spi->dev, "romboot download ret %d code %02x\n",
		 ret, code);
	if (ret < 0)
		goto out_fw;

	/* syna_tcm_run_bootloader_firmware, core:2559-2610 */
	ts->hdl_status_valid = false;
	ret = td_cmd(ts, CMD_ROMBOOT_RUN_BOOTLOADER, NULL, 0, false,
		     &code, resp, sizeof(resp), 1000);
	dev_info(&ts->spi->dev, "run_bootloader ret %d code %02x\n",
		 ret, code);
	if (ret < 0)
		goto out_fw;
	ret = td_wait_hdl_status(ts, 3000);
	if (ret) {
		dev_err(&ts->spi->dev, "no HDL_STATUS %d\n", ret);
		goto out_fw;
	}

	/*
	 * zeroflash_download_config_work + check_download_config:
	 * app first, else display, re-check updated fw_status.
	 * Downstream requeues unbounded; cap at 20 iterations.
	 */
	for (iter = 0; iter < 20; iter++) {
		if (ts->fw_status & BIT(2))
			ret = td_download_config(ts, 1, &cfg);
		else if (ts->fw_status & BIT(1))
			ret = td_download_config(ts, 2, &disp);
		else
			break;
		if (ret)
			goto out_fw;
	}
	if (ts->fw_status & (BIT(1) | BIT(2))) {
		dev_err(&ts->spi->dev, "config still needed fw_status %04x\n",
			ts->fw_status);
		ret = -EIO;
		goto out_fw;
	}

	ret = td_hdl_done(ts);
	if (ret)
		goto out_fw;
	ts->running = true;
	ts->uploads++;
	ret = 0;
out_fw:
	release_firmware(fw);
	return ret;
}

static void td_upload_work(struct work_struct *work)
{
	struct td4377 *ts = container_of(work, struct td4377, upload_work);
	int ret;

	mutex_lock(&ts->lock);
	if (ts->uploading) {
		mutex_unlock(&ts->lock);
		return;
	}
	ts->uploading = true;
	ts->running = false;
	/*
	 * IRQ disabled during HDL, enabled after hdl_done
	 * (syna_tcm_hdl_done enable_irq). Level-low ATTN with a
	 * no-op handler stormed 2.7M IRQs in M5.23.
	 */
	if (ts->irq_enabled) {
		disable_irq_nosync(ts->spi->irq);
		ts->irq_enabled = false;
	}
	ret = td_upload(ts);
	if (!ret && !ts->irq_enabled) {
		enable_irq(ts->spi->irq);
		ts->irq_enabled = true;
	}
	ts->uploading = false;
	mutex_unlock(&ts->lock);
	dev_info(&ts->spi->dev, "touch FW upload %s (%d) running=%d\n",
		 ret ? "failed" : "ok", ret, ts->running);
}

/*
 * tp_irq_thread_fn (UNBANNABLE) + syna_trigger_reason: exactly
 * one read_message per IRQ; level-low re-fires while ATTN is
 * still asserted after the handler returns.
 */
static irqreturn_t td_irq(int irq, void *data)
{
	struct td4377 *ts = data;
	u8 code, *resp;
	int ret;

	ts->irqs++;
	if (!ts->running || ts->uploading)
		return IRQ_HANDLED; /* upload path polls ATTN itself */
	resp = kmalloc(512, GFP_KERNEL);
	if (!resp)
		return IRQ_HANDLED;
	mutex_lock(&ts->lock);
	ret = td_read_msg(ts, &code, resp, 512);
	if (ret < 0)
		ts->errors++;
	else if (code >= RPT_IDENTIFY)
		td_dispatch(ts, code, resp, ret);
	mutex_unlock(&ts->lock);
	kfree(resp);
	return IRQ_HANDLED;
}

static int td_panel_prepared(struct drm_panel_follower *follower)
{
	struct td4377 *ts = container_of(follower, struct td4377, follower);

	if (ts->vcc_1v8 && regulator_enable(ts->vcc_1v8))
		dev_warn(&ts->spi->dev, "vcc_1v8 enable failed\n");
	else if (ts->vcc_1v8)
		dev_info(&ts->spi->dev, "vcc_1v8 %d uV enabled=%d\n",
			 regulator_get_voltage(ts->vcc_1v8),
			 regulator_is_enabled(ts->vcc_1v8));
	schedule_work(&ts->upload_work);
	return 0;
}

static int td_panel_unpreparing(struct drm_panel_follower *follower)
{
	struct td4377 *ts = container_of(follower, struct td4377, follower);

	/*
	 * Downstream: lcd_off_early disable_irq, display cuts tp
	 * reset/rails (LCD_CTL_RST_OFF). Same effect here.
	 */
	ts->running = false;
	if (ts->irq_enabled) {
		disable_irq_nosync(ts->spi->irq);
		ts->irq_enabled = false;
	}
	gpiod_set_value_cansleep(ts->reset_gpio, 1);
	if (ts->vcc_1v8)
		regulator_disable(ts->vcc_1v8);
	return 0;
}

static const struct drm_panel_follower_funcs td_follower_funcs = {
	.panel_prepared = td_panel_prepared,
	.panel_unpreparing = td_panel_unpreparing,
};

static int td_status_show(struct seq_file *s, void *unused)
{
	struct td4377 *ts = s->private;

	seq_printf(s, "running=%d uploads=%u irq=%u reports=%u errors=%u\n",
		   ts->running, ts->uploads, ts->irqs, ts->reports,
		   ts->errors);
	seq_printf(s,
		   "mode=%02x part=%s fw_status=%04x hdl_version=%u app_status=%u max_write=%u max_report_cfg=%u last_code=%02x\n",
		   ts->mode, ts->part, ts->fw_status,
		   (ts->fw_status >> 3) & 0xf, ts->app_status,
		   ts->max_write, ts->max_report_cfg, ts->last_code);
	seq_printf(s,
		   "irq_asserted=%d irq_physical=%d reset_logical=%d reset_physical=%d\n",
		   gpiod_get_value_cansleep(ts->irq_gpio),
		   gpiod_get_raw_value_cansleep(ts->irq_gpio),
		   gpiod_get_value_cansleep(ts->reset_gpio),
		   gpiod_get_raw_value_cansleep(ts->reset_gpio));
	seq_printf(s, "last_msg: %*ph\n", (int)ts->last_len, ts->last_msg);
	return 0;
}
DEFINE_SHOW_ATTRIBUTE(td_status);

static int td_probe(struct spi_device *spi)
{
	struct device *dev = &spi->dev;
	struct td4377 *ts;
	int ret;

	ts = devm_kzalloc(dev, sizeof(*ts), GFP_KERNEL);
	if (!ts)
		return -ENOMEM;
	ts->spi = spi;
	mutex_init(&ts->lock);
	INIT_WORK(&ts->upload_work, td_upload_work);
	ts->read_len = TD_MIN_READ;

	/* syna_tcm_spi_probe, core:4744-4765 */
	spi->mode = SPI_MODE_3;
	spi->bits_per_word = 8;
	ret = spi_setup(spi);
	if (ret)
		return ret;

	/* init_parse_dts gpio request, common:1702-1741 */
	ts->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(ts->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ts->reset_gpio),
				     "reset gpio\n");
	ts->irq_gpio = devm_gpiod_get(dev, "irq", GPIOD_IN);
	if (IS_ERR(ts->irq_gpio))
		return dev_err_probe(dev, PTR_ERR(ts->irq_gpio),
				     "irq gpio\n");
	/*
	 * No cs gpio request: cs-gpio tlmm57 is display LCD_CTL_CS
	 * bookkeeping downstream; GENI hardware CS0 drives gpio57
	 * (muxed qup02), and mainline rejects requesting it as a
	 * GPIO (-EINVAL on M5.25). See header comment.
	 */

	/* init_power_control, common:2384-2443 */
	ts->vcc_1v8 = devm_regulator_get_optional(dev, "vcc_1v8");
	if (PTR_ERR(ts->vcc_1v8) == -ENODEV)
		ts->vcc_1v8 = NULL;
	if (IS_ERR(ts->vcc_1v8))
		return dev_err_probe(dev, PTR_ERR(ts->vcc_1v8),
				     "vcc_1v8\n");
	if (ts->vcc_1v8) {
		regulator_set_voltage(ts->vcc_1v8, 1800000, 1800000);
		regulator_set_load(ts->vcc_1v8, 200000);
	}

	/*
	 * tp_power_init -> power_control -> syna_hw_reset at probe
	 * (common:2801-2840, core:3149-3161). Downstream releases
	 * reset here, long before HDL; holding it asserted from
	 * probe through panel prepare was a deviation.
	 */
	td_hw_reset(ts);

	ts->input = devm_input_allocate_device(dev);
	if (!ts->input)
		return -ENOMEM;
	ts->input->name = "Synaptics TD4377 Touchscreen";
	ts->input->phys = "spi/td4377";
	input_set_capability(ts->input, EV_ABS, ABS_MT_POSITION_X);
	input_set_capability(ts->input, EV_ABS, ABS_MT_POSITION_Y);
	input_set_abs_params(ts->input, ABS_MT_POSITION_X, 0,
			     TD_PANEL_X - 1, 0, 0);
	input_set_abs_params(ts->input, ABS_MT_POSITION_Y, 0,
			     TD_PANEL_Y - 1, 0, 0);
	input_set_abs_params(ts->input, ABS_MT_TOUCH_MAJOR, 0, 255, 0, 0);
	input_set_abs_params(ts->input, ABS_MT_WIDTH_MAJOR, 0, 255, 0, 0);
	ret = input_mt_init_slots(ts->input, TD_MAX_TOUCHES,
				  INPUT_MT_DIRECT | INPUT_MT_DROP_UNUSED);
	if (ret)
		return ret;
	ret = input_register_device(ts->input);
	if (ret)
		return ret;

	spi_set_drvdata(spi, ts);
	/* irq_flags_cover 0x2008 = ONESHOT|TRIGGER_LOW, core:4749 */
	ret = devm_request_threaded_irq(dev, spi->irq, NULL, td_irq,
					IRQF_TRIGGER_LOW | IRQF_ONESHOT,
					"td4377", ts);
	if (ret)
		return dev_err_probe(dev, ret, "irq\n");
	disable_irq_nosync(spi->irq); /* until HDL done, hdl_done */
	ts->irq_enabled = false;

	ts->follower.funcs = &td_follower_funcs;
	ret = devm_drm_panel_add_follower(dev, &ts->follower);
	if (ret) {
		dev_warn(dev, "panel follower %d, uploading now\n", ret);
		schedule_work(&ts->upload_work);
	}

	ts->debugfs = debugfs_create_dir("td4377", NULL);
	debugfs_create_file("status", 0444, ts->debugfs, ts,
			    &td_status_fops);
	dev_info(dev, "TD4377 probe ok spi mode 3 %u Hz irq %d\n",
		 spi->max_speed_hz, spi->irq);
	return 0;
}

static void td_remove(struct spi_device *spi)
{
	struct td4377 *ts = spi_get_drvdata(spi);

	cancel_work_sync(&ts->upload_work);
	debugfs_remove_recursive(ts->debugfs);
}

static const struct of_device_id td_of_match[] = {
	{ .compatible = "synaptics,td4377" },
	{ }
};
MODULE_DEVICE_TABLE(of, td_of_match);

static const struct spi_device_id td_id[] = {
	{ "td4377", 0 },
	{ }
};
MODULE_DEVICE_TABLE(spi, td_id);

static struct spi_driver td_driver = {
	.driver = {
		.name = "synaptics-td4377",
		.of_match_table = td_of_match,
	},
	.probe = td_probe,
	.remove = td_remove,
	.id_table = td_id,
};
module_spi_driver(td_driver);

MODULE_DESCRIPTION("Synaptics TD4377 TouchComm no-flash SPI touchscreen (oscaro)");
MODULE_LICENSE("GPL");
