// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Novatek NT36672C no-flash SPI touchscreen -- oscaro
 * (OnePlus Nord CE 2 Lite, CPH2409)
 *
 * Hamza unit identity (2026-12-24 device log): kernel cmdline
 * "oplus_bsp_tp_custom.dsi_display0=qcom,mdss_dsi_oplus21707_dsbj_
 * ili7807s_fhd_plus_144fps_video:tp_nt36672c_tm" -- the fitted touch
 * IC is a Novatek NT36672C (Tianma), NOT the Ilitek ILI7807S the
 * 21707 overlay also describes. The Ilitek driver never got an ICE
 * answer (dummy read 0x00000000) and IRQ22 pulsed periodically
 * (~4.39 s) with no reports: wrong IC. This driver replaces it.
 *
 * Protocol ported clean-room from OnePlusOSS
 * android_kernel_modules_and_devicetree_oneplus_sm6375 branch
 * oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g:
 *   vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/Novatek/
 *     NT36672C_noflash/nvt_drivers_nt36672c_noflash.{c,h}
 *     novatek_common.{c,h}
 *   .../oplus_touchscreen_v2/util_interface/touch_interfaces.c
 *     (CTP_SPI_READ/WRITE framing)
 *   .../oplus_touchscreen_v2/touchpanel_common_driver.c
 *     (firmware_in_dts / fw_name handling)
 * DT reference for the same IC (colombo overlay-common, tp_type=7 TM):
 *   compatible "novatek,nf_nt36672c", reg 0, spi-max-frequency
 *   15000000, irq gpio22, reset gpio21. Oscar o wiring is the same
 *   qupv3_se2 SPI, irq 22 / reset 21 / cs 57 (21707 overlay-common).
 *
 * No-flash: the IC has no firmware storage. On every panel power-on
 * the host downloads FW_NF_NT36672C_TIANMA into SRAM (ILM/DLM +
 * info partitions from the bin header), enables HW CRC, sets boot
 * ready and waits for reset-complete. Mirrored here with a
 * drm_panel_follower (downstream lcd_trigger_load_tp_fw_support).
 *
 * Firmware blob: stock odm/firmware/tp/21708/FW_NF_NT36672C_TIANMA.img
 * is an oplus "FwUp" container (0x50 header, inner size at +0x0c,
 * 0x80 signature tail); request_firmware_select() downstream strips
 * it. scripts/extract-touch-fw.py does the same strip at build time
 * and verifies size/bin-checksum; the blob is never committed.
 */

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

#define NVT_MAX_TOUCHES		10
#define NVT_DISPLAY_X		1080
#define NVT_DISPLAY_Y		2412
#define NVT_SPI_MAX_HZ		15000000 /* colombo novatek@0 DT */

#define NVT_FW_NAME		"novatek/FW_NF_NT36672C_TIANMA.bin"
#define NVT_FW_SIZE		139264	/* 0x22000 inner, FwUp stripped */
#define NVT_FW_BUF_SIZE		(148 * 1024)

#define NVT_POINT_DATA_LEN	78
#define NVT_POINT_CSUM_LEN	65
#define NVT_EVENTBUF_HIGH_RESO	0xF1
#define NVT_SPI_XFER_LEN	512	/* util SPI_TANSFER_LEN, Write_Partition chunk */

#define NVT_SWRST_ADDR		0x03F0FE
#define NVT_ENG_RST_ADDR	0x7FFF80
#define NVT_CHIP_ID_PAGE	0x1F600
#define NVT_CHIP_ID_OFFSET	0x4E

#define NVT_EVENT_BUF_ADDR	0x22D00
#define NVT_BOOT_RDY_ADDR	0x3F10D
#define NVT_ILM_LENGTH_ADDR	0x3F118
#define NVT_DLM_LENGTH_ADDR	0x3F130
#define NVT_ILM_DES_ADDR	0x3F128
#define NVT_DLM_DES_ADDR	0x3F12C
#define NVT_G_ILM_CSUM_ADDR	0x3F100
#define NVT_G_DLM_CSUM_ADDR	0x3F104
#define NVT_R_ILM_CSUM_ADDR	0x3F120
#define NVT_R_DLM_CSUM_ADDR	0x3F124
#define NVT_BLD_CRC_EN_ADDR	0x3F30E
#define NVT_BLD_CRC_FLAG_ADDR	0x3F133

#define NVT_EVT_HOST_CMD	0x50
#define NVT_EVT_RESET_COMPLETE	0x60
#define NVT_EVT_FWINFO		0x78

#define NVT_CMD_ENTER_SLEEP	0x11
#define NVT_CMD_BLACK_GESTURE	0x13

#define NVT_RST_INIT		0xA0
#define NVT_RST_MAX		0xAF

static bool log_reports;
module_param(log_reports, bool, 0644);
MODULE_PARM_DESC(log_reports, "log raw touch reports");

struct nvt_partition {
	char name[12];
	u32 bin_addr;
	u32 sram_addr;
	u32 size;
	u32 crc;
};

