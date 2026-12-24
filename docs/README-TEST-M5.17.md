# M5.17 test — display PPS after display-on + complete touch driver

M5.16: video wake works, lockscreen still pink/magenta, flickering
color boxes in background, flat white text/spinner white.

Change 1 (panel driver): DSC PPS moved after display-on.
Vendor page 0x17 PPS + standard PPS 0x0a + compression selector 1 now
sent last in prepare, still LP, after init_post_pps (0x29). Rationale
in docs/COLOR-BARS.md / HARDWARE-MAP.md: oplus on-command carries no
PPS (downstream host sends it after panel enable, LP per
qcom,bl-dsc-cmd-state); M5.15/M5.16 PPS sat before post-PPS regs,
GRAM arbiter reset and display-on and was apparently not latched.

Build/flash (PC, incremental, standard names):
```bash
git pull
bash scripts/build-and-flash.sh   # out/boot.img + out/vendor_boot.img
```

Test on phone, photo + logs:
1. Lockscreen colors + background flicker boxes — gone?
2. Power lock/wake (prepare reruns PPS-after-display-on each wake).
3. If still pink/flicker: ssh `oscaro-color-bars`, photo bands;
   next single variable is dropping DSC MULTIPLEX soft-slice bit
   (patches/oscaro-m5.14-kernel.patch dpu_encoder.c), not more PPS.

Change 2 (touch, complete replacement driver): downstream
oplus_touchscreen_v2/ilitek/ilitek7807s protocol ported clean-room —
SPI framing/ACK, ICE, chip-ID 0x7807 check, IRAM firmware upload
(AP/DATA/TUNING blocks, DMA CRC verify), code-reset start, IRQ
report decode (72B id 0x5B, 10 slots), panel-follower re-upload on
wake. Reset polarity corrected (physical active-low; M5.16 held IC
in reset = IRQ 0). Touch firmware is automatic: build fetches
oscar-21707-tp.dtsi once to src/firmware-cache/, extracts +
CRC-verifies, installs into initramfs, fails loud if missing.
No manual extract-touch-fw.py step.

Touch test (ssh):
```bash
dmesg | grep -i ili7807
cat /sys/kernel/debug/ili7807s/status
cat /proc/interrupts | grep ili7807s   # touch screen, repeat
evtest  # if installed
```
Photo lockscreen (colors + slide-up unlock with touch).
