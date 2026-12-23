# Oscar o NetHunter M3.3 test
M3.2 device WIN: modem split firmware modem.mdt+bXX on sde25 vfat
image/, manual copy + firmware=.../modem.mdt + start => remoteproc
running, modem up, glink/IPCRTR. No wlan0 after 10s, PDM no support,
pd-mapper probe 19, no hci0.

Downstream trace (OnePlusOSS exact branch, Hamza-approved; no
trial-and-error daemons):
- pil_modem qcom,firmware-name="modem" pas-id4, proxy xo/vdd_cx:
  devicetree qcom/blair.dtsi:2952-2975. peripheral-loader.c:1214
  loads "<name>.mdt" + split .bXX. => DTS firmware-name modem.mdt
  (was modem.mbn, does not exist on stock partition).
- icnss qcom,icnss@C800000 supplies L2E/L16A/L2A/L21A/L23A+S5A:
  blair.dtsi:3766-3805 (ours matches). icnss2/qmi.c:2914 WLFW QMI
  lookup; WLAN PD started by modem root PD via servreg domain list.
  icnss2/main.c:60,2161 get_service_location("ICNSS-WLAN","wlan/fw");
  service-locator.c:23 SERVREG_LOC client. Android servreg provider
  = pd-mapper daemon; mainline equivalent in-kernel qcom_pd_mapper,
  which had NO qcom,sm6375 entry => "PDM: no support" + probe 19.
  M3.3 patch: sm6375 -> sm6350_domains (adsp audio/root/sensor,
  cdsp root, mpss_wlan_pd "msm/modem/wlan_pd" services
  kernel/elf_loader + wlan/fw). Patch: patches/0001-*.patch.
- Modem EFS: qcom,rmtfs_sharedmem client-id1 blair.dtsi:2444-2450;
  Android AP daemons rmt_storage + tftp_server serve EFS partitions
  (modemst1/2,fsc,fsg) + firmware files to modem. Mainline
  equivalents linux-msm rmtfs (storage.c:14,40-43 by-partlabel
  modemst/fsc/fsg) + tqftpserv (README: proprietary Android equiv
  tftp_server, /readonly/firmware/image/ -> /lib/firmware/).
  Built static aarch64, in initramfs /usr/sbin. rmtfs -r read-only
  EFS first test (no modemst writes), -P partitions, -s starts mss.
  udev stub: reads phys_addr/size from /sys/dev/char (initramfs has
  no udev; kernel rmtfs_mem sysattrs same values).
- Init order = Android order: copy modem.*+wlanmdsp.mbn+modem_pr/
  from phone modem vfat (found by image/modem.mdt, not hardcoded
  sde25) ro, by-partlabel symlinks from PARTNAME, tqftpserv+rmtfs,
  rmtfs -s starts modem. Logs /tmp/{modem-scan,rmtfs,tqftpserv}.log.
- BT: bt_wcn3990 blair.dtsi:3807-3822 gpio69 supplies (ours matches,
  M3.1). No hci0 yet: check dump serial/hci lines this boot.

Flash slot _a only (CHARGE FIRST):
fastboot flash boot_a boot-oscaro-m3.3-7.2-oscaro-m3.3.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m3.3-7.2-oscaro-m3.3.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot

Check:
1. telnet 172.16.42.1; uname -a (7.2.0-oscaro-m3.3)
2. ls /sys/class/net (wlan0?) ; ls /sys/class/bluetooth (hci0?)
3. cat /sys/class/remoteproc/*/state
4. cat /tmp/rmtfs.log /tmp/tqftpserv.log
5. dmesg | grep -iE 'PDM|wlfw|ath10k|hci|qca|remoteproc'
Rollback: fastboot --set-active=b && fastboot reboot
Unproven: WLFW/wlan0, BT hci0, display persistence, monitor/
injection, charging. No stock blobs in zip/repo.
