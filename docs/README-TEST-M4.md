# Oscar o NetHunter M4 — Kali rootfs on SD + display keepalive

Hamza: display black, wants see something, boot NetHunter. SD erase
authorized ("erase"). Userdata/super/UFS Android NEVER touched.

## Display trace (OnePlusOSS original kernel only)
- Panel DSI video-mode+DSC, qcom,ulps-enabled +
  qcom,suspend-ulps-enabled: display-devicetree
  dsi-panel-oplus21707-dsbj-ili7807s-fhd_plus-144fps-video.dtsi:32-33
- oplus,dfps-idle-off :305; backlight DCS bl_ctrl_dcs 13-4095
  :307-313 (no WLED -> empty /sys/class/backlight, backlight stays
  on while picture dies)
- mdss_dsi0 refgen-supply=<&refgen>: qcom/display/holi-sde.dtsi
  &mdss_dsi0; mdss_mdp sde-vdd=<&mdss_core_gdsc>,
  qcom,sde-has-idle-pc holi-sde.dtsi:107-110; mdss_mdp GCC clocks
  holi-sde.dtsi:95-98 (already claimed by simplefb since M3)
- Mainline has no mdss/dsi consumer -> refgen unused -> device
  dmesg "refgen: disabling" ~45s -> DSI PHY scanout dies, black
  screen, backlight on (M1.4-M3.3)
- M4 fix: &refgen regulator-always-on in DTS + rootfs
  oscaro-display service (unblank, VT blank off, status banner
  tty2 every 10s) + logind idle ignore. UNPROVEN on device.

## Kali rootfs
Official kali-nethunter-rootfs-minimal-arm64 2025.4 (SHA256
51a3faee... verified vs official SHA256SUMS), customized:
systemd /sbin/init, ssh root@172.16.42.1 (USB only, default
credentials - change them), iw 6.17 + aircrack-ng 1.7 +
wpasupplicant/wireless-tools added from Kali pool .debs
(qemu-verified run), ath10k/qca linux-firmware, rmtfs/tqftpserv,
oscaro-net (USB+modem adopt/redo), oscaro-display, getty tty1
autologin root, watchdog RuntimeWatchdogSec=30.
No Phosh: DRM_MSM off, no ILI7807S panel/touch driver yet, phoc
would have no input - fbcon Kali banner+login is M4 visible
milestone. GUI after DPU/panel/touch (M5).

## Write SD (ERASES CARD, removable check kept)
  sudo bash write-kali-sd-rootfs.sh --check /dev/sdX
  sudo bash write-kali-sd-rootfs.sh /dev/sdX kali-oscaro-m4-rootfs.tar.gz
Script refuses non-removable/system devices, asks type ERASE.
Never point it at phone UFS/userdata.

## Flash M4 (slot _a only, CHARGE FIRST batt was 4%)
fastboot flash boot_a boot-oscaro-m4-7.2-oscaro-m4.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m4-7.2-oscaro-m4.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Insert SD before reboot. Init: USB+modem first, then switch_root
to SD Kali. No SD / oscaro.nosdroot -> initramfs telnet shell.

## Test
1. Screen: Kali banner stays >2min? (photo)
2. ssh root@172.16.42.1; uname -a; ls /sys/class/net
3. iw dev wlan0 scan | grep SSID
4. systemctl status oscaro-display oscaro-net ssh
Rollback: fastboot --set-active=b && fastboot reboot (Android)
Unproven: display persistence, switch_root, ssh, scan, GUI.
No stock blobs in zip/repo.