struct nt36672c {
	struct spi_device *spi;
	struct input_dev *input;
	struct gpio_desc *reset_gpio;
	struct regulator *vcc_1v8;	/* panel vddio L13A, shared */
	struct gpio_desc *irq_gpio;
	struct drm_panel_follower follower;
	struct dentry *debugfs;
	struct mutex lock;	/* serialises upload vs IRQ report reads */
	struct work_struct reload_work;
	const struct firmware *fw;
	u8 *xfer;		/* NVT_SPI_XFER_LEN + 2 scratch */
	u8 point_data[NVT_POINT_DATA_LEN + 2];
	bool running;
	bool high_reso;
	u8 fw_ver;
	u8 fw_sub_ver;
	u16 fw_pid;
	unsigned int uploads;
	unsigned int irqs;
	unsigned int reports;
	unsigned int csum_errs;
	unsigned int recovery_cnt;
};

/* ---- SPI framing: util_interface CTP_SPI_READ/WRITE exact ----
 * Write: first byte |= 0x80, single transfer.
 * Read:  first byte &= 0x7F, transfer len+1 bytes (1 dummy),
 *        payload lands at rx[2..], copied to buf[1..len-1].
 */
static int nvt_spi_write(struct nt36672c *ts, u8 *buf, unsigned int len)
{
	buf[0] |= 0x80;
	return spi_write(ts->spi, buf, len);
}

static int nvt_spi_read(struct nt36672c *ts, u8 *buf, unsigned int len)
{
	struct spi_transfer t = { };
	struct spi_message m;
	u8 *tx, *rx;
	int ret;

	if (len < 2)
		return -EINVAL;
	tx = kzalloc(len + 1, GFP_KERNEL);
	rx = kzalloc(len + 1, GFP_KERNEL);
	if (!tx || !rx) {
		kfree(tx);
		kfree(rx);
		return -ENOMEM;
	}
	memset(tx, 0xFF, len + 1);
	memcpy(tx, buf, len);
	tx[0] &= 0x7F;
	t.tx_buf = tx;
	t.rx_buf = rx;
	t.len = len + 1;
	spi_message_init(&m);
	spi_message_add_tail(&t, &m);
	ret = spi_sync(ts->spi, &m);
	if (!ret)
		memcpy(buf + 1, rx + 2, len - 1);
	kfree(tx);
	kfree(rx);
	return ret;
}

static int nvt_set_page(struct nt36672c *ts, u32 addr)
{
	u8 buf[3] = { 0xFF, (addr >> 15) & 0xFF, (addr >> 7) & 0xFF };

	return nvt_spi_write(ts, buf, sizeof(buf));
}

static int nvt_write_addr(struct nt36672c *ts, u32 addr, u8 data)
{
	u8 buf[2] = { addr & 0x7F, data };
	int ret = nvt_set_page(ts, addr);

	if (ret)
		return ret;
	return nvt_spi_write(ts, buf, sizeof(buf));
}

static void nvt_bootloader_reset(struct nt36672c *ts)
{
	nvt_write_addr(ts, NVT_SWRST_ADDR, 0x69);
	mdelay(5); /* tBRST2FR */
}

static void nvt_eng_reset(struct nt36672c *ts)
{
	nvt_write_addr(ts, NVT_ENG_RST_ADDR, 0x5A);
	mdelay(1);
}

/* Trim-id check: bootloader reset, page 0x1F600, read 6 id bytes at
 * offset 0x4E; NT36672C id {0x0C,*,*,0x72,0x66,0x03} mask
 * {1,0,0,1,1,1}. Downstream falls back to the default memory map
 * and continues on mismatch; we log loud and do the same so one
 * boot tells us exactly what answered.
 */
static int nvt_check_chip(struct nt36672c *ts)
{
	static const u8 id[6] = { 0x0C, 0xFF, 0xFF, 0x72, 0x66, 0x03 };
	static const u8 mask[6] = { 1, 0, 0, 1, 1, 1 };
	u8 buf[7] = { NVT_CHIP_ID_OFFSET };
	int retry, i, ret = -ENODEV;

	for (retry = 5; retry > 0; retry--) {
		nvt_bootloader_reset(ts);
		nvt_set_page(ts, NVT_CHIP_ID_PAGE);
		memset(buf, 0, sizeof(buf));
		buf[0] = NVT_CHIP_ID_OFFSET;
		if (nvt_spi_read(ts, buf, sizeof(buf)))
			continue;
		dev_info(&ts->spi->dev,
			 "chip id %02x %02x %02x %02x %02x %02x reset_raw=%d irq_raw=%d\n",
			 buf[1], buf[2], buf[3], buf[4], buf[5], buf[6],
			 gpiod_get_raw_value_cansleep(ts->reset_gpio),
			 ts->irq_gpio ?
				gpiod_get_raw_value_cansleep(ts->irq_gpio) : -1);
		for (i = 0; i < 6; i++) {
			if (mask[i] && buf[i + 1] != id[i])
				break;
		}
		if (i == 6) {
			dev_info(&ts->spi->dev, "NT36672C identified\n");
			return 0;
		}
		usleep_range(10000, 11000);
	}
	dev_warn(&ts->spi->dev,
		 "chip id mismatch, continuing with default map (downstream behaviour)\n");
	return ret;
}

