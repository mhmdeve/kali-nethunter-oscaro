// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Ilitek ILI7807S SPI touchscreen -- oscaro (OnePlus Nord CE 2 Lite,
 * CPH2409 / SM6375). No-flash TDDI part: the AP firmware lives in IRAM
 * and must be host-downloaded after every panel power-on.
 *
 * Clean-room reimplementation from studying the public OnePlusOSS
 * downstream driver (branch oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g,
 * repo android_kernel_modules_and_devicetree_oneplus_sm6375,
 * vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/ilitek/
 * ilitek7807s/{ili7807s_qcom,ili7807s_ic,ili7807s_fw}.c + ili7807s.h,
 * and touchpanel_common_driver.c). Protocol facts used, with the
 * downstream file:line they were read from:
 *
 *  SPI: mode 0, 8 bpw; downstream forces chip_select=0 and
 *    max_speed_hz=freq[SPI_CLK=9]=10 MHz despite DT 15 MHz
 *    (ili7807s_qcom.c:2367-2412, ili7807s.h:80,341-356).
 *    M5.29: DT reg=<1> kept, driver spi_set_chipselect(spi,0,0)
 *    before spi_setup (ili7807s_qcom.c:2394-2395) so GENI CS0
 *    asserts gpio57 (qup02 mux, overlay-common:443-481).
 *    M5.28 held gpio57 high as GPIO: CS never asserted.
 *    cs-gpio DT prop is bookkeeping only, never requested
 *    (strict pinmux -EINVAL). Speed capped to 10 MHz.
 *  Framing (ili7807s_qcom.c:29-161 split, :303-445 wrapper,
 *    ili7807s.h:321-323): write = [0x82, len_be16, payload...] then
 *    1 ms delay; in ICE mode write = [0x82, payload...] (no length).
 *    Read = clock [0x83, 0...] for 1+2+len bytes; rx[1] must be
 *    ACK 0xA3 (else SPI recovery downstream), payload at rx[3..].
 *    ICE read has no ACK/length: 1+len bytes, payload at rx[1..].
 *  Reset GPIO is physical active-low: ili_tp_reset() drives
 *    1 (1 ms) -> 0 (5 ms) -> 1 (rst_edge_delay=10 ms)
 *    (ili7807s_qcom.c:2414-2424, :3620); power-off holds it low
 *    (:2580-2590). DT must say GPIO_ACTIVE_LOW. (M5.16 had this
 *    inverted, leaving the IC held in reset: IRQ count 0.)
 *  IRQ: overlay irq-gpio flags 0x2002 = IRQF_ONESHOT|TRIGGER_FALLING,
 *    passed straight to devm_request_threaded_irq
 *    (touchpanel_common_driver.c:1702-1703,2732-2734).
 *  ICE mode (ili7807s_ic.c:190-236): enter payload
 *    {0x25,0x62,0x10,0x18} (mcu off), exit {0x1B,0x62,0x10,0x18};
 *    register access payload {0x25, addr_le24, data_le...} write,
 *    {0x25, addr_le24} + ICE read (ili7807s_ic.c:111-188).
 *  Chip ID (ili7807s_ic.c:57-87,938-1011,1013-1023): dummy
 *    write/read 0xA55A5AA5 at 0x51024, PID at 0x4009C (id = pid>>16,
 *    0x7807 expected), OTP 0x400A0, ANA 0x400A4.
 *  Firmware container (ili7807s_fw.c:656-750): 256-byte ILI header;
 *    block count at [131], block map le16-ish at [129..130];
 *    B0 fixed IRAM addresses at [4+i*4..], AF block start/end
 *    (file offsets after the header) at [132+i*6..]. Each block
 *    ends with a big-endian CRC32 (MSB-first, poly 0x04C11DB7,
 *    init 0xFFFFFFFF, no final xor) over len-4 bytes
 *    (ili7807s_fw.c:65-80,500-538). AP-mode upload programs blocks
 *    AP(1)/DATA(2)/TUNING(3) only; MP(5)/GESTURE(4) are for test /
 *    gesture modes (ili7807s_fw.c:389-498,540-654). Default IRAM
 *    addresses AP=0, DATA=0x20610, TUNING=DATA+len unless a B0
 *    entry fixes them. Our blob (AB258_DS_ILI001, 139520 B):
 *    AP 81920 B -> 0x0, DATA 8192 B -> 0x20900 (B0),
 *    TUNING 512 B -> 0x20700 (B0); fw_info at AP_end-0x4F gives
 *    core 1.6.0.0, protocol 5.6.0, report-by-pixel + host-download.
 *  IRAM program (ili7807s_fw.c:300-387): 2048-byte chunks, raw
 *    [0x82, 0x25, addr_le24, data...], final chunk 0xFF-padded to
 *    4-byte alignment. Verify per block with the HW DMA CRC
 *    (ili7807s_fw.c:82-182) plus the trailing CRC word read back
 *    from IRAM. Then code reset (ICE write 0x40040 = 0xAE,
 *    ili7807s_ic.c:291-315), exit ICE, 50 ms settle
 *    (ili7807s_fw.c:928-1040). First IRQ after upload is ignored
 *    downstream (ili7807s_fw.c:398-399, ili7807s_qcom.c:2633-2637).
 *  Info queries (ili7807s_ic.c:632-936): write {0xF6, cmd}, write
 *    {cmd}, wait for INT pulse (600 ms, pulse_state=true
 *    ili7807s_qcom.c:3600), read reply whose [0] echoes cmd.
 *    Downstream skips these after upload (info_from_hex=ENABLE,
 *    ili7807s_qcom.c:3631); we run them as a non-fatal liveness
 *    check and log the answers.
 *  Report (ili7807s_qcom.c:1971-2117,2119-2251,1221-1272;
 *    ili7807s.h:261-263,309,324): panel-coords 4320x9648 makes
 *    position_high_resolution true (ili7807s_qcom.c:3849-3853), so
 *    demo packet is 72 bytes, id 0x5B, 10 points of 5 bytes at
 *    offset 4 (1 id byte + P5_X_DEMO_MODE_PACKET_INFO_LEN=3,
 *    ili7807s.h:262; ili_report_ap_mode reads x at
 *    buf[5*i+1+3], y at buf[5*i+3+3], major at buf[5*i+3+5],
 *    ili7807s_qcom.c:1235-1261): x=be16, y=be16, touch_major;
 *    0xFF.. = no contact. M5.17 used offset 3, shifting every
 *    coordinate by one byte -- garbage/rotated touch on device.
 *    No swap/invert downstream: common driver reports points.x/y
 *    straight to ABS_MT_POSITION_X/Y with abs max = panel-coords
 *    (touchpanel_common_driver.c:413-414,1569-1572,2089-2109);
 *    overlay ilitek@1 has no swap/invert properties. We only
 *    scale panel pixels -> display pixels.
 *    Last byte is a negated-sum checksum over the rest
 *    (ili7807s_qcom.c:731-741). Core >= 1.4.3.0 + report-by-pixel
 *    means coordinates are already panel pixels (trans_xy,
 *    ili7807s_ic.c:790-811); we scale 4320x9648 -> display size.
 *    The 43-byte id-0x5A low-resolution format is also decoded as
 *    a fallback (points of 4 bytes at offset 1, 12-bit coords).
 *  Suspend/resume: no-flash + lcd_trigger_load_tp_fw_support --
 *    display power-on triggers reset + full IRAM re-upload
 *    (touchpanel_common_driver.c:4109-4177, ili7807s_qcom.c:
 *    2547-2578); suspend sends func-ctrl sleep deep-in
 *    {0x01,0x02,0x03} (ili7807s_qcom.c:1841-1949, ili7807s_ic.c:
 *    22-55). Mirrored here with a drm_panel_follower.
 *
 * Identity (M5.27, official whole): tp_judge_ic_match
 * (msm-5.4 drivers/input/touchscreen/touch_custom/touch.c:
 * 59-71) registers a driver only if its name is a substring
 * of oplus_bsp_tp_custom.dsi_display0
 * ("...dsbj_ili7807s...:tp_nt36672c_tm" on this unit):
 * td4377 absent (never registers), ili7807s matches +
 * overlay ilitek@1 node, nt36672c matches but has no oscar
 * DT node. Power: probe power_control holds reset low;
 * display power_on = bias +-5.5V, regulators skipped,
 * panel reset, CS0 muxed qup02 (M5.29), TP_LOAD_FW
 * (reset pulse + ICE + upload). Follower mirrors that
 * after panel prepare, enabling L13 vcc_1v8 first.
 *
 * Firmware blob is proprietary and never committed: it is extracted
 * locally from the OnePlusOSS tp.dtsi by scripts/extract-touch-fw.py
 * (setup-and-build.sh does this automatically) and shipped in the
 * initramfs as ilitek/AB258_DS_ILI001.bin.
 */

