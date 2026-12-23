# M5.14 glycin fix (boot only) + full GUI rootfs
Root cause phosh crash: Gtk glycin bwrap svg loader exit 1 on
image-missing.svg. GDK_PIXBUF_DISABLE_GLYCIN=1 does not exist and did
nothing (device still crashed). Correct fix, verified in rootfs
libglycin 4.0.5 strings: GLYCIN_DISABLE_SANDBOX=i-know-the-risks in
oscaro-phosh-debug, oscaro-phosh-session, phosh.service override
(Environment=), /etc/environment.d/oscaro-glycin.conf.
Init (root) writes all three on boot, so existing userdata is
patched without reflashing rootfs. Kernel unchanged
7.2.0-oscaro-m5.13 (initramfs-only change).
fastboot flash boot_a boot-oscaro-m5.14-7.2-oscaro-m5.13.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m5.14-7.2-oscaro-m5.13.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Test: photo GUI; ssh grep GLYCIN /usr/local/sbin/oscaro-phosh-*;
cat /var/log/oscaro-phosh.log
Rollback M5.13.

## Full GUI rootfs (M5.14-full)
Complete packages preinstalled: phosh, phoc, gnome-session,
gnome-settings-daemon, squeekboard, seatd, NetworkManager, sudo
(4755 root). apt mirror kali.download, APT::Sandbox::User root,
session scripts baked in, persistent journal, gdm3 masked,
no Wi-Fi/SSH credentials (host keys regenerate first boot).
Flash userdata (ERASES userdata):
fastboot flash userdata userdata-kali-m5.14-full.img
Then M5.14 boot above. Journal created on-device first boot
(no journal in image: fastboot sparse don't-care). After boot:
resize2fs /dev/disk/by-partlabel/userdata  (grow to partition)
oscaro-wifi "SSID" "PASSWORD"

## Native build modem/regulatory fix
setup-and-build.sh now builds rmtfs+tqftpserv static arm64 from
linux-msm sources (udev sysattr stub in patches/udev-stub) instead of
warn-and-skip, and fetches regulatory.db/.p7s from wireless-regdb
(linux-firmware URL 404s). Firmware downloads fail loud. Init also
copies modem/WLAN fw into rootfs /usr/lib/firmware so remoteproc
autostart under systemd finds modem.mdt.
Local: git pull && bash scripts/build-and-flash.sh
Quick test without rebuild (ssh): export GLYCIN_DISABLE_SANDBOX=i-know-the-risks
in phosh env / systemctl restart phosh after editing session script.