static int nvt_check_reset_state(struct nt36672c *ts, u8 want)
{
	int retry_max = (want == NVT_RST_INIT) ? 10 : 100;
	int retry;
	u8 buf[6];

	for (retry = 0; retry <= retry_max; retry++) {
		usleep_range(10000, 11000);
		memset(buf, 0, sizeof(buf));
		buf[0] = NVT_EVT_RESET_COMPLETE;
		if (!nvt_spi_read(ts, buf, sizeof(buf)) &&
		    buf[1] >= want && buf[1] <= NVT_RST_MAX)
			return 0;
	}
	dev_err(&ts->spi->dev, "reset state timeout, last %02x %02x %02x %02x %02x\n",
		buf[1], buf[2], buf[3], buf[4], buf[5]);
	return -ETIMEDOUT;
}

static int nvt_cmd_store(struct nt36672c *ts, u8 cmd)
{
	u8 buf[3];
	int i;

	nvt_set_page(ts, NVT_EVENT_BUF_ADDR);
	for (i = 0; i < 5; i++) {
		buf[0] = NVT_EVT_HOST_CMD;
		buf[1] = cmd;
		buf[2] = 0;
		nvt_spi_write(ts, buf, 2);
		msleep(20);
		buf[0] = NVT_EVT_HOST_CMD;
		buf[1] = 0xFF;
		if (!nvt_spi_read(ts, buf, 2) && buf[1] == 0)
			return 0;
	}
	dev_warn(&ts->spi->dev, "cmd 0x%02x failed, status %02x\n", cmd, buf[1]);
	return -EIO;
}

static int nvt_get_fw_info(struct nt36672c *ts)
{
	u8 buf[39] = { };
	int retry;

	for (retry = 0; retry < 3; retry++) {
		nvt_set_page(ts, NVT_EVENT_BUF_ADDR | NVT_EVT_FWINFO);
		memset(buf, 0, sizeof(buf));
		buf[0] = NVT_EVT_FWINFO;
		if (nvt_spi_read(ts, buf, sizeof(buf)))
			continue;
		if ((buf[1] + buf[2]) == 0xFF)
			break;
		dev_warn(&ts->spi->dev, "fw info broken %02x %02x\n",
			 buf[1], buf[2]);
	}
	if (retry == 3)
		return -EIO;
	ts->fw_ver = buf[1];
	ts->high_reso = buf[13] == NVT_EVENTBUF_HIGH_RESO;
	ts->fw_sub_ver = buf[14];
	ts->fw_pid = (buf[36] << 8) | buf[35];
	dev_info(&ts->spi->dev,
		 "fw_ver=0x%02x fw_type=0x%02x eventbuf_prot=0x%02x PID=0x%04x\n",
		 ts->fw_ver, ts->fw_sub_ver, buf[13], ts->fw_pid);
	return 0;
}

/* ---- firmware container ---- */

static u32 nvt_bin_checksum(const u8 *data, size_t len)
{
	u32 sum = 0;
	size_t i;

	for (i = 0; i < len + 1; i++)
		sum += data[i];
	sum += len;
	return ~sum + 1;
}