#include <drm/drm_panel.h>
#include <linux/completion.h>
#include <linux/crc32.h>
#include <linux/debugfs.h>
#include <linux/delay.h>
#include <linux/firmware.h>
#include <linux/gpio/consumer.h>
#include <linux/input.h>
#include <linux/input/mt.h>
#include <linux/interrupt.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/regulator/consumer.h>
#include <linux/seq_file.h>
#include <linux/slab.h>
#include <linux/spi/spi.h>
#include <linux/unaligned.h>
#include <linux/workqueue.h>

#define ILI_MAX_TOUCHES		10
#define ILI_PANEL_X		4320	/* overlay touchpanel,panel-coords */
#define ILI_PANEL_Y		9648
#define ILI_DISPLAY_X		1080	/* overlay touchpanel,display-coords */
#define ILI_DISPLAY_Y		2412
#define ILI_TOUCH_MAJOR_MAX	255	/* official abs max; overlay
					 * touchmajor-limit <0 216> is a
					 * width/height margin, not max
					 * (common_driver.c:1567,2114) */
#define ILI_SPI_MAX_HZ		10000000 /* downstream effective speed */

#define ILI_FW_NAME		"ilitek/AB258_DS_ILI001.bin"
#define ILI_FW_SIZE		139520
#define ILI_FW_CRC32		0x4151335bU
#define ILI_FW_HEADER		256
#define ILI_FW_MAX_BLOCKS	16
#define ILI_UPLOAD_CHUNK	2048	/* SPI_UPGRADE_LEN */
#define ILI_BUF_SIZE		4096

#define ILI_SPI_WRITE		0x82
#define ILI_SPI_READ		0x83
#define ILI_SPI_ACK		0xA3

#define ILI_CMD_READ_CTRL	0xF6
#define ILI_CMD_GET_TP_INFO	0x20
#define ILI_CMD_GET_FW_VER	0x21
#define ILI_CMD_GET_PROTO_VER	0x22
#define ILI_CMD_GET_CORE_VER	0x24

#define ILI_REPORT_LEN		72	/* high-resolution demo packet */
#define ILI_REPORT_ID_HI	0x5B
#define ILI_REPORT_LEN_LO	43
#define ILI_REPORT_ID_LO	0x5A

#define ILI_REG_PID		0x4009C
#define ILI_REG_OTP		0x400A0
#define ILI_REG_ANA		0x400A4
#define ILI_REG_CODE_RESET	0x40040
#define ILI_REG_DUMMY		0x51024
#define ILI_CHIP_ID		0x7807

static bool log_reports;
module_param(log_reports, bool, 0644);
MODULE_PARM_DESC(log_reports, "Log every touch report packet");

struct ili_block {
	u32 file_start;		/* offset into post-header image */
	u32 file_end;
	u32 len;
	u32 iram_addr;
	bool present;
};

struct ili7807s {
	struct spi_device *spi;
	struct input_dev *input;
	struct gpio_desc *reset_gpio;	/* ACTIVE_LOW: 1 = asserted */
	struct gpio_desc *irq_gpio;
	struct regulator *vcc_1v8;	/* panel vddio L13A */
	struct dentry *debugfs;
	struct drm_panel_follower follower;
	struct mutex lock;		/* SPI + state, except cmd_wait */
	struct completion cmd_done;
	atomic_t cmd_wait;
	const struct firmware *fw;
	struct ili_block blocks[ILI_FW_MAX_BLOCKS + 1]; /* 1-based */
	u8 *tx;
	u8 *rx;
	u8 report[ILI_REPORT_LEN];
	bool ice;
	bool running;			/* FW uploaded, reports valid */
	bool ignore_first_irq;
	bool eng_flow;
	bool vcc_enabled;
	struct work_struct recovery_work;
	unsigned long last_recovery;
	u32 size_x, size_y;		/* display coords reported */
	u32 panel_x, panel_y;		/* coords the FW reports in */
	u64 irq_count, report_count, ack_err_count, csum_err_count;
	unsigned int upload_count;
};

/* ---- raw SPI framing -------------------------------------------------- */

/* One full-duplex transfer of len bytes from ts->tx into ts->rx. */
static int ili_xfer(struct ili7807s *ts, unsigned int len)
{
	struct spi_transfer xfer = {
		.tx_buf = ts->tx,
		.rx_buf = ts->rx,
		.len = len,
	};
	struct spi_message msg;

	if (len > ILI_BUF_SIZE)
		return -EINVAL;
	spi_message_init(&msg);
	spi_message_add_tail(&xfer, &msg);
	return spi_sync(ts->spi, &msg);
}

