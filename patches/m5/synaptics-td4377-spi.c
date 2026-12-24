// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Synaptics/OmniVision TD4377 TouchComm no-flash SPI touchscreen -- oscaro
 * (OnePlus Nord CE 2 Lite, CPH2409, project 21341, dtsi 21707)
 *
 * Identity, from OnePlusOSS branch
 * oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g read 2026-12-24:
 * oscar overlay-common (holi-oscar-overlay-common.dtsi:553-674)
 * describes exactly two touch ICs on qupv3_se2 SPI: synaptics@0
 * "synaptics,td4377" reg 0 9.6MHz and ilitek@1 reg 1. There is NO
 * novatek node for oscar; the cmdline tp_nt36672c_tm string and the
 * apollob/odin NT36672C files Hamza linked are other projects.
 * Device evidence: Ilitek ICE dummy read 0, NT36672C chip-id 0,
 * IRQ22 periodic, zero reports (M5.17-M5.21). TD4377 is the
 * remaining fitted candidate: a TouchComm host-download part with
 * no register chip-id -- after reset it queues an unsolicited
 * identify report a5 10 .. and waits for firmware download.
 *
 * Protocol ported clean-room from oplus_touchscreen_v2/
 * Synaptics/TD4377_noflash/synaptics_tcm_{core,zeroflash}.c:
 * SPI mode 3, write [cmd,len16,payload] chunked at 1024 with
 * CMD_CONTINUE_WRITE, read [a5,code,len16,payload,5a] predictive
 * sizing with a5 03 continued reads, IRQ level-low ATTN.
 * HDL: CMD_ROMBOOT_DOWNLOAD 0x45 (14 reserved bytes + ROMBOOT_APP_CODE,
 * one unchunked transfer), CMD_ROMBOOT_RUN_BOOTLOADER_FIRMWARE 0x42,
 * REPORT_HDL_STATUS 0x1b, CMD_DOWNLOAD_CONFIG 0x30 app then display.
 * Firmware: firmware-data-0 of synaptics@0 in oscar-21707-tp.dtsi
 * (AB258_DS_TD01 container), extracted at build time by
 * scripts/extract-touch-fw.py, never committed.
 * Touch report 0x11: 7 bytes/object, index|class nibble, x/y LE16
 * panel coords 4320x9648, widths.
 *
 * Power: incell TDDI, no touch supplies in DT. Panel rails power it:
 * vddio L13A 1.8V + LCD bias +-5.5V (ENP gpio53/ENN gpio99 + I2C
 * 0x3E, panel driver). Panel follower re-runs HDL on every wake
 * (downstream lcd_trigger_load_tp_fw_support).
 */

#include <linux/crc32.h>
#include <linux/debugfs.h>
#include <linux/delay.h>
#include <linux/firmware.h>
#include <linux/gpio/consumer.h>
#include <linux/input.h>
#include <linux/input/mt.h>
#include <linux/interrupt.h>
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
#define TD_FW_SIZE	153759
#define TD_MAX_TOUCHES	10
#define TD_PANEL_X	4320
#define TD_PANEL_Y	9648

#define TCM_MARKER	0xa5
#define TCM_PADDING	0x5a
#define CMD_CONTINUE_WRITE	0x01
#define CMD_IDENTIFY		0x02
#define CMD_GET_BOOT_INFO	0x10
#define CMD_GET_APPLICATION_INFO 0x20
#define CMD_SET_DYNAMIC_CONFIG	0x24
#define CMD_GET_TOUCH_REPORT_CONFIG 0x25
#define CMD_SET_TOUCH_REPORT_CONFIG 0x26
#define CMD_DOWNLOAD_CONFIG	0x30
#define CMD_ROMBOOT_RUN_BOOTLOADER 0x42
#define CMD_ROMBOOT_DOWNLOAD	0x45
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
	unsigned int uploads, irqs, reports, errors;
	unsigned int read_len;	/* predictive read sizing, downstream exact */
	u16 max_write;
	u16 fw_status;
	u8 mode;
	char part[17];
	u8 last_msg[64];
	unsigned int last_len;
};

static int td_spi_read_raw(struct td4377 *ts, u8 *buf, unsigned int len)
{
	memset(buf, 0xff, len);
	return spi_read(ts->spi, buf, len);
}