static int nvt_parse_fw(struct nt36672c *ts, struct nvt_partition **out,
			unsigned int *count)
{
	const u8 *fw = ts->fw->data;
	size_t fwsize = ts->fw->size;
	struct nvt_partition *map;
	unsigned int info_num = 0, ovly_num = 0, partition, list;
	u32 pos, tmp_end;
	size_t need = 0;
	int i;

	/* need-write size: "NVT"/"MOD" end flag at a 4K sector end */
	for (i = fwsize / 4096; i > 0; i--) {
		if (!memcmp(fw + i * 4096 - 3, "NVT", 3) ||
		    !memcmp(fw + i * 4096 - 3, "MOD", 3)) {
			need = i * 4096;
			break;
		}
	}
	if (!need) {
		dev_err(&ts->spi->dev, "fw end flag NVT/MOD not found\n");
		return -EINVAL;
	}
	if (fw[need - 4096] + fw[need - 4095] != 0xFF) {
		dev_err(&ts->spi->dev, "fw ver+bar != 0xFF (%02x %02x)\n",
			fw[need - 4096], fw[need - 4095]);
		return -EINVAL;
	}
	if (nvt_bin_checksum(fw, fwsize - 5) !=
	    get_unaligned_le32(fw + fwsize - 4)) {
		dev_err(&ts->spi->dev, "fw bin checksum mismatch\n");
		return -EINVAL;
	}

	tmp_end = get_unaligned_le32(fw);
	for (pos = 0x30; pos < tmp_end; pos += 0x10)
		info_num++;
	if (fw[0x28] & 0x10)
		ovly_num = fw[0x28] & 0x0F;
	partition = 2 + ovly_num + info_num;
	map = kcalloc(partition, sizeof(*map), GFP_KERNEL);
	if (!map)
		return -ENOMEM;

	for (list = 0; list < partition; list++) {
		if (list < 2) { /* ILM / DLM */
			map[list].bin_addr = get_unaligned_le32(fw + list * 12);
			map[list].sram_addr = get_unaligned_le32(fw + 4 + list * 12);
			map[list].size = get_unaligned_le32(fw + 8 + list * 12);
			map[list].crc = get_unaligned_le32(fw + 0x18 + list * 4);
			snprintf(map[list].name, sizeof(map[list].name),
				 "%s", list ? "DLM" : "ILM");
		} else if (list < 2 + info_num) {
			pos = 0x30 + 0x10 * (list - 2);
			map[list].sram_addr = get_unaligned_le32(fw + pos);
			map[list].size = get_unaligned_le32(fw + pos + 4);
			map[list].bin_addr = get_unaligned_le32(fw + pos + 8);
			map[list].crc = get_unaligned_le32(fw + pos + 12);
			snprintf(map[list].name, sizeof(map[list].name),
				 "Info-%u", list - 2);
		} else {
			pos = map[1].bin_addr + 0x10 * (list - 2 - info_num);
			if (pos + 16 > fwsize)
				goto err;
			map[list].sram_addr = get_unaligned_le32(fw + pos);
			map[list].size = get_unaligned_le32(fw + pos + 4);
			map[list].bin_addr = get_unaligned_le32(fw + pos + 8);
			map[list].crc = get_unaligned_le32(fw + pos + 12);
			snprintf(map[list].name, sizeof(map[list].name),
				 "Overlay-%u", list - 2 - info_num);
		}
		if (map[list].bin_addr + map[list].size > fwsize) {
			dev_err(&ts->spi->dev,
				"partition %s range past bin end\n",
				map[list].name);
			goto err;
		}
		dev_info(&ts->spi->dev, "fw partition %s SRAM 0x%x size 0x%x BIN 0x%x\n",
			 map[list].name, map[list].sram_addr,
			 map[list].size, map[list].bin_addr);
	}
	*out = map;
	*count = partition;
	return 0;
err:
	kfree(map);
	return -EINVAL;
}

static int nvt_write_partitions(struct nt36672c *ts,
				struct nvt_partition *map,
				unsigned int count)
{
	unsigned int list;

	for (list = 0; list < count; list++) {
		u32 sram = map[list].sram_addr;
		u32 bin = map[list].bin_addr;
		u32 size = map[list].size;
		int ret;

		if (!size)
			continue;
		size += 1; /* downstream Write_Partition quirk */
		while (size) {
			u16 len = min_t(u32, size, NVT_SPI_XFER_LEN);

			nvt_set_page(ts, sram);
			ts->xfer[0] = sram & 0x7F;
			memcpy(ts->xfer + 1, ts->fw->data + bin, len);
			ret = nvt_spi_write(ts, ts->xfer, len + 1);
			if (ret)
				return ret;
			sram += NVT_SPI_XFER_LEN;
			bin += NVT_SPI_XFER_LEN;
			size -= min_t(u32, size, NVT_SPI_XFER_LEN);
		}
	}
	return 0;
}

static void nvt_set_crc_bank(struct nt36672c *ts, u32 des_addr, u32 sram,
			     u32 len_addr, u32 size, u32 g_csum_addr, u32 crc)
{
	/* downstream writes length/golden without re-setting the page:
	 * DES/LENGTH/GOLDEN live in the same 0x3F1xx page window.
	 */
	nvt_set_page(ts, des_addr);
	ts->xfer[0] = des_addr & 0x7F;
	ts->xfer[1] = sram & 0xFF;
	ts->xfer[2] = (sram >> 8) & 0xFF;
	ts->xfer[3] = (sram >> 16) & 0xFF;
	nvt_spi_write(ts, ts->xfer, 4);

	ts->xfer[0] = len_addr & 0x7F;
	ts->xfer[1] = size & 0xFF;
	ts->xfer[2] = (size >> 8) & 0xFF;
	ts->xfer[3] = (size >> 16) & 0x01;
	nvt_spi_write(ts, ts->xfer, 4); /* support_hw_crc=2: 3 data bytes */

	ts->xfer[0] = g_csum_addr & 0x7F;
	put_unaligned_le32(crc, ts->xfer + 1);
	nvt_spi_write(ts, ts->xfer, 5);
}

static void nvt_bld_crc_enable(struct nt36672c *ts)
{
	u8 buf[2];

	nvt_set_page(ts, NVT_BLD_CRC_EN_ADDR);
	buf[0] = NVT_BLD_CRC_EN_ADDR & 0x7F;
	buf[1] = 0xFF;
	nvt_spi_read(ts, buf, sizeof(buf));
	buf[0] = NVT_BLD_CRC_EN_ADDR & 0x7F;
	buf[1] |= 0x80;
	nvt_spi_write(ts, buf, sizeof(buf));
}