/* Write a command payload: [82 len_be16 payload] (+1 ms), or [82 payload] in ICE. */
static int ili_write(struct ili7807s *ts, const u8 *payload, unsigned int len)
{
	unsigned int i = 0;
	int ret;

	if (len + 3 > ILI_BUF_SIZE)
		return -EINVAL;
	ts->tx[i++] = ILI_SPI_WRITE;
	if (!ts->ice) {
		ts->tx[i++] = len >> 8;
		ts->tx[i++] = len & 0xff;
	}
	memcpy(ts->tx + i, payload, len);
	ret = ili_xfer(ts, i + len);
	if (!ret && !ts->ice)
		mdelay(1);
	return ret;
}

/*
 * Read len bytes: clock [83 0...]; non-ICE expects ACK 0xA3 at rx[1]
 * and payload at rx[3..], ICE payload at rx[1..] with no ACK.
 */
static int ili_read(struct ili7807s *ts, u8 *buf, unsigned int len)
{
	unsigned int hdr = ts->ice ? 1 : 3;
	int ret;

	if (len + hdr > ILI_BUF_SIZE)
		return -EINVAL;
	memset(ts->tx, 0, len + hdr);
	ts->tx[0] = ILI_SPI_READ;
	ret = ili_xfer(ts, len + hdr);
	if (ret)
		return ret;
	if (!ts->ice && ts->rx[1] != ILI_SPI_ACK) {
		ts->ack_err_count++;
		dev_warn_ratelimited(&ts->spi->dev,
				     "SPI ACK missing: rx=%*ph\n", 8, ts->rx);
		return -EIO;
	}
	memcpy(buf, ts->rx + hdr, len);
	return 0;
}

/* ---- ICE mode --------------------------------------------------------- */

static int ili_ice_ctrl(struct ili7807s *ts, bool enable)
{
	static const u8 open_cmd[4] = { 0x25, 0x62, 0x10, 0x18 };
	static const u8 close_cmd[4] = { 0x1B, 0x62, 0x10, 0x18 };
	int ret;

	if (enable == ts->ice)
		return 0;
	if (enable)
		ts->ice = true;	/* framing switches before the command */
	ret = ili_write(ts, enable ? open_cmd : close_cmd, 4);
	if (ret) {
		ts->ice = !enable;
		return ret;
	}
	if (!enable)
		ts->ice = false;
	return 0;
}

static int ili_ice_write(struct ili7807s *ts, u32 addr, u32 data, int len)
{
	u8 payload[8];
	int i;

	if (!ts->ice)
		return -EINVAL;
	payload[0] = 0x25;
	payload[1] = addr & 0xff;
	payload[2] = (addr >> 8) & 0xff;
	payload[3] = (addr >> 16) & 0xff;
	for (i = 0; i < len; i++)
		payload[4 + i] = data >> (8 * i);
	return ili_write(ts, payload, 4 + len);
}

static int ili_ice_read(struct ili7807s *ts, u32 addr, u32 *data, int len)
{
	u8 payload[4], buf[4] = { };
	int ret, i;

	if (!ts->ice || len > 4)
		return -EINVAL;
	payload[0] = 0x25;
	payload[1] = addr & 0xff;
	payload[2] = (addr >> 8) & 0xff;
	payload[3] = (addr >> 16) & 0xff;
	ret = ili_write(ts, payload, sizeof(payload));
	if (ret)
		return ret;
	ret = ili_read(ts, buf, len);
	if (ret)
		return ret;
	*data = 0;
	for (i = 0; i < len; i++)
		*data |= (u32)buf[i] << (8 * i);
	return 0;
}

/* Read len bytes of IRAM (ICE) in <=3 KiB pieces. */
static int ili_iram_read(struct ili7807s *ts, u32 addr, u8 *buf, u32 len)
{
	while (len) {
		u32 chunk = min(len, 3072U);
		u8 payload[4];
		int ret;

		payload[0] = 0x25;
		payload[1] = addr & 0xff;
		payload[2] = (addr >> 8) & 0xff;
		payload[3] = (addr >> 16) & 0xff;
		ret = ili_write(ts, payload, sizeof(payload));
		if (ret)
			return ret;
		ret = ili_read(ts, buf, chunk);
		if (ret)
			return ret;
		addr += chunk;
		buf += chunk;
		len -= chunk;
	}
	return 0;
}

/* ---- reset / chip id -------------------------------------------------- */

/* Physical 1 (1 ms) -> 0 (5 ms) -> 1 (10 ms); gpiod is ACTIVE_LOW. */
static void ili_hw_reset(struct ili7807s *ts)
{
	if (!ts->reset_gpio)
		return;
	gpiod_set_value_cansleep(ts->reset_gpio, 0);
	mdelay(1);
	gpiod_set_value_cansleep(ts->reset_gpio, 1);
	mdelay(5);
	gpiod_set_value_cansleep(ts->reset_gpio, 0);
	mdelay(10);
	ts->ice = false;
}

static int ili_check_chip(struct ili7807s *ts)
{
	struct device *dev = &ts->spi->dev;
	u32 pid = 0, otp = 0, ana = 0, dummy = 0;
	int i, ret;

	/* Dummy register write/read proves the ICE path end to end. */
	for (i = 0; i < 3; i++) {
		ret = ili_ice_write(ts, ILI_REG_DUMMY, 0xA55A5AA5, 4);
		if (!ret)
			ret = ili_ice_read(ts, ILI_REG_DUMMY, &dummy, 4);
		if (!ret && (dummy == 0xA55A5AA5 || dummy == (u32)-0xA55A5AA5))
			break;
		mdelay(30);
	}
	ts->eng_flow = dummy == (u32)-0xA55A5AA5;
	if (i >= 3) {
		/* Official ili_tddi_init only logs dummy failure and
		 * still runs fw upgrade (ili7807s_qcom.c:2325-2333,
		 * ili7807s_fw.c:992-1013 retries 3x). Do not abort. */
		dev_err(dev, "ICE dummy check failed (read %08x), uploading anyway (official)\n",
			dummy);
		return 0;
	}
	if (ts->eng_flow)
		dev_info(dev, "eng_flow dummy readback: official skips upload\n");
	ili_ice_read(ts, ILI_REG_PID, &pid, 4);
	ili_ice_read(ts, ILI_REG_OTP, &otp, 4);
	ili_ice_read(ts, ILI_REG_ANA, &ana, 4);
	dev_info(dev, "chip PID=%08x id=%04x type=%02x ver=%02x otp=%02x ana=%02x\n",
		 pid, pid >> 16, (pid >> 8) & 0xff, pid & 0xff,
		 otp & 0xff, ana & 0xff);
	if ((pid >> 16) != ILI_CHIP_ID)
		/* Official support-check always returns 0
		 * (ili7807s_ic.c:57-87); log, do not abort. */
		dev_err(dev, "unexpected chip id %04x (want %04x), uploading anyway (official)\n",
			pid >> 16, ILI_CHIP_ID);
	return 0;
}

