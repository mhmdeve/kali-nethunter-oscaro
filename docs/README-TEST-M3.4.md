# Oscar o NetHunter M3.4 test
M3.3 device: wlan0 PROVEN (ath10k wcn3990), ip up ok, iwlist scan
empty (applet absent), invalid MAC/random, BT no hci0, batt 4%.

Downstream trace (OnePlusOSS exact branch, no experimenting):
1. Scan tool: iw 6.9 + libnl 3.7.0 built static aarch64 from
   upstream source, in initramfs /usr/sbin/iw. Init auto:
   ip link set wlan0 up; iw dev wlan0 info; iw dev wlan0 scan.
2. MAC/cal: downstream MAC is NOT persist file. icnss2
   icnss_setup_dms_mac (drivers/soc/qcom/icnss2/main.c:573-608):
   DMS QMI get MAC from modem NV (icnss2/qmi.c:736-795,
   service 0x02 v1 icnss2/qmi.c:916-917,
   cnss_utils/device_management_service_v01.h:8-17 msg 0x005C
   device WLAN=0), then WLFW mac req to FW. Mainline ath10k had
   no DMS client. M3.4 patch 0002 adds it (non-fatal, MAC never
   logged/committed). BDF: downstream bdwlan.* via WLFW BDF req
   (icnss2/qmi.c:39-45,929-973); init now also copies bdwlan.*
   ro from phone modem partition to /lib/firmware (count only
   logged). Board-2 generic still used by ath10k.
3. BT: downstream bt_wcn3990 (devicetree qcom/blair.dtsi:
   3807-3822) NO bt-reset-gpio; gpio69 = bt-sw-ctrl INPUT
   (msm54 drivers/bluetooth/btpower.c:930-932, read as input in
   bt_configure_gpios). M3.1-3.3 drove it as enable-gpios =
   wrong + hci_qca legacy path. M3.4: qcom,wcn3990-pmu pwrseq
   swctrl-gpios=69, supplies io L9A/xtal L16A/core L2A/pa L23A/
   ch1 L21A exact, BT supplies = PMU LDOs, no enable-gpios.
   UART hsuart0 qupv3_se1_4uart blair.dtsi:51,3412 = uart1.

Flash slot _a only (CHARGE FIRST, batt was 4%):
fastboot flash boot_a boot-oscaro-m3.4-7.2-oscaro-m3.4.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m3.4-7.2-oscaro-m3.4.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot

Check (telnet 172.16.42.1):
1. uname -a (7.2.0-oscaro-m3.4); ls /sys/class/net (wlan0?)
2. iw dev wlan0 scan | grep -E 'SSID|signal' (auto dump on screen)
3. ls /sys/class/bluetooth (hci0?); cat /sys/class/rfkill/*/state
4. dmesg | grep -iE 'DMS|ath10k|hci|qca|pwrseq' (no invalid MAC?)
Rollback: fastboot --set-active=b && fastboot reboot
Unproven: DMS MAC, BT hci0, scan results, monitor/injection,
charging, display persistence. No stock blobs/cal/MAC in zip.
