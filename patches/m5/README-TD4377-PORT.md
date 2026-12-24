# TD4377 mainline port

## Source of truth

The port is based on the stock OnePlus Nord CE 2 Lite 5G source:

- Repository: [OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm6375](https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm6375)
- Branch: `oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g`
- Original driver directory: `vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/Synaptics/TD4377_noflash/`
- Core: `synaptics_tcm_core.c`
- ZeroFlash: `synaptics_tcm_zeroflash.c`
- Protocol definitions: `synaptics_tcm_core.h`

## Mainline implementation

`synaptics-td4377-spi.c` is the mainline-compatible implementation. The original Oplus files are not copied verbatim because their build and runtime dependencies include the Oplus `touchpanel_common`, Synaptics common/prevention frameworks, and platform-specific vendor headers. Those frameworks do not exist in this upstream Linux 7.2 tree.

The port keeps the hardware/protocol behaviour that is relevant to this device:

- SPI mode 3, 8-bit transfers, 9.6 MHz from the device tree.
- TouchComm message marker, status codes, padding, predictive reads and continued reads.
- Command framing, 1024-byte write chunking, continued writes, and unchunked ROMBOOT download.
- Original ZeroFlash image layout, area IDs, CRC32 validation, ROMBOOT application download, bootloader handoff, HDL status and app/display config downloads.
- Original touch report configuration and 10-slot multitouch input reporting.
- Original reset polarity and timing, level-low attention IRQ, and GPIO57 left to GENI hardware CS0 rather than requested as a GPIO.

The display coupling is replaced with the mainline DRM panel-follower callback. The Oplus factory character-device interface in `synaptics_tcm_device.c` is intentionally not ported: it exposes vendor diagnostics/raw access and is not required for normal touchscreen input or ZeroFlash operation. The mainline driver exposes read-only bring-up status through debugfs instead.

## Firmware

The proprietary `AB258_DS_TD01` image remains extracted locally by `scripts/extract-touch-fw.py` from the original OnePlus device-tree source during build. It is not committed to this repository. The driver requests `synaptics/AB258_DS_TD01.bin`.

## Validation status

This is a source-level port. It has not been compiled or tested on the handset by the maintainer of this branch. Treat the next build/flash as a hardware test and retain a known-good boot image for rollback.