/* Read one TouchComm message. Returns payload length or <0.
 * code/payload filled. Downstream predictive sizing: first read
 * max(9, prev total); if longer, continued read remaining+2
 * expecting a5 03 prefix.
 */
static int td_read_msg(struct td4377 *ts, u8 *code, u8 *payload,
		       unsigned int max_payload)
{
	unsigned int first = max(ts->read_len, 9U);
	unsigned int total, plen;
	u8 *buf;
	int ret;

	buf = kmalloc(max(first, max_payload + 16), GFP_KERNEL);
	if (!buf)
		return -ENOMEM;
	ret = td_spi_read_raw(ts, buf, first);
	if (ret)
		goto out;
	if (buf[0] != TCM_MARKER) {
		dev_info(&ts->spi->dev, "msg marker %02x %02x %02x %02x\n",
			 buf[0], buf[1], buf[2], buf[3]);
		ret = -ENXIO;
		goto out;
	}
	*code = buf[1];
	plen = get_unaligned_le16(buf + 2);
	if (*code <= 0x0f && (*code == 0x00 || *code == 0x02))
		plen = 0; /* IDLE/BUSY force zero, downstream exact */
	total = plen + 5;
	if (plen > max_payload) {
		ret = -E2BIG;
		goto out;
	}
	if (total > first) {
		unsigned int rem = total - first;
		u8 *cont = kmalloc(rem + 2, GFP_KERNEL);

		if (!cont) {
			ret = -ENOMEM;
			goto out;
		}
		ret = td_spi_read_raw(ts, cont, rem + 2);
		if (!ret && (cont[0] != TCM_MARKER || cont[1] != 0x03))
			ret = -EIO;
		if (!ret)
			memcpy(buf + first, cont + 2, rem);
		kfree(cont);
		if (ret)
			goto out;
	}
	if (buf[4 + plen] != TCM_PADDING) {
		dev_warn(&ts->spi->dev, "msg padding %02x code %02x len %u\n",
			 buf[4 + plen], *code, plen);
		ret = -EIO;
		goto out;
	}
	memcpy(payload, buf + 4, plen);
	ts->read_len = total;
	ts->last_len = min(total, (unsigned int)sizeof(ts->last_msg));
	memcpy(ts->last_msg, buf, ts->last_len);
	ret = plen;
out:
	kfree(buf);
	return ret;
}

static int td_wait_irq(struct td4377 *ts, unsigned int timeout_ms)
{
	unsigned int waited = 0;

	/* irq-gpios GPIO_ACTIVE_LOW: logical 1 = ATTN asserted
	 * (physical low, downstream irq_flags_cover 0x2008 =
	 * IRQF_TRIGGER_LOW). M5.22/23 waited while asserted and
	 * returned instantly when deasserted, reading 0x00 before
	 * the IC booted. Wait while NOT asserted. */
	while (!gpiod_get_value_cansleep(ts->irq_gpio)) {
		if (waited >= timeout_ms)
			return -ETIMEDOUT;
		usleep_range(1000, 2000);
		waited++;
	}
	return 0;
}

/* Write command, chunked unless unchunked (ROMBOOT_DOWNLOAD). */
static int td_write_cmd(struct td4377 *ts, u8 cmd, const u8 *payload,
			unsigned int len, bool unchunked)
{
	unsigned int chunk = min_t(unsigned int, ts->max_write ? ts->max_write : 1024, 1024);
	unsigned int sent = 0;
	u8 *buf;
	int ret;

	buf = kmalloc(unchunked ? len + 3 : chunk + 3, GFP_KERNEL);
	if (!buf)
		return -ENOMEM;
	if (unchunked || len + 3 <= chunk) {
		buf[0] = cmd;
		put_unaligned_le16(len, buf + 1);
		memcpy(buf + 3, payload, len);
		ret = spi_write(ts->spi, buf, len + 3);
		goto out;
	}
	/* first chunk: cmd + len + payload to fill chunk-1 space */
	{
		unsigned int first = chunk - 3;

		buf[0] = cmd;
		put_unaligned_le16(len, buf + 1);
		memcpy(buf + 3, payload, first);
		ret = spi_write(ts->spi, buf, chunk);
		if (ret)
			goto out;
		sent = first;
		while (sent < len) {
			unsigned int n = min(len - sent, chunk - 1);

			msleep(1);
			buf[0] = CMD_CONTINUE_WRITE;
			memcpy(buf + 1, payload + sent, n);
			ret = spi_write(ts->spi, buf, n + 1);
			if (ret)
				goto out;
			sent += n;
		}
	}
out:
	kfree(buf);
	return ret;
}