static void nvt_fw_crc_enable(struct nt36672c *ts)
{
	u8 buf[2];

	nvt_set_page(ts, NVT_EVENT_BUF_ADDR);
	buf[0] = NVT_EVT_RESET_COMPLETE & 0x7F;
	buf[1] = 0x00;
	nvt_spi_write(ts, buf, sizeof(buf));
	buf[0] = NVT_EVT_HOST_CMD & 0x7F;
	buf[1] = 0xAE; /* enable fw crc */
	nvt_spi_write(ts, buf, sizeof(buf));
}

static void nvt_read_bld_crc(struct nt36672c *ts, struct nvt_partition *map)
{
	u8 buf[5];

	nvt_set_page(ts, NVT_BLD_CRC_FLAG_ADDR);
	buf[0] = NVT_BLD_CRC_FLAG_ADDR & 0x7F;
	buf[1] = 0;
	nvt_spi_read(ts, buf, 2);
	dev_info(&ts->spi->dev, "crc flag %02x (done=%d ilm=%d dlm=%d)\n",
		 buf[1], (buf[1] >> 2) & 1, buf[1] & 1, (buf[1] >> 1) & 1);
	nvt_set_page(ts, NVT_R_ILM_CSUM_ADDR);
	buf[0] = NVT_R_ILM_CSUM_ADDR & 0x7F;
	memset(buf + 1, 0, 4);
	nvt_spi_read(ts, buf, sizeof(buf));
	dev_info(&ts->spi->dev, "ilm crc bin %08x result %08x\n",
		 map[0].crc, get_unaligned_le32(buf + 1));
	nvt_set_page(ts, NVT_R_DLM_CSUM_ADDR);
	buf[0] = NVT_R_DLM_CSUM_ADDR & 0x7F;
	memset(buf + 1, 0, 4);
	nvt_spi_read(ts, buf, sizeof(buf));
	dev_info(&ts->spi->dev, "dlm crc bin %08x result %08x\n",
		 map[1].crc, get_unaligned_le32(buf + 1));
}

static int nvt_upload_once(struct nt36672c *ts)
{
	struct nvt_partition *map = NULL;
	unsigned int count = 0;
	int ret;

	if (!ts->fw) {
		ret = request_firmware(&ts->fw, NVT_FW_NAME, &ts->spi->dev);
		if (ret) {
			dev_err(&ts->spi->dev,
				"request_firmware %s failed (%d); build must strip FwUp into initramfs lib/firmware\n",
				NVT_FW_NAME, ret);
			return ret;
		}
		dev_info(&ts->spi->dev, "fw %s %zu bytes\n",
			 NVT_FW_NAME, ts->fw->size);
	}
	ret = nvt_parse_fw(ts, &map, &count);
	if (ret)
		return ret;

	nvt_bootloader_reset(ts);
	ret = nvt_write_partitions(ts, map, count);
	if (ret)
		goto out;
	nvt_set_crc_bank(ts, NVT_ILM_DES_ADDR, map[0].sram_addr,
			 NVT_ILM_LENGTH_ADDR, map[0].size,
			 NVT_G_ILM_CSUM_ADDR, map[0].crc);
	nvt_set_crc_bank(ts, NVT_DLM_DES_ADDR, map[1].sram_addr,
			 NVT_DLM_LENGTH_ADDR, map[1].size,
			 NVT_G_DLM_CSUM_ADDR, map[1].crc);
	nvt_bld_crc_enable(ts);
	nvt_fw_crc_enable(ts);
	nvt_write_addr(ts, NVT_BOOT_RDY_ADDR, 1);
	mdelay(5);
	ret = nvt_check_reset_state(ts, NVT_RST_INIT);
	if (ret) {
		nvt_read_bld_crc(ts, map);
		goto out;
	}
	/* downstream drains one point packet around fw-info */
	nvt_spi_read(ts, ts->point_data, NVT_POINT_DATA_LEN + 1);
	ret = nvt_get_fw_info(ts);
	nvt_spi_read(ts, ts->point_data, NVT_POINT_DATA_LEN + 1);
out:
	kfree(map);
	return ret;
}

static int nvt_upload(struct nt36672c *ts)
{
	int retry, ret = -EIO;

	for (retry = 0; retry < 3; retry++) {
		ret = nvt_upload_once(ts);
		if (!ret) {
			ts->running = true;
			ts->uploads++;
			ts->recovery_cnt = 0;
			dev_info(&ts->spi->dev, "touch FW running\n");
			return 0;
		}
		dev_warn(&ts->spi->dev, "touch FW upload attempt %d failed (%d)\n",
			 retry + 1, ret);
	}
	ts->running = false;
	return ret;
}

/* ---- input ---- */