/* ---- firmware container ----------------------------------------------- */

/* MSB-first CRC32, poly 0x04C11DB7, init ~0, no final xor (FW format). */
static u32 ili_fw_crc(const u8 *data, u32 len)
{
	u32 crc = 0xFFFFFFFF;
	u32 i;
	int j;

	for (i = 0; i < len; i++) {
		crc ^= (u32)data[i] << 24;
		for (j = 0; j < 8; j++)
			crc = (crc & 0x80000000) ?
				(crc << 1) ^ 0x04C11DB7 : crc << 1;
	}
	return crc;
}

static int ili_parse_fw(struct ili7807s *ts)
{
	struct device *dev = &ts->spi->dev;
	const u8 *fw = ts->fw->data;
	const u8 *img = fw + ILI_FW_HEADER;
	u32 img_size = ts->fw->size - ILI_FW_HEADER;
	u32 blk_map;
	unsigned int blk_num, i;
	u32 crc;

	crc = crc32_le(~0U, fw, ts->fw->size) ^ ~0U;
	if (ts->fw->size != ILI_FW_SIZE || crc != ILI_FW_CRC32) {
		dev_err(dev, "fw %s: %zu bytes crc32=%08x, want %d/%08x\n",
			ILI_FW_NAME, ts->fw->size, crc, ILI_FW_SIZE,
			ILI_FW_CRC32);
		return -EINVAL;
	}
	if (fw[22] == 0xff && fw[23] == 0xff && fw[24] == 0xff && fw[25] == 0xff) {
		dev_err(dev, "fw: old/invalid ILI container format\n");
		return -EINVAL;
	}
	blk_num = fw[131];
	blk_map = (fw[129] << 8) | fw[130];
	if (!blk_num || blk_num > ILI_FW_MAX_BLOCKS || !blk_map) {
		dev_err(dev, "fw: bad block num/map %u/%04x\n", blk_num, blk_map);
		return -EINVAL;
	}
	memset(ts->blocks, 0, sizeof(ts->blocks));
	for (i = 0; i < ILI_FW_MAX_BLOCKS; i++) {
		u32 b0_addr = (fw[4 + i * 4] << 16) | (fw[5 + i * 4] << 8) |
			      fw[6 + i * 4];
		unsigned int b0_num = fw[7 + i * 4];
		struct ili_block *b;

		if (b0_num && b0_num <= ILI_FW_MAX_BLOCKS && b0_addr)
			ts->blocks[b0_num].iram_addr = b0_addr;
		if (!((blk_map >> i) & 1))
			continue;
		b = &ts->blocks[i + 1];
		b->file_start = (fw[132 + i * 6] << 16) |
				(fw[133 + i * 6] << 8) | fw[134 + i * 6];
		b->file_end = (fw[135 + i * 6] << 16) |
			      (fw[136 + i * 6] << 8) | fw[137 + i * 6];
		if (b->file_end < b->file_start || b->file_end >= img_size) {
			dev_err(dev, "fw: block %u range %x-%x outside image %x\n",
				i + 1, b->file_start, b->file_end, img_size);
			return -EINVAL;
		}
		b->len = b->file_end - b->file_start + 1;
		b->present = true;
		if (b->len > 4) {
			u32 want = get_unaligned_be32(img + b->file_end - 3);
			u32 got = ili_fw_crc(img + b->file_start, b->len - 4);

			if (want != got) {
				dev_err(dev, "fw: block %u CRC %08x != file %08x\n",
					i + 1, got, want);
				return -EINVAL;
			}
		}
	}
	/* Defaults where no B0 entry fixed the IRAM address. */
	if (!ts->blocks[1].iram_addr)
		ts->blocks[1].iram_addr = 0;
	if (!ts->blocks[2].iram_addr)
		ts->blocks[2].iram_addr = 0x20610;
	if (!ts->blocks[3].iram_addr)
		ts->blocks[3].iram_addr = ts->blocks[2].iram_addr +
					  ts->blocks[2].len;
	for (i = 1; i <= 3; i++) {
		struct ili_block *b = &ts->blocks[i];

		if (!b->present || b->len <= 4) {
			dev_err(dev, "fw: AP block %u missing/short\n", i);
			return -EINVAL;
		}
		dev_info(dev, "fw block %u: file %x len %u -> IRAM %x\n",
			 i, b->file_start, b->len, b->iram_addr);
	}
	/* fw_info at AP_end-0x4F: report flags, fw/core/protocol versions. */
	if (ts->blocks[1].file_end >= 0x4F) {
		const u8 *info = img + ts->blocks[1].file_end - 0x4F;

		dev_info(dev,
			 "fw info: report-by-pixel=%d host-download=%d fw=%u.%u.%u.%u core=%u.%u.%u.%u proto=%u.%u.%u\n",
			 info[0] & 1, (info[0] >> 1) & 1,
			 info[48], info[49], info[50], info[51],
			 info[68], info[69], info[70], info[71],
			 info[72], info[73], info[74]);
	}
	return 0;
}

static int ili_load_fw(struct ili7807s *ts)
{
	int ret;

	if (ts->fw)
		return 0;
	ret = request_firmware(&ts->fw, ILI_FW_NAME, &ts->spi->dev);
	if (ret) {
		dev_err(&ts->spi->dev,
			"request_firmware %s failed (%d); build must extract it into initramfs lib/firmware\n",
			ILI_FW_NAME, ret);
		return ret;
	}
	ret = ili_parse_fw(ts);
	if (ret) {
		release_firmware(ts->fw);
		ts->fw = NULL;
	}
	return ret;
}

/* ---- IRAM upload ------------------------------------------------------ */

/* HW DMA CRC over an IRAM range; register sequence from downstream. */
static int ili_dma_crc(struct ili7807s *ts, u32 start, u32 len, u32 *out)
{
	static const struct { u32 addr, data; int len; } seq[] = {
		{ 0x072104, 0, 4 },		/* src addr (filled below) */
		{ 0x072108, 0x80000001, 4 },	/* src format */
		{ 0x072114, 0x0002725C, 4 },	/* dest addr */
		{ 0x072118, 0x80000000, 4 },	/* dest format */
		{ 0x07211C, 0, 4 },		/* block size (filled below) */
		{ 0x041016, 0x00, 1 },		/* crc off */
		{ 0x041017, 0x03, 1 },		/* dma crc select */
		{ 0x072100, 0x02000000, 4 },	/* dma stop */
		{ 0x041016, 0x01, 1 },		/* crc on */
		{ 0x048006, 0x2, 1 },		/* clear int */
		{ 0x072100, 0x01000000, 4 },	/* dma start */
	};
	unsigned int i;
	int count, ret;

	for (i = 0; i < ARRAY_SIZE(seq); i++) {
		u32 data = seq[i].data;

		if (seq[i].addr == 0x072104)
			data = start;
		else if (seq[i].addr == 0x07211C)
			data = len;
		ret = ili_ice_write(ts, seq[i].addr, data, seq[i].len);
		if (ret)
			return ret;
	}
	for (count = 50; count > 0; count--) {
		u32 busy = 0;

		mdelay(1);
		ret = ili_ice_read(ts, 0x048006, &busy, 1);
		if (ret)
			return ret;
		if (busy & 0x02)
			break;
	}
	if (!count)
		return -ETIMEDOUT;
	return ili_ice_read(ts, 0x04101C, out, 4);
}

