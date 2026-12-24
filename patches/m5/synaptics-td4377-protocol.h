/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
 * Synaptics TD4377 TouchComm protocol definitions.
 *
 * Protocol values and firmware-container identifiers are aligned with
 * OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm6375,
 * branch oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g:
 * vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/Synaptics/TD4377_noflash/
 *
 * This header contains only protocol constants and the small firmware-area
 * descriptor. The driver implementation uses mainline SPI, GPIO, regulator,
 * input, firmware-loader and DRM panel-follower APIs; it does not depend on
 * the Oplus touchpanel framework.
 */

#ifndef _SYNAPTICS_TD4377_PROTOCOL_H
#define _SYNAPTICS_TD4377_PROTOCOL_H

#include <linux/types.h>

#define TD_FW_NAME	"synaptics/AB258_DS_TD01.bin"
#define TD_MAX_TOUCHES	10
#define TD_PANEL_X	4320
#define TD_PANEL_Y	9648
#define TD_MIN_READ	9
#define TD_WR_CHUNK	1024

#define TCM_MARKER	0xa5
#define TCM_PADDING	0x5a

#define CMD_CONTINUE_WRITE		0x01
#define CMD_IDENTIFY			0x02
#define CMD_GET_BOOT_INFO		0x10
#define CMD_GET_APPLICATION_INFO	0x20
#define CMD_GET_TOUCH_REPORT_CONFIG	0x25
#define CMD_SET_TOUCH_REPORT_CONFIG	0x26
#define CMD_DOWNLOAD_CONFIG		0x30
#define CMD_ROMBOOT_RUN_BOOTLOADER	0x42
#define CMD_ROMBOOT_DOWNLOAD		0x45

#define STATUS_IDLE		0x00
#define STATUS_OK		0x01
#define STATUS_BUSY		0x02
#define STATUS_CONTINUED_READ	0x03
#define STATUS_ERROR		0x0f
#define STATUS_INVALID		0xff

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

#endif /* _SYNAPTICS_TD4377_PROTOCOL_H */