static void nvt_release_all(struct nt36672c *ts)
{
	int i;

	for (i = 0; i < NVT_MAX_TOUCHES; i++) {
		input_mt_slot(ts->input, i);
		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, false);
	}
	input_mt_sync_frame(ts->input);
	input_sync(ts->input);
}

static bool nvt_point_checksum(struct nt36672c *ts)
{
	u8 *buf = ts->point_data;
	u8 csum = 0;
	int i;

	for (i = 0; i < NVT_POINT_CSUM_LEN - 1; i++)
		csum += buf[i + 1];
	csum = ~csum + 1;
	if (csum != buf[NVT_POINT_CSUM_LEN]) {
		ts->csum_errs++;
		if (log_reports)
			dev_info(&ts->spi->dev,
				 "point checksum %02x != %02x\n",
				 buf[NVT_POINT_CSUM_LEN], csum);
		return false;
	}
	return true;
}

static void nvt_report(struct nt36672c *ts)
{
	u8 *buf = ts->point_data;
	bool active[NVT_MAX_TOUCHES] = { };
	int i;

	for (i = 0; i < NVT_MAX_TOUCHES; i++) {
		unsigned int pos = 1 + 6 * i;
		u8 state = buf[pos] & 0x07;
		int id = (buf[pos] >> 3) - 1;
		u32 x, y, w, p;

		if (id < 0 || id >= NVT_MAX_TOUCHES)
			continue;
		if (state != 0x01 && state != 0x02)
			continue;
		if (ts->high_reso) {
			/* panel coords 4320x9648, scale to display */
			x = (((buf[pos + 1] << 8) | buf[pos + 2]) *
			     NVT_DISPLAY_X) / 4320;
			y = (((buf[pos + 3] << 8) | buf[pos + 4]) *
			     NVT_DISPLAY_Y) / 9648;
			w = buf[pos + 5] ? : 1;
			p = w;
		} else {
			x = (buf[pos + 1] << 4) | (buf[pos + 3] >> 4);
			y = (buf[pos + 2] << 4) | (buf[pos + 3] & 0x0F);
			w = buf[pos + 4] ? : 1;
			p = buf[pos + 5];
			if (i < 2)
				p += buf[i + 63] << 8;
			p = min_t(u32, p, 1000) ? : 1;
		}
		active[id] = true;
		input_mt_slot(ts->input, id);
		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, true);
		input_report_abs(ts->input, ABS_MT_POSITION_X,
				 min_t(u32, x, NVT_DISPLAY_X - 1));
		input_report_abs(ts->input, ABS_MT_POSITION_Y,
				 min_t(u32, y, NVT_DISPLAY_Y - 1));
		input_report_abs(ts->input, ABS_MT_TOUCH_MAJOR, w);
		input_report_abs(ts->input, ABS_MT_PRESSURE, p);
	}
	for (i = 0; i < NVT_MAX_TOUCHES; i++) {
		if (!active[i]) {
			input_mt_slot(ts->input, i);
			input_mt_report_slot_state(ts->input,
						   MT_TOOL_FINGER, false);
		}
	}
	input_mt_sync_frame(ts->input);
	input_sync(ts->input);
	ts->reports++;
}

static void nvt_reload_work(struct work_struct *work)
{
	struct nt36672c *ts = container_of(work, struct nt36672c, reload_work);

	mutex_lock(&ts->lock);
	dev_warn(&ts->spi->dev, "fw recovery: reloading touch FW\n");
	nvt_upload(ts);
	mutex_unlock(&ts->lock);
}

static irqreturn_t nvt_irq(int irq, void *data)
{
	struct nt36672c *ts = data;
	int i, ret;
	bool pattern;

	mutex_lock(&ts->lock);
	ts->irqs++;
	if (!ts->running) {
		if (ts->irqs < 5 || !(ts->irqs % 20))
			dev_info(&ts->spi->dev,
				 "IRQ #%u while FW not running, ignored\n",
				 ts->irqs);
		goto out;
	}
	memset(ts->point_data, 0, sizeof(ts->point_data));
	ret = nvt_spi_read(ts, ts->point_data, NVT_POINT_DATA_LEN + 1);
	if (ret)
		goto out;
	if (log_reports)
		dev_info(&ts->spi->dev, "report %*ph\n", 16,
			 ts->point_data + 1);

	/* WDT recovery pattern 0xFD/0xFE, ESD pattern 0x77 */
	pattern = true;
	for (i = 1; i < 7; i++) {
		if (ts->point_data[i] != 0xFD && ts->point_data[i] != 0xFE)
			pattern = false;
	}
	if (pattern) {
		if (++ts->recovery_cnt > 3) {
			ts->recovery_cnt = 0;
			schedule_work(&ts->reload_work);
		}
		goto out;
	}
	ts->recovery_cnt = 0;
	pattern = true;
	for (i = 1; i < 7; i++) {
		if (ts->point_data[i] != 0x77)
			pattern = false;
	}
	if (pattern)
		goto out;
	if (!nvt_point_checksum(ts))
		goto out;
	nvt_report(ts);
out:
	mutex_unlock(&ts->lock);
	return IRQ_HANDLED;
}

