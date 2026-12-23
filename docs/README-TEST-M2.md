# Oscar o NetHunter M2 test (slot _a only)
M1.4 proven: boot, USB gadget ping/telnet, simpledrm fb0.
M2 adds: UFS, SD, BQ27541 battery gauge, GPU/GMU nodes, dispcc,
touch/charger nodes (no drivers yet), consoleblank=0.

## Flash (exact M1.4-proven variant)
fastboot flash boot_a boot-oscaro-m2-7.2-oscaro-m2.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m2-7.2-oscaro-m2.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
NEVER flash stock/neutral dtbo to dtbo_a. Android stays on _b.
Rollback: fastboot --set-active=b && fastboot reboot

## Test (telnet 172.16.42.1)
uname -a
cat /proc/partitions          # UFS: expect sda.. + partitions; SD: mmcblk0 if card in
ls /sys/class/power_supply/   # expect bq27541 battery
cat /sys/class/power_supply/*/uevent
ls /dev/fb* /dev/dri/* /dev/input/*
ls /sys/bus/i2c/devices/ /sys/bus/spi/devices/
dmesg | grep -iE "ufshc|ufs|mmc|bq27|adreno|gpu|ilitek|simple"
Screen: console text should STAY (consoleblank=0). Photo it.
Init also prints "OSCARO M2 feature dump" at boot.

## Honest status
- UFS: node/supplies/irq from stock DTB; PHY uses sm6350 fallback
  cfg (stock yupik-v4 has no mainline cfg) - link UNPROVEN.
- SD: re-enabled, unproven. Battery gauge: driver exists, unproven.
- GPU: a619 catalog exists, firmware (a615_zap.mdt/a619_gmu.bin/
  a630_sqe.fw) NOT in initramfs - probe defer/fail expected.
- Display: simplefb/simpledrm only; no ILI7807S panel driver in
  mainline, DPU/DSI staged, dispcc on.
- Touch Ilitek ILI7807S SPI + chargers SY6974B/SC8547: no mainline
  drivers; nodes/buses only. Linux does NOT control charging in M2.
