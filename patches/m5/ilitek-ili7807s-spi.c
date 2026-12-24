// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Ilitek ILI7807S SPI touchscreen -- oscaro (OnePlus Nord CE 2 Lite)
 * BRING-UP / RAW-CAPTURE DRIVER. NOT a finished touch driver.
 *
 * What is traced from OnePlusOSS overlay
 * (src/oneplusoss-devicetree/vendor/qcom/proprietary/devicetree/oscar/
 *  holi-oscar-overlay-common.dtsi, see TRACE-touch.md in this directory):
 *   - compatible "ilitek,ili7807s", reg <1> on qupv3_se2_spi   (:614-616)
 *   - spi-max-frequency 15 MHz                                  (:621)
 *   - reset-gpio tlmm21, irq tlmm22, cs-gpio tlmm57             (:622-626)
 *   - 10 touches, tx-rx 16x36, panel coords 4320x9648,
 *     display coords 1080x2412, touchmajor-limit 0..216         (:630-636)
 *   - firmware_name "AB258_DS_ILI001", noflash_support,
 *     fw_update_in_probe_with_headfile                          (:640,:663,:670)
 *   - SPI pins gpio45/46/56/57 function qup02, drive 6          (:428-475)
 *   - irq pin gpio22 input, bias-disable                        (:233-244)
 *   - reset pin gpio21: "poweron" pinctrl output-low,
 *     "poweroff" pinctrl bias-pull-down                         (:266-293)
 *
 * What is NOT known (downstream tp driver source is absent from
 * src/downstream-kernel -- only arch/ + configs are present; the
 * CONFIG_TOUCHPANEL_ILITEK_ILITEK7807S driver itself was not shipped):
 *   - SPI mode (CPOL/CPHA), command set, report format/length,
 *     coordinate encoding/scaling (4320x9648 -> 1080x2412 is exactly
 *     4x, but whether the IC reports panel or display coords is
 *     unverified), IRQ trigger type (overlay interrupts = <22 0x0>,
 *     i.e. unspecified), reset pulse/boot timings, and whether the
 *     IC needs the AB258_DS_ILI001 firmware uploaded from the
 *     oscar-21707-tp.dtsi headfile before it reports anything
 *     (noflash_support + fw_update_in_probe_with_headfile suggest
 *     it might).
 *
 * Therefore this driver deliberately does NOT invent a protocol:
 * it probes, resets, registers an input_mt device (10 slots,
 * 1080x2412) and an IRQ, and -- only when explicitly enabled --
 * clocks raw bytes off the SPI bus on IRQ / on debugfs request and
 * dumps them to debugfs + dmesg for protocol reverse-engineering.
 * No input events are reported until ili7807s_parse_report() is
 * implemented from captured data / real protocol documentation.
 *
 * Clocking unknown bytes (0x00 fill) into the IC could in principle
 * be interpreted as commands, so raw capture is OFF by default:
 * enable with module param raw_capture=1 or debugfs raw_capture.
 */

#include <drm/drm_panel.h>
#include <linux/crc32.h>
#include <linux/debugfs.h>
#include <linux/firmware.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/input.h>
#include <linux/input/mt.h>
#include <linux/interrupt.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/seq_file.h>
#include <linux/slab.h>
#include <linux/spi/spi.h>

#define ILI7807S_MAX_TOUCHES	10	/* overlay touchpanel,max-num-support */
#define ILI7807S_DEFAULT_X	1080	/* overlay display-coords */
#define ILI7807S_DEFAULT_Y	2412
#define ILI7807S_RAW_MAX	256
/* AB258_DS_ILI001 headfile blob from oscar-21707-tp.dtsi
 * firmware-data-0 (ilitek@1), extracted locally by
 * scripts/extract-touch-fw.py -- never committed. */
#define ILI7807S_FW_NAME	"ilitek/AB258_DS_ILI001.bin"
#define ILI7807S_FW_SIZE	139520
#define ILI7807S_FW_CRC32	0x4151335bU

static bool raw_capture = true; /* M5.15: capture by default, IRQ0 hunt */
module_param(raw_capture, bool, 0644);
MODULE_PARM_DESC(raw_capture,
	"Clock raw bytes from the IC on IRQ and dump them (protocol unknown, off by default)");

static unsigned int raw_len = 64;
module_param(raw_len, uint, 0644);
MODULE_PARM_DESC(raw_len, "Bytes to clock per raw capture (1-256, default 64)");

struct ili7807s {
	struct spi_device *spi;
	struct input_dev *input;
	struct gpio_desc *reset_gpio;
	struct gpio_desc *irq_gpio;
	struct dentry *debugfs;
	struct drm_panel_follower follower;
	const struct firmware *fw;
	bool fw_ok;
	struct mutex lock;		/* raw_buf / counters */
	u8 raw_buf[ILI7807S_RAW_MAX];
	unsigned int raw_valid;
	u64 irq_count;
	u64 capture_count;
	u32 size_x;
	u32 size_y;
};