/* ---- panel follower ---- */

static int nvt_panel_prepared(struct drm_panel_follower *follower)
{
	struct nt36672c *ts = container_of(follower, struct nt36672c,
					   follower);
	int ret;

	mutex_lock(&ts->lock);
	dev_info(&ts->spi->dev, "panel prepared: uploading touch FW\n");
	/* M5.21: downstream tp_powercontrol_vddi(on) before reset
	 * release. Panel prepare already enabled L13A; this second
	 * consumer keeps it on across panel/touch ordering. */
	if (ts->vcc_1v8 && regulator_enable(ts->vcc_1v8))
		dev_warn(&ts->spi->dev, "vcc_1v8 enable failed\n");
	else if (ts->vcc_1v8)
		dev_info(&ts->spi->dev, "vcc_1v8 %d uV enabled=%d\n",
			 regulator_get_voltage(ts->vcc_1v8),
			 regulator_is_enabled(ts->vcc_1v8));
	/* reset physical active-low: assert, then release */
	gpiod_set_value_cansleep(ts->reset_gpio, 1);
	usleep_range(10000, 11000);
	gpiod_set_value_cansleep(ts->reset_gpio, 0);
	/* M5.20: downstream nvt power-on waits ~50ms after reset
	 * release before SPI; 10ms read chip-id 0x00. */
	msleep(50);
	nvt_eng_reset(ts);
	nvt_check_chip(ts);
	ret = nvt_upload(ts);
	if (ret)
		dev_err(&ts->spi->dev, "touch FW upload on panel prepare failed (%d)\n",
			ret);
	mutex_unlock(&ts->lock);
	return 0; /* never block the display on touch */
}

static int nvt_panel_unpreparing(struct drm_panel_follower *follower)
{
	struct nt36672c *ts = container_of(follower, struct nt36672c,
					   follower);

	mutex_lock(&ts->lock);
	if (ts->running)
		nvt_cmd_store(ts, NVT_CMD_ENTER_SLEEP);
	ts->running = false;
	gpiod_set_value_cansleep(ts->reset_gpio, 1);
	if (ts->vcc_1v8)
		regulator_disable(ts->vcc_1v8);
	nvt_release_all(ts);
	mutex_unlock(&ts->lock);
	return 0;
}

static const struct drm_panel_follower_funcs nvt_follower_funcs = {
	.panel_prepared = nvt_panel_prepared,
	.panel_unpreparing = nvt_panel_unpreparing,
};

/* ---- debugfs ---- */

static int nvt_status_show(struct seq_file *s, void *unused)
{
	struct nt36672c *ts = s->private;

	seq_printf(s, "running=%d uploads=%u irq=%u reports=%u csum_err=%u\n",
		   ts->running, ts->uploads, ts->irqs, ts->reports,
		   ts->csum_errs);
	seq_printf(s, "fw_ver=0x%02x fw_type=0x%02x pid=0x%04x high_reso=%d\n",
		   ts->fw_ver, ts->fw_sub_ver, ts->fw_pid, ts->high_reso);
	seq_printf(s, "irq_gpio_raw=%d reset_logical=%d spi=%uHz mode=%u\n",
		   ts->irq_gpio ? gpiod_get_raw_value_cansleep(ts->irq_gpio) : -1,
		   gpiod_get_value_cansleep(ts->reset_gpio),
		   ts->spi->max_speed_hz, ts->spi->mode);
	seq_printf(s, "last_report: %*ph\n", NVT_POINT_DATA_LEN,
		   ts->point_data + 1);
	return 0;
}
DEFINE_SHOW_ATTRIBUTE(nvt_status);

static ssize_t nvt_reload_write(struct file *f, const char __user *buf,
				size_t count, loff_t *ppos)
{
	struct nt36672c *ts = file_inode(f)->i_private;

	schedule_work(&ts->reload_work);
	return count;
}

static const struct file_operations nvt_reload_fops = {
	.owner = THIS_MODULE,
	.write = nvt_reload_write,
	.llseek = noop_llseek,
};

static ssize_t nvt_trigger_write(struct file *f, const char __user *buf,
				 size_t count, loff_t *ppos)
{
	struct nt36672c *ts = file_inode(f)->i_private;

	nvt_irq(0, ts);
	return count;
}

static const struct file_operations nvt_trigger_fops = {
	.owner = THIS_MODULE,
	.write = nvt_trigger_write,
	.llseek = noop_llseek,
};

/* ---- probe ---- */

