# M5.10 phoc direct, no gnome-session (boot only, no Kali tar)
M5.9: full-width pink flash, phosh wrapper exits SUCCESS 5.5s, renderD128 present.
Root cause: gnome-session missing in rootfs; phosh-session execs
systemd-cat dbus-run-session phoc -E "gnome-session --session=phosh" -> shell
fails -> phoc exits clean, output hidden in journal.
GPU verified disabled in shipped DTB (gpu@5900000 + gmu@596a000 status=disabled,
vendor_boot DTB sha matches build DTB). renderD128 = msm DRM render node from
DPU-only device, not GPU. Wrapper now WLR_DRM_DEVICES=/dev/dri/card1 only.
Fix: dbus-run-session -- phoc -v -S -C phoc.ini -E /usr/libexec/phosh foreground,
HOME/XDG_RUNTIME_DIR set, exit rc logged, Restart=always.
Proper later: apt install gnome-session when Wi-Fi up.
fastboot flash boot_a boot-oscaro-m5.10-7.2-oscaro-m5.10.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m5.10-7.2-oscaro-m5.10.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Test: photo GUI; ssh cat /var/log/oscaro-phosh.log; systemctl status phosh
Rollback M5.9.
