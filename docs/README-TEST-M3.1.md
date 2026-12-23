# Oscar o NetHunter M3.1 test
M3 device: boots telnet, NO wlan (lo/usb0 only), BT stack but no HCI,
regulatory.db missing, backlight empty, batt 9%, screen text then black.
Root causes found (downstream refs in report):
- Wi-Fi: ath10k_snoc probe succeeds silently; wlan0 appears only after
  WLFW QMI service from modem firmware. Modem remoteproc node was
  disabled AND CONFIG_QCOM_Q6V5_MSS=m (initramfs has no modules).
  M3.1: node okay + =y. Init copies stock modem.mbn from phone's own
  modem partition (read-only scan) to /lib/firmware/qcom/sm6375/oscaro/
  and starts remoteproc. Stock blob NOT in zip/repo.
- Firmware embedded in initramfs (linux-firmware/wireless-regdb,
  redistributable): ath10k/WCN3990/hw1.0/{firmware-5,board-2}.bin,
  regulatory.db(+p7s), qca/crbtfw21.tlv, qca/crnv21.bin.
- BT: downstream bt-sw-ctrl-gpio tlmm69 was missing -> enable-gpios
  added, +vddch1 (L21A), firmware-name crnv21.bin.
- Display: dispcc enabled alone (GPU/GMU stay off), simplefb claims
  DISP_CC MDSS AHB/MDP/PCLK0/BYTE0/VSYNC clocks. No mdss/dsi nodes in
  upstream sm6375.dtsi, no ILI7807S panel driver in mainline: DPU path
  is future work (nodes + panel driver from downstream init seq).
  If screen whites/blacks immediately, dispcc is culprit - report timing.

Flash slot _a only (CHARGE FIRST, batt was 9%):
fastboot flash boot_a boot-oscaro-m3.1-7.2-oscaro-m3.1.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m3.1-7.2-oscaro-m3.1.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot

Check:
1. Screen banner stays 1min/5min? photo + blank timing.
2. telnet 172.16.42.1; uname -a (7.2.0-oscaro-m3.1)
3. ls /sys/class/net (wlan0?) /sys/class/bluetooth (hci0?)
4. ls /sys/class/remoteproc/*/name /sys/class/remoteproc/*/state
5. dmesg | grep -iE 'ath10k|wlfw|remoteproc|hci|qca|firmware|deferred'
6. cat /sys/kernel/debug/devices_deferred
Rollback: fastboot --set-active=b && fastboot reboot
Unproven: modem start/WLFW/wlan0, board-2 match, BT hci0, display
persistence, monitor/injection, charging (none - charge in Android).