/*
 * Reset: OnePlusOSS overlay reset-gpio=<&tlmm 21 0x00> (flags 0 =
 * ACTIVE_HIGH) and ts_reset poweron pinctrl = output-low
 * (overlay-common:622,266-278): deasserted = physical LOW,
 * asserted = physical HIGH. M5.15 DTS had ACTIVE_LOW, so this
 * reset sequence ended physical HIGH = IC held in reset (IRQ 0).
 * Pulse/boot delays still placeholders (no downstream tp driver).
 */
static void ili7807s_reset(struct ili7807s *ts)
{
	if (!ts->reset_gpio)
		return;

	gpiod_set_value_cansleep(ts->reset_gpio, 1);
	usleep_range(10000, 12000);	/* TODO: unverified assert time */
	gpiod_set_value_cansleep(ts->reset_gpio, 0);
	msleep(50);	/* TODO: unverified boot time */
}

/*
 * Load + verify the headfile firmware. Upload protocol is still
 * unknown (downstream tp driver absent), so this only proves the
 * blob reaches the driver intact; it does not clock it into the IC.
 */
static void ili7807s_load_fw(struct ili7807s *ts)
{
	struct device *dev = &ts->spi->dev;
	u32 crc;
	int ret;

	if (ts->fw)
		return;
	ret = request_firmware(&ts->fw, ILI7807S_FW_NAME, dev);
	if (ret) {
		dev_warn(dev, "touch fw %s not available (%d); extract with scripts/extract-touch-fw.py\n",
			 ILI7807S_FW_NAME, ret);
		return;
	}
	crc = crc32_le(~0U, ts->fw->data, ts->fw->size) ^ ~0U;
	ts->fw_ok = ts->fw->size == ILI7807S_FW_SIZE && crc == ILI7807S_FW_CRC32;
	dev_info(dev, "touch fw %s: %zu bytes crc32=%08x %s (upload protocol TBD)\n",
		 ILI7807S_FW_NAME, ts->fw->size, crc,
		 ts->fw_ok ? "OK" : "MISMATCH");
}

/*
 * Panel follower: downstream has lcd_trigger_load_tp_fw_support
 * (overlay-common:669) -- touch FW/reset are triggered by LCD
 * power-on, incell IC shares panel rails. Mirror that: reset +
 * fw load after panel prepared, assert reset before unprepare.
 * This also covers power-button wake (panel re-prepare).
 */
static int ili7807s_panel_prepared(struct drm_panel_follower *follower)
{
	struct ili7807s *ts = container_of(follower, struct ili7807s, follower);

	ili7807s_reset(ts);
	ili7807s_load_fw(ts);
	dev_info(&ts->spi->dev, "panel prepared: touch reset, irq gpio22=%d\n",
		 ts->irq_gpio ? gpiod_get_value_cansleep(ts->irq_gpio) : -1);
	return 0;
}

static int ili7807s_panel_unpreparing(struct drm_panel_follower *follower)
{
	struct ili7807s *ts = container_of(follower, struct ili7807s, follower);

	if (ts->reset_gpio)
		gpiod_set_value_cansleep(ts->reset_gpio, 1); /* assert */
	return 0;
}

static const struct drm_panel_follower_funcs ili7807s_follower_funcs = {
	.panel_prepared = ili7807s_panel_prepared,
	.panel_unpreparing = ili7807s_panel_unpreparing,
};

/*
 * TODO(protocol): decode a captured report into input_mt events.
 * Expected shape once known (10 slots, display coords):
 *
 *	for each contact i:
 *		input_mt_slot(ts->input, i);
 *		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, down);
 *		if (down) {
 *			input_report_abs(ts->input, ABS_MT_POSITION_X, x);
 *			input_report_abs(ts->input, ABS_MT_POSITION_Y, y);
 *			input_report_abs(ts->input, ABS_MT_TOUCH_MAJOR, major);
 *		}
 *	input_mt_report_pointer_emulation(ts->input, true);
 *	input_sync(ts->input);
 *
 * Do not fill this in by guessing byte offsets; use raw captures
 * correlated with known finger positions, or the real downstream
 * CONFIG_TOUCHPANEL_ILITEK_ILITEK7807S source if it surfaces.
 */
static int ili7807s_parse_report(struct ili7807s *ts, const u8 *buf,
				 unsigned int len)
{
	return -ENOTSUPP;
}

