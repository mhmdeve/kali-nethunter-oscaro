# Oscar o NetHunter M2.1 test
M2 result: boots, SD mmcblk0 + bq27541 battery work, screen WHITE, UFS -EIO.
M2.1: GPU/GMU/dispcc nodes disabled + DRM_MSM off (white-screen bisect,
restore M1.4 simplefb + consoleblank=0); UFS PHY sc7280 v4 cfg (yupik is
qmp-v4, sm6350 was v3), exact stock vcc/vccq2 voltage+current, opp table.
Flash slot _a only:
fastboot flash boot_a boot-oscaro-m2.1-7.2-oscaro-m2.1.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m2.1-7.2-oscaro-m2.1.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Check: console text stays? ping/telnet 172.16.42.1, cat /proc/partitions
(UFS sda?), ls /sys/class/power_supply, capture dmesg.
Rollback: fastboot --set-active=b && fastboot reboot
Unproven: UFS link, white-screen cause isolation.