static int ili_program_block(struct ili7807s *ts, const struct ili_block *b)
{
	const u8 *img = ts->fw->data + ILI_FW_HEADER + b->file_start;
	u32 done = 0, calc, dma = 0, tail;
	u8 tail_buf[4];
	int ret;

	while (done < b->len) {
		u32 chunk = min(b->len - done, (u32)ILI_UPLOAD_CHUNK);
		u32 addr = b->iram_addr + done;
		u32 padded = ALIGN(chunk, 4);

		ts->tx[0] = ILI_SPI_WRITE;
		ts->tx[1] = 0x25;
		ts->tx[2] = addr & 0xff;
		ts->tx[3] = (addr >> 8) & 0xff;
		ts->tx[4] = (addr >> 16) & 0xff;
		memcpy(ts->tx + 5, img + done, chunk);
		if (padded > chunk)
			memset(ts->tx + 5 + chunk, 0xff, padded - chunk);
		ret = ili_xfer(ts, 5 + padded);
		if (ret)
			return ret;
		done += chunk;
	}
	calc = ili_fw_crc(img, b->len - 4);
	ret = ili_dma_crc(ts, b->iram_addr, b->len - 4, &dma);
	if (ret) {
		dev_err(&ts->spi->dev, "DMA CRC read failed (%d)\n", ret);
		return ret;
	}
	ret = ili_iram_read(ts, b->iram_addr + b->len - 4, tail_buf, 4);
	if (ret)
		return ret;
	tail = get_unaligned_be32(tail_buf);
	dev_info(&ts->spi->dev, "IRAM %x len %u CRC calc=%08x dma=%08x tail=%08x %s\n",
		 b->iram_addr, b->len, calc, dma, tail,
		 (calc == dma && tail == dma) ? "OK" : "MISMATCH");
	if (calc != dma || tail != dma)
		return -EIO;
	return 0;
}

/*
 * Official operate_mode_switch on resume (common_driver.c:173-267,
 * ili7807s_qcom.c:2710-2830,2974-3000) with oscar defaults
 * limit_enable=1, gesture/usb/headset=0, smooth/sensitive chosen=0
 * (overlay smooth/sensitive arrays): edge_palm, charger plug,
 * ear_phone, smooth, sensitive. info_from_hex=ENABLE official:
 * no post-upload SPI info queries (ili7807s_ic.c:638-908 return
 * fw_info[] without SPI) -- M5.28 removed ours.
 */
static void ili_mode_switch(struct ili7807s *ts)
{
	static const u8 cmds[][4] = {
		{ 0x01, 0x12, 0x02 },		/* edge palm */
		{ 0x01, 0x11, 0x01 },		/* charger plug */
		{ 0x01, 0x17, 0x00 },		/* ear phone */
		{ 0x01, 0x0B, 0x02, 0xFF },	/* smooth */
		{ 0x01, 0x0B, 0x01, 0xFF },	/* sensitive */
	};
	static const u8 lens[] = { 3, 3, 3, 4, 4 };
	unsigned int i;

	for (i = 0; i < ARRAY_SIZE(cmds); i++) {
		int ret = ili_write(ts, cmds[i], lens[i]);

		if (ret)
			dev_warn(&ts->spi->dev,
				 "mode switch cmd %u failed (%d)\n", i, ret);
	}
}

/* One full bring-up attempt attempt. Caller holds ts->lock. */
static int ili_upload_once(struct ili7807s *ts)
{
	unsigned int i;
	int ret;

	ts->running = false;
	/* Official sets ignore_first_irq before reset/upload
	 * (ili7807s_qcom.c:2555, ili7807s_fw.c:398-399). */
	ts->ignore_first_irq = true;
	ili_hw_reset(ts);
	ret = ili_ice_ctrl(ts, true);
	if (ret)
		return ret;
	ret = ili_check_chip(ts);
	if (ret)
		goto out_ice;
	if (ts->eng_flow) {
		/* Official: skip upload, reset + 50 ms
		 * (ili7807s_fw.c:1014-1017). */
		ili_ice_ctrl(ts, false);
		ili_hw_reset(ts);
		msleep(50);
		ts->running = true;
		ts->upload_count++;
		dev_info(&ts->spi->dev, "eng_flow: FW already running, upload skipped (official)\n");
		return 0;
	}
	for (i = 1; i <= 3; i++) {	/* AP, DATA, TUNING */
		ret = ili_program_block(ts, &ts->blocks[i]);
		if (ret)
			goto out_ice;
	}
	/* Code reset starts the downloaded AP firmware. */
	ret = ili_ice_write(ts, ILI_REG_CODE_RESET, 0xAE, 1);
	if (ret)
		goto out_ice;
	ret = ili_ice_ctrl(ts, false);
	if (ret)
		return ret;
	msleep(50);
	ts->running = true;
	ts->upload_count++;
	dev_info(&ts->spi->dev, "touch FW uploaded and running (upload #%u, irq gpio raw=%d chipselect=%u)\n",
		 ts->upload_count,
		 ts->irq_gpio ? gpiod_get_raw_value_cansleep(ts->irq_gpio) : -1,
		 spi_get_chipselect(ts->spi, 0));
	ili_mode_switch(ts);
	return 0;
out_ice:
	ili_ice_ctrl(ts, false);
	return ret;
}

static int ili_upload(struct ili7807s *ts)
{
	int attempt, ret = -EIO;

	ret = ili_load_fw(ts);
	if (ret)
		return ret;
	for (attempt = 0; attempt < 3; attempt++) {
		ret = ili_upload_once(ts);
		if (!ret)
			return 0;
		dev_warn(&ts->spi->dev, "touch FW upload attempt %d failed (%d)\n",
			 attempt + 1, ret);
	}
	ts->running = false;
	return ret;
}

/*
 * Official SPI-ACK recovery: report ACK != 0xA3 -> DO_SPI_RECOVER
 * -> ili_spi_recovery() = full FW re-upload
 * (ili7807s_qcom.c:140-147,1800-1811,2185-2205). Rate-limited.
 */