/* Command + wait ATTN + read response. Returns payload len or <0.
 * Unsolicited reports arriving instead are logged and returned
 * via code so caller can handle HDL_STATUS etc.
 */
static int td_cmd(struct td4377 *ts, u8 cmd, const u8 *payload,
		  unsigned int len, bool unchunked, u8 *rcode,
		  u8 *resp, unsigned int max_resp, unsigned int timeout_ms)
{
	int ret = td_write_cmd(ts, cmd, payload, len, unchunked);

	if (ret)
		return ret;
	ret = td_wait_irq(ts, timeout_ms);
	if (ret)
		return ret;
	return td_read_msg(ts, rcode, resp, max_resp);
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
		/* Downstream zeroflash_parse_fw_image exact:
		 * checksum == crc32(~0, content, length) ^ ~0.
		 * Kernel crc32() does not invert at either end, so
		 * the final ^ ~0 is required (M5.22 omitted it ->
		 * every area failed -EBADMSG, fw parse -74).
		 */
		if ((crc32(~0, d + 36, len) ^ ~0) != crc)
			return -EBADMSG;
		/* id_string is space-padded to 16 (APP_CONFIG + 6
		 * spaces), not NUL-padded: downstream compares with
		 * strncmp(id_string, ID, strlen(ID)) exact. strcmp
		 * would miss APP_CONFIG/DISPLAY -> -EINVAL.
		 */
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

static void td_report_touch(struct td4377 *ts, const u8 *p, unsigned int len)
{
	unsigned int i, n = len / 7;
	bool seen[TD_MAX_TOUCHES] = {};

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
			input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, false);
			continue;
		}
		seen[idx] = true;
		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, true);
		input_report_abs(ts->input, ABS_MT_POSITION_X, x);
		input_report_abs(ts->input, ABS_MT_POSITION_Y, y);
		input_report_abs(ts->input, ABS_MT_TOUCH_MAJOR, w);
		input_report_abs(ts->input, ABS_MT_WIDTH_MAJOR, w);
	}
	/* slots absent from report are released by caller sync */
	input_mt_sync_frame(ts->input);
	input_sync(ts->input);
	ts->reports++;
}

static int td_identify(struct td4377 *ts)
{
	u8 code, resp[64];
	int ret = td_cmd(ts, CMD_IDENTIFY, NULL, 0, false, &code, resp,
			 sizeof(resp), 1000);

	if (ret < 0)
		return ret;
	/* status OK payload is identify struct; report form also ok */
	if (ret >= 24) {
		ts->mode = resp[1];
		memcpy(ts->part, resp + 2, 16);
		ts->part[16] = 0;
		ts->max_write = get_unaligned_le16(resp + 22);
		dev_info(&ts->spi->dev, "identify code %02x mode %02x part %s max_write %u\n",
			 code, ts->mode, ts->part, ts->max_write);
	} else {
		dev_info(&ts->spi->dev, "identify code %02x len %d %*ph\n",
			 code, ret, ret, resp);
	}
	return 0;
}

static int td_download_config(struct td4377 *ts, u8 type,
			      const struct td_area *area)
{
	unsigned int pad = (type == 1) ? ((8 - (area->len % 8)) % 8) : 0;
	unsigned int len = 2 + area->len + pad;
	u8 *buf = kzalloc(len, GFP_KERNEL);
	u8 code, resp[16];
	int ret, tries;

	if (!buf)
		return -ENOMEM;
	buf[0] = 1; /* hdl_version, downstream: 2 only if reported 2 */
	buf[1] = type;
	memcpy(buf + 2, area->data, area->len);
	for (tries = 0; tries < 10; tries++) {
		ret = td_cmd(ts, CMD_DOWNLOAD_CONFIG, buf, len, false,
			     &code, resp, sizeof(resp), 3000);
		if (ret >= 2) {
			ts->fw_status = get_unaligned_le16(resp);
			dev_info(&ts->spi->dev, "download_config type %u status %04x\n",
				 type, ts->fw_status);
			break;
		}
		dev_warn(&ts->spi->dev, "download_config type %u try %d ret %d code %02x\n",
			 type, tries, ret, code);
		msleep(50);
	}
	kfree(buf);
	return ret < 0 ? ret : 0;
}