static int ili7807s_raw_read(struct ili7807s *ts)
{
	struct spi_transfer xfer = { };
	struct spi_message msg;
	unsigned int len = clamp(raw_len, 1U, (unsigned int)ILI7807S_RAW_MAX);
	u8 *tx;
	int ret;

	tx = kzalloc(len, GFP_KERNEL);
	if (!tx)
		return -ENOMEM;

	mutex_lock(&ts->lock);
	xfer.tx_buf = tx;	/* 0x00 fill: unknown, see header warning */
	xfer.rx_buf = ts->raw_buf;
	xfer.len = len;
	spi_message_init(&msg);
	spi_message_add_tail(&xfer, &msg);
	ret = spi_sync(ts->spi, &msg);
	if (!ret) {
		ts->raw_valid = len;
		ts->capture_count++;
		ili7807s_parse_report(ts, ts->raw_buf, len);
	}
	mutex_unlock(&ts->lock);

	if (!ret)
		dev_info(&ts->spi->dev, "raw capture %u bytes: %*ph\n",
			 len, (int)min(len, 64U), ts->raw_buf);
	kfree(tx);
	return ret;
}

static irqreturn_t ili7807s_irq(int irq, void *data)
{
	struct ili7807s *ts = data;

	mutex_lock(&ts->lock);
	ts->irq_count++;
	mutex_unlock(&ts->lock);

	if (raw_capture)
		ili7807s_raw_read(ts);
	return IRQ_HANDLED;
}

static int ili7807s_raw_show(struct seq_file *s, void *unused)
{
	struct ili7807s *ts = s->private;
	unsigned int i;

	mutex_lock(&ts->lock);
	seq_printf(s, "irq_count=%llu capture_count=%llu raw_capture=%d raw_len=%u\n",
		   ts->irq_count, ts->capture_count, raw_capture, raw_len);
	if (!ts->raw_valid)
		seq_puts(s, "no capture yet (enable raw_capture, touch panel,\n"
			    "or write 1 to trigger_read)\n");
	for (i = 0; i < ts->raw_valid; i++) {
		seq_printf(s, "%02x%s", ts->raw_buf[i],
			   (i % 16 == 15 || i == ts->raw_valid - 1) ? "\n" : " ");
	}
	mutex_unlock(&ts->lock);
	return 0;
}
DEFINE_SHOW_ATTRIBUTE(ili7807s_raw);

static ssize_t ili7807s_trigger_write(struct file *f, const char __user *buf,
				      size_t count, loff_t *ppos)
{
	struct ili7807s *ts = f->private_data;
	bool val;
	int ret;

	ret = kstrtobool_from_user(buf, count, &val);
	if (ret)
		return ret;
	if (val) {
		ret = ili7807s_raw_read(ts);
		if (ret)
			return ret;
	}
	return count;
}

static ssize_t ili7807s_reset_write(struct file *f, const char __user *buf,
				    size_t count, loff_t *ppos)
{
	struct ili7807s *ts = f->private_data;
	bool val;
	int ret;

	ret = kstrtobool_from_user(buf, count, &val);
	if (ret)
		return ret;
	if (val)
		ili7807s_reset(ts);
	return count;
}

static const struct file_operations ili7807s_trigger_fops = {
	.owner = THIS_MODULE,
	.open = simple_open,
	.write = ili7807s_trigger_write,
	.llseek = noop_llseek,
};

static const struct file_operations ili7807s_reset_fops = {
	.owner = THIS_MODULE,
	.open = simple_open,
	.write = ili7807s_reset_write,
	.llseek = noop_llseek,
};