static void ili_recovery_work(struct work_struct *work)
{
	struct ili7807s *ts = container_of(work, struct ili7807s,
					   recovery_work);
	int ret;

	if (time_before(jiffies, ts->last_recovery + 5 * HZ))
		return;
	ts->last_recovery = jiffies;
	mutex_lock(&ts->lock);
	if (ts->running) {
		dev_warn(&ts->spi->dev, "SPI ACK recovery: re-uploading touch FW (official)\n");
		ret = ili_upload(ts);
		if (ret)
			dev_err(&ts->spi->dev, "ACK recovery upload failed (%d)\n", ret);
	}
	mutex_unlock(&ts->lock);
}

static void ili_release_all(struct ili7807s *ts)
{
	int i;

	for (i = 0; i < ILI_MAX_TOUCHES; i++) {
		input_mt_slot(ts->input, i);
		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, false);
	}
	input_mt_report_pointer_emulation(ts->input, true);
	input_sync(ts->input);
}

/* ---- report decode ---------------------------------------------------- */

static u8 ili_checksum(const u8 *buf, unsigned int len)
{
	u32 sum = 0;
	unsigned int i;

	for (i = 0; i < len; i++)
		sum += buf[i];
	return (u8)(-sum & 0xff);
}

static int ili_report(struct ili7807s *ts, const u8 *buf)
{
	bool hi = buf[0] == ILI_REPORT_ID_HI;
	unsigned int len = hi ? ILI_REPORT_LEN : ILI_REPORT_LEN_LO;
	int i, contacts = 0;
	u32 first_x = 0, first_y = 0;

	if (buf[0] != ILI_REPORT_ID_HI && buf[0] != ILI_REPORT_ID_LO) {
		dev_warn_ratelimited(&ts->spi->dev, "unknown report id %02x: %*ph\n",
				     buf[0], 16, buf);
		return -EINVAL;
	}
	if (ili_checksum(buf, len - 1) != buf[len - 1]) {
		ts->csum_err_count++;
		dev_warn_ratelimited(&ts->spi->dev,
				     "report checksum error id=%02x want %02x got %02x: %*ph\n",
				     buf[0], ili_checksum(buf, len - 1),
				     buf[len - 1], 16, buf);
		return -EINVAL;
	}
	for (i = 0; i < ILI_MAX_TOUCHES; i++) {
		const u8 *p;
		u32 x, y;
		unsigned int major;
		bool down;

		if (hi) {
			/* id byte + 3 info bytes, then 5-byte points */
			p = buf + 4 + 5 * i;
			down = !(p[0] == 0xff && p[1] == 0xff &&
				 p[2] == 0xff && p[3] == 0xff);
			x = (p[0] << 8) | p[1];
			y = (p[2] << 8) | p[3];
			major = p[4];
		} else {
			p = buf + 1 + 4 * i;
			down = !(p[0] == 0xff && p[1] == 0xff && p[2] == 0xff);
			x = ((p[0] & 0xf0) << 4) | p[1];
			y = ((p[0] & 0x0f) << 8) | p[2];
			major = p[3];
			/* 12-bit coords over the panel range */
			x = x * ts->panel_x / 2048;
			y = y * ts->panel_y / 2048;
		}
		input_mt_slot(ts->input, i);
		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, down);
		if (!down)
			continue;
		contacts++;
		x = min(x * ts->size_x / ts->panel_x, ts->size_x - 1);
		y = min(y * ts->size_y / ts->panel_y, ts->size_y - 1);
		if (contacts == 1) {
			first_x = x;
			first_y = y;
		}
		major = min_t(unsigned int, major, ILI_TOUCH_MAJOR_MAX);
		input_report_abs(ts->input, ABS_MT_POSITION_X, x);
		input_report_abs(ts->input, ABS_MT_POSITION_Y, y);
		input_report_abs(ts->input, ABS_MT_TOUCH_MAJOR, major);
		input_report_abs(ts->input, ABS_MT_WIDTH_MAJOR, major);
		input_report_abs(ts->input, ABS_MT_PRESSURE, major);
	}
	input_mt_report_pointer_emulation(ts->input, true);
	input_sync(ts->input);
	ts->report_count++;
	if (log_reports || ts->report_count <= 20)
		dev_info(&ts->spi->dev,
			 "report #%llu id=%02x contacts=%d first=%u,%u: %*ph\n",
			 ts->report_count, buf[0], contacts, first_x, first_y,
			 24, buf);
	return 0;
}

static irqreturn_t ili_irq(int irq, void *data)
{
	struct ili7807s *ts = data;
	int ret;

	ts->irq_count++;
	if (atomic_read(&ts->cmd_wait)) {
		atomic_set(&ts->cmd_wait, 0);
		complete(&ts->cmd_done);
		return IRQ_HANDLED;
	}
	/*
	 * Never block the IRQ thread behind an upload/query holding
	 * the lock (ONESHOT would mask the cmd-response IRQ too).
	 */
	if (!mutex_trylock(&ts->lock))
		return IRQ_HANDLED;
	if (ts->ignore_first_irq && !ts->running) {
		/* Official throw-away consumes it even mid-upload
		 * (ili7807s_qcom.c:3002-3028). */
		ts->ignore_first_irq = false;
		goto out;
	}
	if (!ts->running) {
		dev_info_ratelimited(&ts->spi->dev,
				     "IRQ #%llu while FW not running, ignored\n",
				     ts->irq_count);
		goto out;
	}
	if (ts->ignore_first_irq) {
		ts->ignore_first_irq = false;
		dev_info(&ts->spi->dev, "ignoring first IRQ after FW upload\n");
		goto out;
	}
	ret = ili_read(ts, ts->report, ILI_REPORT_LEN);
	if (ret) {
		dev_warn_ratelimited(&ts->spi->dev, "report read failed (%d)\n", ret);
		if (ret == -EIO)
			schedule_work(&ts->recovery_work);
	}
	else
		ili_report(ts, ts->report);
out:
	mutex_unlock(&ts->lock);
	return IRQ_HANDLED;
}

/* ---- panel follower --------------------------------------------------- */

static int ili_panel_prepared(struct drm_panel_follower *follower)
{
	struct ili7807s *ts = container_of(follower, struct ili7807s, follower);
	int ret;

	mutex_lock(&ts->lock);
	if (ts->running) {
		mutex_unlock(&ts->lock);
		return 0;
	}
	if (ts->vcc_1v8 && !ts->vcc_enabled) {
		ret = regulator_enable(ts->vcc_1v8);
		if (!ret)
			ts->vcc_enabled = true;
		dev_info(&ts->spi->dev, "vcc_1v8 %d uV enabled=%d ret=%d\n",
			 regulator_get_voltage(ts->vcc_1v8),
			 regulator_is_enabled(ts->vcc_1v8), ret);
	}
	dev_info(&ts->spi->dev, "panel prepared: uploading touch FW\n");
	ret = ili_upload(ts);
	mutex_unlock(&ts->lock);
	if (ret)
		dev_err(&ts->spi->dev, "touch FW upload on panel prepare failed (%d)\n",
			ret);
	return 0;	/* never block panel bring-up on touch */
}