static int td_upload(struct td4377 *ts)
{
	const struct firmware *fw;
	struct td_area app, cfg, disp;
	u8 code, resp[128];
	u8 *buf;
	int ret;

	ret = request_firmware(&fw, TD_FW_NAME, &ts->spi->dev);
	if (ret)
		return ret;
	ret = td_parse_fw(fw, &app, &cfg, &disp);
	if (ret) {
		dev_err(&ts->spi->dev, "fw parse %d size %zu\n", ret, fw->size);
		goto out_fw;
	}
	dev_info(&ts->spi->dev, "fw app %u cfg %u disp %u\n",
		 app.len, cfg.len, disp.len);

	/* reset pulse: low 20ms, high, wait identify ATTN */
	gpiod_set_value_cansleep(ts->reset_gpio, 1);
	msleep(20);
	gpiod_set_value_cansleep(ts->reset_gpio, 0);
	/* Downstream syna_hw_reset exact: gpio false, 20ms,
	 * gpio true, msleep(200) before any SPI. Ours read
	 * identify immediately -> marker 00 00 00 00. */
	msleep(200);
	ret = td_wait_irq(ts, 1000);
	if (ret) {
		dev_err(&ts->spi->dev, "no ATTN after reset (irq_raw=%d) -- not TD4377 or power/reset/CS wrong\n",
			gpiod_get_value_cansleep(ts->irq_gpio));
		goto out_fw;
	}
	ret = td_read_msg(ts, &code, resp, sizeof(resp));
	if (ret < 0) {
		dev_err(&ts->spi->dev, "identify read %d\n", ret);
		goto out_fw;
	}
	dev_info(&ts->spi->dev, "first msg code %02x len %d %*ph\n",
		 code, ret, min(ret, 32), resp);
	if (code == RPT_IDENTIFY && ret >= 24) {
		ts->mode = resp[1];
		memcpy(ts->part, resp + 2, 16);
		ts->part[16] = 0;
		ts->max_write = get_unaligned_le16(resp + 22);
		dev_info(&ts->spi->dev, "TD4377 part %s mode %02x max_write %u\n",
			 ts->part, ts->mode, ts->max_write);
	}

	/* ROMBOOT download: 14 reserved + app code, unchunked */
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
	dev_info(&ts->spi->dev, "romboot download ret %d code %02x\n", ret, code);
	if (ret < 0)
		goto out_fw;

	ret = td_write_cmd(ts, CMD_ROMBOOT_RUN_BOOTLOADER, NULL, 0, false);
	if (ret)
		goto out_fw;
	ret = td_wait_irq(ts, 3000);
	if (ret)
		goto out_fw;
	ret = td_read_msg(ts, &code, resp, sizeof(resp));
	if (ret < 2 || code != RPT_HDL_STATUS) {
		dev_err(&ts->spi->dev, "hdl status ret %d code %02x\n", ret, code);
		ret = ret < 0 ? ret : -EIO;
		goto out_fw;
	}
	ts->fw_status = get_unaligned_le16(resp);
	dev_info(&ts->spi->dev, "hdl_status %04x\n", ts->fw_status);

	if (ts->fw_status & BIT(2)) {
		ret = td_download_config(ts, 1, &cfg);
		if (ret)
			goto out_fw;
	}
	if (ts->fw_status & BIT(1)) {
		ret = td_download_config(ts, 2, &disp);
		if (ret)
			goto out_fw;
	}

	ret = td_identify(ts);
	if (ret)
		goto out_fw;
	/* app info + report config readback (log; default config kept) */
	ret = td_cmd(ts, CMD_GET_APPLICATION_INFO, NULL, 0, false, &code,
		     resp, sizeof(resp), 1000);
	dev_info(&ts->spi->dev, "app_info ret %d code %02x %*ph\n",
		 ret, code, min(max(ret, 0), 48), resp);
	ret = td_cmd(ts, CMD_GET_TOUCH_REPORT_CONFIG, NULL, 0, false, &code,
		     resp, sizeof(resp), 1000);
	dev_info(&ts->spi->dev, "report_config ret %d code %02x %*ph\n",
		 ret, code, min(max(ret, 0), 64), resp);
	/* dynamic config: wakeup gesture mode off (normal mode) */
	{
		u8 dc[3] = { 0x09, 0x00, 0x00 };

		ret = td_cmd(ts, CMD_SET_DYNAMIC_CONFIG, dc, 3, false,
			     &code, resp, sizeof(resp), 1000);
		dev_info(&ts->spi->dev, "set_dynamic ret %d code %02x\n", ret, code);
	}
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
	/* Downstream: IRQ disabled until HDL done, enabled
	 * after (syna_tcm_hdl_finished enable_irq). Level-low
	 * ATTN + no-op handler = 2.7M IRQ storm in M5.23. */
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
	while (gpiod_get_value_cansleep(ts->irq_gpio)) {
		ret = td_read_msg(ts, &code, resp, 512);
		if (ret < 0) {
			ts->errors++;
			break;
		}
		if (code == RPT_TOUCH)
			td_report_touch(ts, resp, ret);
		else
			dev_info(&ts->spi->dev, "report code %02x len %d\n",
				 code, ret);
	}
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
		   ts->running, ts->uploads, ts->irqs, ts->reports, ts->errors);
	seq_printf(s, "mode=%02x part=%s fw_status=%04x irq_asserted=%d irq_physical=%d reset_logical=%d\n",
		   ts->mode, ts->part, ts->fw_status,
		   gpiod_get_value_cansleep(ts->irq_gpio),
		   gpiod_get_raw_value_cansleep(ts->irq_gpio),
		   gpiod_get_value_cansleep(ts->reset_gpio));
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
	ts->read_len = 9;

	spi->mode = SPI_MODE_3; /* downstream CORE.c:4745 */
	spi->bits_per_word = 8;
	ret = spi_setup(spi);
	if (ret)
		return ret;

	ts->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(ts->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ts->reset_gpio), "reset gpio\n");
	ts->irq_gpio = devm_gpiod_get(dev, "irq", GPIOD_IN);
	if (IS_ERR(ts->irq_gpio))
		return dev_err_probe(dev, PTR_ERR(ts->irq_gpio), "irq gpio\n");
	ts->vcc_1v8 = devm_regulator_get_optional(dev, "vcc_1v8");
	if (PTR_ERR(ts->vcc_1v8) == -ENODEV)
		ts->vcc_1v8 = NULL;
	if (IS_ERR(ts->vcc_1v8))
		return dev_err_probe(dev, PTR_ERR(ts->vcc_1v8), "vcc_1v8\n");
	if (ts->vcc_1v8) {
		regulator_set_voltage(ts->vcc_1v8, 1800000, 1800000);
		regulator_set_load(ts->vcc_1v8, 200000);
	}

	ts->input = devm_input_allocate_device(dev);
	if (!ts->input)
		return -ENOMEM;
	ts->input->name = "Synaptics TD4377 Touchscreen";
	ts->input->phys = "spi/td4377";
	input_set_capability(ts->input, EV_ABS, ABS_MT_POSITION_X);
	input_set_capability(ts->input, EV_ABS, ABS_MT_POSITION_Y);
	input_set_abs_params(ts->input, ABS_MT_POSITION_X, 0, TD_PANEL_X - 1, 0, 0);
	input_set_abs_params(ts->input, ABS_MT_POSITION_Y, 0, TD_PANEL_Y - 1, 0, 0);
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
	ret = devm_request_threaded_irq(dev, spi->irq, NULL, td_irq,
					IRQF_TRIGGER_LOW | IRQF_ONESHOT,
					"td4377", ts);
	if (ret)
		return dev_err_probe(dev, ret, "irq\n");
	enable_irq_wake(spi->irq);
	disable_irq_nosync(spi->irq); /* until HDL done, downstream exact */
	ts->irq_enabled = false;

	ts->follower.funcs = &td_follower_funcs;
	ret = devm_drm_panel_add_follower(dev, &ts->follower);
	if (ret) {
		dev_warn(dev, "panel follower %d, uploading now\n", ret);
		schedule_work(&ts->upload_work);
	}
	/* else panel_prepared schedules upload once rails are on;
	 * M5.23 also scheduled at probe -> two uploads, first
	 * before panel power. */

	ts->debugfs = debugfs_create_dir("td4377", NULL);
	debugfs_create_file("status", 0444, ts->debugfs, ts, &td_status_fops);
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