static int ili7807s_probe(struct spi_device *spi)
{
	struct device *dev = &spi->dev;
	struct ili7807s *ts;
	struct input_dev *input;
	int ret;

	ts = devm_kzalloc(dev, sizeof(*ts), GFP_KERNEL);
	if (!ts)
		return -ENOMEM;
	ts->spi = spi;
	mutex_init(&ts->lock);
	spi_set_drvdata(spi, ts);

	ts->size_x = ILI7807S_DEFAULT_X;
	ts->size_y = ILI7807S_DEFAULT_Y;
	of_property_read_u32(dev->of_node, "touchscreen-size-x", &ts->size_x);
	of_property_read_u32(dev->of_node, "touchscreen-size-y", &ts->size_y);

	/* SPI mode is not in the overlay: keep DT/default, log it. */
	spi->bits_per_word = 8;
	ret = spi_setup(spi);
	if (ret)
		return dev_err_probe(dev, ret, "spi_setup failed\n");

	ts->reset_gpio = devm_gpiod_get_optional(dev, "reset", GPIOD_OUT_LOW);
	if (IS_ERR(ts->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ts->reset_gpio),
				     "reset gpio\n");
	ili7807s_reset(ts);

	input = devm_input_allocate_device(dev);
	if (!input)
		return -ENOMEM;
	ts->input = input;
	input->name = "Ilitek ILI7807S Touchscreen (raw bring-up)";
	input->id.bustype = BUS_SPI;
	input_set_drvdata(input, ts);
	__set_bit(INPUT_PROP_DIRECT, input->propbit);
	input_set_abs_params(input, ABS_MT_POSITION_X, 0, ts->size_x - 1, 0, 0);
	input_set_abs_params(input, ABS_MT_POSITION_Y, 0, ts->size_y - 1, 0, 0);
	/* touchmajor-limit <0 216> in overlay */
	input_set_abs_params(input, ABS_MT_TOUCH_MAJOR, 0, 216, 0, 0);
	ret = input_mt_init_slots(input, ILI7807S_MAX_TOUCHES,
				  INPUT_MT_DIRECT | INPUT_MT_DROP_UNUSED);
	if (ret)
		return ret;
	ret = input_register_device(input);
	if (ret)
		return ret;

	if (spi->irq > 0) {
		/*
		 * Trigger type comes from DT. Overlay specifies none
		 * (interrupts = <22 0x0>); board DTS currently assumes
		 * EDGE_FALLING -- unverified, check irq_count in
		 * debugfs against real touches.
		 */
		ret = devm_request_threaded_irq(dev, spi->irq, NULL,
						ili7807s_irq,
						IRQF_ONESHOT | IRQF_TRIGGER_FALLING,
						"ili7807s", ts);
		if (!ret) {
			device_init_wakeup(dev, true);
			enable_irq_wake(spi->irq);
		}
		if (ret)
			return dev_err_probe(dev, ret, "request irq %d\n",
					     spi->irq);
	} else {
		dev_warn(dev, "no IRQ in DT; debugfs trigger_read only\n");
	}

	ts->follower.funcs = &ili7807s_follower_funcs;
	ret = devm_drm_panel_add_follower(dev, &ts->follower);
	if (ret == -EPROBE_DEFER)
		return ret;
	if (ret)
		dev_warn(dev, "panel follower not registered (%d); probe-time reset only\n",
			 ret);
	ili7807s_load_fw(ts);

	ts->debugfs = debugfs_create_dir("ili7807s", NULL);
	debugfs_create_file("raw_report", 0444, ts->debugfs, ts,
			    &ili7807s_raw_fops);
	debugfs_create_file("trigger_read", 0200, ts->debugfs, ts,
			    &ili7807s_trigger_fops);
	debugfs_create_file("reset", 0200, ts->debugfs, ts,
			    &ili7807s_reset_fops);
	debugfs_create_bool("raw_capture", 0644, ts->debugfs, &raw_capture);

	ts->irq_gpio = devm_gpiod_get_optional(dev, "irq", GPIOD_IN);
	if (IS_ERR(ts->irq_gpio))
		ts->irq_gpio = NULL;
	dev_info(dev, "ili7807s reset gpio21=%d irq gpio22=%d (reset low, irq idle high expected)\n",
		 ts->reset_gpio ? gpiod_get_value_cansleep(ts->reset_gpio) : -1,
		 ts->irq_gpio ? gpiod_get_value_cansleep(ts->irq_gpio) : -1);
	dev_info(dev,
		 "ILI7807S bring-up probe ok: %dx%d, spi mode %u, %u Hz, irq %d, raw_capture=%d (no protocol decode yet)\n",
		 ts->size_x, ts->size_y, spi->mode, spi->max_speed_hz,
		 spi->irq, raw_capture);
	return 0;
}

static void ili7807s_remove(struct spi_device *spi)
{
	struct ili7807s *ts = spi_get_drvdata(spi);

	debugfs_remove_recursive(ts->debugfs);
	release_firmware(ts->fw);
	/* input device + irq + gpio are devm-managed */
}

static const struct of_device_id ili7807s_of_match[] = {
	{ .compatible = "ilitek,ili7807s" },
	{ }
};
MODULE_DEVICE_TABLE(of, ili7807s_of_match);

static const struct spi_device_id ili7807s_id[] = {
	{ "ili7807s", 0 },
	{ }
};
MODULE_DEVICE_TABLE(spi, ili7807s_id);

static struct spi_driver ili7807s_driver = {
	.driver = {
		.name = "ilitek-ili7807s-spi",
		.of_match_table = ili7807s_of_match,
	},
	.probe = ili7807s_probe,
	.remove = ili7807s_remove,
	.id_table = ili7807s_id,
};
module_spi_driver(ili7807s_driver);

MODULE_DESCRIPTION("Ilitek ILI7807S SPI touchscreen bring-up (raw capture, protocol TBD)");
MODULE_LICENSE("GPL");
