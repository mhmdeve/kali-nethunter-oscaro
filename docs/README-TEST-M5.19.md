# M5.19 test — touch is NT36672C, Ilitek driver replaced

Device log 2026-12-24: cmdline `tp_nt36672c_tm`, Ilitek ICE dummy
read 0, IRQ22 periodic ~4.39 s, no reports. Fitted touch IC is
Novatek NT36672C (Tianma), not ILI7807S.

Changes (vol/DSC M5.18 kept):
- New `patches/m5/novatek-nt36672c-spi.c`: downstream-exact SPI
  framing, trim-id check, no-flash FW download (ILM/DLM partitions,
  HW CRC, boot-ready, reset-state, fw-info), panel-follower
  re-upload on wake, sleep+reset on unprepare, 10-point report
  decode (normal 12-bit + high-reso), WDT/ESD recovery reload.
- DTS: `novatek,nf_nt36672c` reg 0, 15 MHz, irq22/reset21/cs57.
- Build fetches stock `FW_NF_NT36672C_TIANMA.img`, strips oplus
  FwUp container, verifies, installs into initramfs. Automatic.
- Incremental tree: Kconfig/Makefile symbol renamed in place.

Build (incremental, no clean):
```bash
git pull
bash scripts/build-and-flash.sh
```

Test:
```bash
dmesg | grep -i "nt36672c\|chip id\|fw_ver\|touch FW"
cat /sys/kernel/debug/nt36672c/status
# touch / slide up to unlock, photo
cat /proc/interrupts | grep nt36672c
```
Power lock -> wake (touch re-upload), vol up/down, lockscreen
colors (DSC MULTIPLEX dropped in M5.18). If still pink:
`oscaro-color-bars` photo.

Unproven until device test: chip-id answer, FW CRC/reset-state,
report orientation, wake re-upload, colors.
