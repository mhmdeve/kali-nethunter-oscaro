# M5.8 Phosh-reboot bisect (boot only, no Kali tar, userdata untouched)
Device M5.7: fix-gui -> phosh start reboots, batt16-20, no panic log,
zap missing gpu hw init fail, fbcon full-width OK, Kali graphical target.
Changes: gpu+gmu DTS disabled (no renderD128/zap probe; phoc pixman
KMS-only), init alive-loop killed before systemd (was writing tty0
every 5s fighting phoc VT), RuntimeWatchdogSec=0 (rule out watchdog
reboot), init patches rootfs phosh override -> debug wrapper logging
/var/log/oscaro-phosh.log (sync), WLR_DRM_NO_MODIFIERS, PHOC_DEBUG,
drm.debug=0x1e cmdline. No fix-gui run needed.
fastboot flash boot_a boot-oscaro-m5.8-7.2-oscaro-m5.8.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m5.8-7.2-oscaro-m5.8.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Test: photo GUI; ssh: ls /dev/dri (no renderD128 expected),
cat /var/log/oscaro-phosh.log, systemctl status phosh.
Rollback M5.7 boot/vendor_boot.
