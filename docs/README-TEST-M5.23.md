# M5.23 test — TD4377 fw parse CRC fix

M5.22 device: `fw parse -74 size 153759`, running=0 irq=0.
-74 = -EBADMSG, only returned by area CRC check in td_parse_fw.

Root cause: downstream synaptics_tcm_zeroflash
zeroflash_parse_fw_image checks
`checksum == crc32(~0, content, length) ^ ~0`.
M5.22 omitted the final `^ ~0`. Kernel crc32() does not invert
at either end (include/linux/crc32.h), so every area failed.
Extractor (zlib.crc32, which inverts both ends) verified the
same blob fine — layout/magic/areas were never wrong.

Fix: `(crc32(~0, d + 36, len) ^ ~0) != crc`.
Also id_string is space-padded to 16 bytes (verified on blob:
`APP_CONFIG      `), so strcmp would then miss APP_CONFIG/
DISPLAY and fail -EINVAL. Downstream uses
strncmp(id_string, ID, strlen(ID)) — parser now does exact that.
Verified against extracted blob: all 5 areas zlib CRC == stored,
old kernel form != stored for every area.

Build (incremental, no clean):
  git pull
  bash scripts/build-and-flash.sh
Test:
  dmesg | grep -i "td4377\|identify"
  cat /sys/kernel/debug/td4377/status
  cat /proc/interrupts | grep td4377
Photo lockscreen; slide-up unlock; power wake; volume.
Expect fw app/cfg/disp sizes logged, first msg code 10,
upload ok, reports>0 on touch. If still pink: oscaro-color-bars.