static int nvt_probe(struct spi_device *spi)
{
	struct device *dev = &spi->dev;
	struct nt36672c *ts;
	int ret;

	ts = devm_kzalloc(dev, sizeof(*ts), GFP_KERNEL);
	if (!ts)
		return -ENOMEM;
	ts->spi = spi;
	mutex_init(&ts->lock);
	INIT_WORK(&ts->reload_work, nvt_reload_work);
	ts->xfer = devm_kmalloc(dev, NVT_SPI_XFER_LEN + 2, GFP_KERNEL);
	if (!ts->xfer)
		return -ENOMEM;

	spi->mode = SPI_MODE_0;
	spi->bits_per_word = 8;
	if (!spi->max_speed_hz)
		spi->max_speed_hz = NVT_SPI_MAX_HZ;
	ret = spi_setup(spi);
	if (ret)
		return ret;

	ts->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(ts->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ts->reset_gpio),
				     "reset gpio\n");
	ts->vcc_1v8 = devm_regulator_get_optional(dev, "vcc_1v8");
	if (PTR_ERR(ts->vcc_1v8) == -ENODEV)
		ts->vcc_1v8 = NULL;
	if (IS_ERR(ts->vcc_1v8))
		return dev_err_probe(dev, PTR_ERR(ts->vcc_1v8),
				     "vcc_1v8 supply\n");
	if (ts->vcc_1v8) {
		regulator_set_voltage(ts->vcc_1v8, 1800000, 1800000);
		regulator_set_load(ts->vcc_1v8, 200000);
	}
	ts->irq_gpio = devm_gpiod_get_optional(dev, "irq", GPIOD_IN);
	if (IS_ERR(ts->irq_gpio))
		ts->irq_gpio = NULL;

	ts->input = devm_input_allocate_device(dev);
	if (!ts->input)
		return -ENOMEM;
	ts->input->name = "Novatek NT36672C Touchscreen";
	ts->input->phys = "spi/nt36672c";
	ts->input->id.bustype = BUS_SPI;
	input_set_abs_params(ts->input, ABS_MT_POSITION_X, 0,
			     NVT_DISPLAY_X - 1, 0, 0);
	input_set_abs_params(ts->input, ABS_MT_POSITION_Y, 0,
			     NVT_DISPLAY_Y - 1, 0, 0);
	input_set_abs_params(ts->input, ABS_MT_TOUCH_MAJOR, 0, 255, 0, 0);
	input_set_abs_params(ts->input, ABS_MT_PRESSURE, 0, 1000, 0, 0);
	input_mt_init_slots(ts->input, NVT_MAX_TOUCHES,
			    INPUT_MT_DIRECT | INPUT_MT_DROP_UNUSED);
	ret = input_register_device(ts->input);
	if (ret)
		return ret;

	spi_set_drvdata(spi, ts);
	ret = devm_request_threaded_irq(dev, spi->irq, NULL, nvt_irq,
					IRQF_TRIGGER_FALLING | IRQF_ONESHOT,
					"nt36672c", ts);
	if (ret)
		return dev_err_probe(dev, ret, "irq\n");
	enable_irq_wake(spi->irq);

	ts->follower.funcs = &nvt_follower_funcs;
	ret = devm_drm_panel_add_follower(dev, &ts->follower);
	if (ret == -EPROBE_DEFER)
		return ret;
	if (ret) {
		dev_warn(dev, "panel follower failed (%d); uploading now\n",
			 ret);
		nvt_panel_prepared(&ts->follower);
	}

	ts->debugfs = debugfs_create_dir("nt36672c", NULL);
	debugfs_create_file("status", 0444, ts->debugfs, ts, &nvt_status_fops);
	debugfs_create_file("reload_fw", 0200, ts->debugfs, ts,
			    &nvt_reload_fops);
	debugfs_create_file("trigger_read", 0200, ts->debugfs, ts,
			    &nvt_trigger_fops);

	dev_info(dev, "NT36672C probe ok: %dx%d spi mode %u %u Hz irq %d\n",
		 NVT_DISPLAY_X, NVT_DISPLAY_Y, spi->mode,
		 spi->max_speed_hz, spi->irq);
	return 0;
}

static void nvt_remove(struct spi_device *spi)
{
	struct nt36672c *ts = spi_get_drvdata(spi);

	debugfs_remove_recursive(ts->debugfs);
	cancel_work_sync(&ts->reload_work);
	if (ts->fw)
		release_firmware(ts->fw);
}

static const struct of_device_id nvt_of_match[] = {
	{ .compatible = "novatek,nf_nt36672c" },
	{ }
};
MODULE_DEVICE_TABLE(of, nvt_of_match);

static const struct spi_device_id nvt_spi_id[] = {
	{ "nf_nt36672c", 0 },
	{ }
};
MODULE_DEVICE_TABLE(spi, nvt_spi_id);

static struct spi_driver nvt_driver = {
	.driver = {
		.name = "novatek-nt36672c",
		.of_match_table = nvt_of_match,
	},
	.probe = nvt_probe,
	.remove = nvt_remove,
	.id_table = nvt_spi_id,
};
module_spi_driver(nvt_driver);

MODULE_DESCRIPTION("Novatek NT36672C no-flash SPI touchscreen (oscaro)");
MODULE_LICENSE("GPL");
