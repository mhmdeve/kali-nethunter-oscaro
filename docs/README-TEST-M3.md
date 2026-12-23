# Oscar o NetHunter M3 test
M2.1 proven: UFS Samsung 125GB sda-sdf, SD mmcblk0, bq27541, screen
text back but then blank/dark (backlight on, tty0 echo invisible,
consoleblank=0 confirmed) = scanout/clock gating after splash.
M3 changes:
- Display: cmdline clk_ignore_unused pd_ignore_unused fbcon=map:0
  consoleblank=0; init unblanks fb0, max backlight if node exists,
  disables runtime-PM autosuspend, redraws "OSCARO M3 alive" banner
  to /dev/tty0 every 15s. GPU/GMU/dispcc stay OFF (M2.1 path).
- Wi-Fi WCN3990 ath10k_snoc built-in, supplies exact downstream/pdx225.
- Bluetooth WCN3990 hci_qca on uart1 (4a84000, gpio61-64), supplies
  exact downstream. Firmware NOT in zip - see FIRMWARE-M3.md.
  Without firmware probe fails firmware-load, boot continues (expected).
- Kali rootfs on SD first (userdata untouched): init switch_roots to
  mmcblk0p1 only if ext4 + /etc/oscaro-rootfs marker + /sbin/init.
  Write card on PC: sudo bash write-kali-sd-rootfs.sh /dev/sdX <rootfs>
  (safety: removable-only, ERASE confirm). Bypass: oscaro.nosdroot.
- Rootfs config: overlay/fuse/exfat, BT, ath10k, netfilter/bridge/veth,
  checkpoint-restore for systemd/Kali tools.

Flash slot _a only (charge first, battery was 12%):
fastboot flash boot_a boot-oscaro-m3-7.2-oscaro-m3.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m3-7.2-oscaro-m3.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot

Check:
1. Screen: banner stays / reappears every 15s? photo at 1min + 5min.
2. ping/telnet 172.16.42.1; uname -a (7.2.0-oscaro-m3)
3. cat /proc/partitions; ls /sys/class/net /sys/class/bluetooth
4. dmesg | grep -iE 'ath10k|hci|firmware|simpledrm|fbcon'
5. With SD rootfs: switch_root to Kali, usb0 172.16.42.1, login.
Rollback: fastboot --set-active=b && fastboot reboot
Unproven: display persistence fix, Wi-Fi/BT firmware load, SD switch_root,
monitor/injection, charging control (still none - charge in Android).