static int ili_panel_unpreparing(struct drm_panel_follower *follower)
{
	struct ili7807s *ts = container_of(follower, struct ili7807s, follower);
	static const u8 sleep_deep[3] = { 0x01, 0x02, 0x03 };

	mutex_lock(&ts->lock);
	if (ts->running) {
		ili_write(ts, sleep_deep, sizeof(sleep_deep));
		ili_release_all(ts);
	}
	ts->running = false;
	if (ts->reset_gpio)
		gpiod_set_value_cansleep(ts->reset_gpio, 1); /* assert */
	if (ts->vcc_1v8 && ts->vcc_enabled) {
		regulator_disable(ts->vcc_1v8);
		ts->vcc_enabled = false;
	}
	dev_info(&ts->spi->dev, "panel unpreparing: touch sleep + reset asserted\n");
	mutex_unlock(&ts->lock);
	return 0;
}

static const struct drm_panel_follower_funcs ili_follower_funcs = {
	.panel_prepared = ili_panel_prepared,
	.panel_unpreparing = ili_panel_unpreparing,
};

/*
 * LCD_CTL_TP_LOAD_FW equivalent: panel driver calls this inside
 * prepare, after bias + panel reset, before DCS init -- official
 * order (display power_on: bias, panel reset, TP_LOAD_FW,
 * then on-command; CS0 asserted by GENI, M5.29). Follower panel_prepared remains
 * as fallback. Weak stub in panel driver if touch not built.
 */
static struct ili7807s *ili_instance;

int ili7807s_touch_load_fw(void);
int ili7807s_touch_load_fw(void)
{
	if (!ili_instance)
		return -ENODEV;
	return ili_panel_prepared(&ili_instance->follower);
}
EXPORT_SYMBOL_GPL(ili7807s_touch_load_fw);

/* M5.32: panel prepare error unwind. Early hook may have uploaded
 * FW + enabled vcc_1v8 before DCS init failed; without this,
 * running/vcc_enabled stay set, next wake hook no-ops and wake
 * is unrecoverable until reboot. */
int ili7807s_touch_unload_fw(void);
int ili7807s_touch_unload_fw(void)
{
	if (!ili_instance)
		return -ENODEV;
	return ili_panel_unpreparing(&ili_instance->follower);
}
EXPORT_SYMBOL_GPL(ili7807s_touch_unload_fw);

/* ---- debugfs ---------------------------------------------------------- */

static int ili_status_show(struct seq_file *s, void *unused)
{
	struct ili7807s *ts = s->private;

	mutex_lock(&ts->lock);
	seq_printf(s,
		   "running=%d uploads=%u irq=%llu reports=%llu ack_err=%llu csum_err=%llu\n"
		   "irq_gpio_raw=%d chipselect=%u reset_logical=%d spi=%uHz mode=%u\n"
		   "last_report: %*ph\n",
		   ts->running, ts->upload_count, ts->irq_count,
		   ts->report_count, ts->ack_err_count, ts->csum_err_count,
		   ts->irq_gpio ? gpiod_get_raw_value_cansleep(ts->irq_gpio) : -1,
		   spi_get_chipselect(ts->spi, 0),
		   ts->reset_gpio ? gpiod_get_value_cansleep(ts->reset_gpio) : -1,
		   ts->spi->max_speed_hz, ts->spi->mode,
		   ILI_REPORT_LEN, ts->report);
	mutex_unlock(&ts->lock);
	return 0;
}
DEFINE_SHOW_ATTRIBUTE(ili_status);

static ssize_t ili_reload_write(struct file *f, const char __user *buf,
				size_t count, loff_t *ppos)
{
	struct ili7807s *ts = f->private_data;
	bool val;
	int ret;

	ret = kstrtobool_from_user(buf, count, &val);
	if (ret)
		return ret;
	if (!val)
		return count;
	mutex_lock(&ts->lock);
	ret = ili_upload(ts);
	mutex_unlock(&ts->lock);
	return ret ? ret : count;
}

static ssize_t ili_trigger_write(struct file *f, const char __user *buf,
				 size_t count, loff_t *ppos)
{
	struct ili7807s *ts = f->private_data;
	bool val;
	int ret;

	ret = kstrtobool_from_user(buf, count, &val);
	if (ret)
		return ret;
	if (!val)
		return count;
	mutex_lock(&ts->lock);
	ret = ili_read(ts, ts->report, ILI_REPORT_LEN);
	if (!ret)
		ret = ili_report(ts, ts->report);
	mutex_unlock(&ts->lock);
	return ret ? ret : count;
}

static const struct file_operations ili_reload_fops = {
	.owner = THIS_MODULE,
	.open = simple_open,
	.write = ili_reload_write,
	.llseek = noop_llseek,
};

static const struct file_operations ili_trigger_fops = {
	.owner = THIS_MODULE,
	.open = simple_open,
	.write = ili_trigger_write,
	.llseek = noop_llseek,
};

/* ---- probe ------------------------------------------------------------ */

static int ili_probe(struct spi_device *spi)
{
	struct device *dev = &spi->dev;
	struct ili7807s *ts;
	struct input_dev *input;
	u32 coords[2];
	int ret;

	ts = devm_kzalloc(dev, sizeof(*ts), GFP_KERNEL);
	if (!ts)
		return -ENOMEM;
	ts->spi = spi;
	mutex_init(&ts->lock);
	INIT_WORK(&ts->recovery_work, ili_recovery_work);
	init_completion(&ts->cmd_done);
	spi_set_drvdata(spi, ts);
	ts->tx = devm_kmalloc(dev, ILI_BUF_SIZE, GFP_KERNEL);
	ts->rx = devm_kmalloc(dev, ILI_BUF_SIZE, GFP_KERNEL);
	if (!ts->tx || !ts->rx)
		return -ENOMEM;

	ts->size_x = ILI_DISPLAY_X;
	ts->size_y = ILI_DISPLAY_Y;
	of_property_read_u32(dev->of_node, "touchscreen-size-x", &ts->size_x);
	of_property_read_u32(dev->of_node, "touchscreen-size-y", &ts->size_y);
	ts->panel_x = ILI_PANEL_X;
	ts->panel_y = ILI_PANEL_Y;
	if (!of_property_read_u32_array(dev->of_node,
					"touchpanel,panel-coords", coords, 2)) {
		ts->panel_x = coords[0];
		ts->panel_y = coords[1];
	}

	spi->mode = SPI_MODE_0;
	spi->bits_per_word = 8;
	/* Official ili7807s_qcom.c:2394-2395 forces chip_select=0
	 * despite DT reg=<1>: GENI CS0 asserts gpio57 (M5.29). */
	spi_set_chipselect(spi, 0, 0);
	if (spi->max_speed_hz > ILI_SPI_MAX_HZ)
		spi->max_speed_hz = ILI_SPI_MAX_HZ;
	ret = spi_setup(spi);
	if (ret)
		return dev_err_probe(dev, ret, "spi_setup failed\n");

	/* Asserted (physical low) until the first upload resets it. */
	ts->reset_gpio = devm_gpiod_get_optional(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(ts->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ts->reset_gpio), "reset gpio\n");
	/* Downstream common init_power_control: vcc_1v8
	 * 1.8V/200mA (get fails downstream, no prop; rail is
	 * panel vddio L13A, wired here so L13 stays on). */
	ts->vcc_1v8 = devm_regulator_get_optional(dev, "vcc_1v8");
	if (PTR_ERR(ts->vcc_1v8) == -ENODEV)
		ts->vcc_1v8 = NULL;
	if (IS_ERR(ts->vcc_1v8))
		return dev_err_probe(dev, PTR_ERR(ts->vcc_1v8), "vcc_1v8\n");
	if (ts->vcc_1v8) {
		regulator_set_voltage(ts->vcc_1v8, 1800000, 1800000);
		regulator_set_load(ts->vcc_1v8, 200000);
	}
	/* M5.29: cs-gpio prop never requested -- gpio57 is GENI
	 * CS0 in qup02 mux; requesting it as GPIO is strict
	 * pinmux -EINVAL and holding it high (M5.28) meant CS
	 * never asserted. */
	ts->irq_gpio = devm_gpiod_get_optional(dev, "irq", GPIOD_IN);
	if (IS_ERR(ts->irq_gpio))
		ts->irq_gpio = NULL;

	input = devm_input_allocate_device(dev);
	if (!input)
		return -ENOMEM;
	ts->input = input;
	input->name = "Ilitek ILI7807S Touchscreen";
	input->id.bustype = BUS_SPI;
	input_set_drvdata(input, ts);
	__set_bit(INPUT_PROP_DIRECT, input->propbit);
	input_set_abs_params(input, ABS_MT_POSITION_X, 0, ts->size_x - 1, 0, 0);
	input_set_abs_params(input, ABS_MT_POSITION_Y, 0, ts->size_y - 1, 0, 0);
	input_set_abs_params(input, ABS_MT_TOUCH_MAJOR, 0,
			     ILI_TOUCH_MAJOR_MAX, 0, 0);
	input_set_abs_params(input, ABS_MT_WIDTH_MAJOR, 0,
			     ILI_TOUCH_MAJOR_MAX, 0, 0);
	input_set_abs_params(input, ABS_MT_PRESSURE, 0,
			     ILI_TOUCH_MAJOR_MAX, 0, 0);
	ret = input_mt_init_slots(input, ILI_MAX_TOUCHES,
				  INPUT_MT_DIRECT | INPUT_MT_DROP_UNUSED);
	if (ret)
		return ret;
	ret = input_register_device(input);
	if (ret)
		return ret;

	if (spi->irq > 0) {
		ret = devm_request_threaded_irq(dev, spi->irq, NULL, ili_irq,
						IRQF_ONESHOT |
						IRQF_TRIGGER_FALLING,
						"ili7807s", ts);
		if (ret)
			return dev_err_probe(dev, ret, "request irq %d\n",
					     spi->irq);
		/* Official: no irq wake unless gesture enabled
		 * (common_driver.c:4007-4025); oscar gesture=0. */
	} else {
		dev_warn(dev, "no IRQ in DT; debugfs trigger_read only\n");
	}

	ts->debugfs = debugfs_create_dir("ili7807s", NULL);
	debugfs_create_file("status", 0444, ts->debugfs, ts, &ili_status_fops);
	debugfs_create_file("raw_report", 0444, ts->debugfs, ts,
			    &ili_status_fops);
	debugfs_create_file("trigger_read", 0200, ts->debugfs, ts,
			    &ili_trigger_fops);
	debugfs_create_file("reload_fw", 0200, ts->debugfs, ts,
			    &ili_reload_fops);
	debugfs_create_file("reset", 0200, ts->debugfs, ts, &ili_reload_fops);
	debugfs_create_bool("log_reports", 0644, ts->debugfs, &log_reports);

	/* Load+parse now so a missing blob fails loudly at probe. */
	mutex_lock(&ts->lock);
	ret = ili_load_fw(ts);
	mutex_unlock(&ts->lock);
	if (ret)
		dev_warn(dev, "touch FW not loaded yet (%d); will retry on panel prepare\n",
			 ret);

	ts->follower.funcs = &ili_follower_funcs;
	ret = devm_drm_panel_add_follower(dev, &ts->follower);
	if (ret == -EPROBE_DEFER)
		return ret;
	if (ret) {
		dev_warn(dev, "panel follower failed (%d); uploading now\n", ret);
		ili_panel_prepared(&ts->follower);
	}
	ili_instance = ts;
	dev_info(dev, "ILI7807S probe ok: display %ux%u panel %ux%u spi mode %u %u Hz irq %d running=%d\n",
		 ts->size_x, ts->size_y, ts->panel_x, ts->panel_y,
		 spi->mode, spi->max_speed_hz, spi->irq, ts->running);
	return 0;
}

static void ili_remove(struct spi_device *spi)
{
	struct ili7807s *ts = spi_get_drvdata(spi);

	cancel_work_sync(&ts->recovery_work);
	if (ili_instance == ts)
		ili_instance = NULL;
	mutex_lock(&ts->lock);
	ts->running = false;
	if (ts->reset_gpio)
		gpiod_set_value_cansleep(ts->reset_gpio, 1);
	mutex_unlock(&ts->lock);
	debugfs_remove_recursive(ts->debugfs);
	release_firmware(ts->fw);
}

static const struct of_device_id ili_of_match[] = {
	{ .compatible = "ilitek,ili7807s" },
	{ }
};
MODULE_DEVICE_TABLE(of, ili_of_match);

static const struct spi_device_id ili_id[] = {
	{ "ili7807s", 0 },
	{ }
};
MODULE_DEVICE_TABLE(spi, ili_id);

static struct spi_driver ili_driver = {
	.driver = {
		.name = "ilitek-ili7807s-spi",
		.of_match_table = ili_of_match,
	},
	.probe = ili_probe,
	.remove = ili_remove,
	.id_table = ili_id,
};
module_spi_driver(ili_driver);

MODULE_DESCRIPTION("Ilitek ILI7807S SPI touchscreen (no-flash, IRAM host download)");
MODULE_FIRMWARE(ILI_FW_NAME);
MODULE_LICENSE("GPL");
