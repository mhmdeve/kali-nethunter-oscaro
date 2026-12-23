# Oscar o NetHunter M3.2 test
M3.1 device: white screen, no boot logs, then black. Deferred:
85200000.framebuffer supplier 5f00000.clock-controller not ready.
Modem remoteproc0 powering up, modem.mbn load failed -2.
Input proven: pm8941_pwrkey, resin, gpio-keys event0-2.

Changes (original-kernel citations, downstream tree):
- Display: simplefb clocks reverted to exact M3 set (logs visible);
  dispcc node disabled again. Downstream dispcc is
  src/downstream-kernel/arch/arm64/boot/dts/vendor/qcom/blair.dtsi:1230-1242
  compatible qcom,blair-dispcc, vdd_cx-supply=<&S2E_LEVEL>
  (pmr735a_s2_level, holi-regulators-pm6125.dtsi:759), clocks only
  rpmcc XO + GCC_DISP_GPLL0_DIV_CLK_SRC. Our M3.1 node had wrong
  parents (GPLL0_CLK_SRC + HF_AXI/THROTTLE placeholders), no vdd
  supply, and SM_DISPCC_6375=y already - probe never completed,
  framebuffer deferred forever. Splash region downstream
  blair.dtsi:373-377 (0x85200000/0xc00000, matches our simplefb).
  Dispcc staged until DSI PHY clocks + vdd adaptation done properly.
- Modem: downstream blair.dtsi:2944-2956 pil_modem
  qcom,firmware-name="modem", pas-id 4. M3.1 init scan suppressed
  all errors. M3.2 init: waits for UFS nodes, verbose scan log
  /tmp/modem-scan.log (blkid, mount errors, vfat listing, by-partlabel
  modem_a/b first, image/modem.mbn + root variants), only starts
  remoteproc if modem.mbn copied. Log cat'd in feature dump.
- BT gpio69/firmware, wifi firmware: unchanged from M3.1.

OnePlusOSS exact-branch sources provided by Hamza: clone attempt
flagged by security execution-risk check, sparse checkout empty -
NOT processed. Needs Hamza explicit go-ahead before checkout/use.

Flash slot _a only (CHARGE FIRST):
fastboot flash boot_a boot-oscaro-m3.2-7.2-oscaro-m3.2.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m3.2-7.2-oscaro-m3.2.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot

Check:
1. Boot logs visible again? banner stays? blank timing/photo.
2. telnet 172.16.42.1; uname -a (7.2.0-oscaro-m3.2)
3. cat /tmp/modem-scan.log  <-- key evidence either way
4. ls /sys/class/net (wlan0?) /sys/class/bluetooth (hci0?)
5. cat /sys/class/remoteproc/*/state; cat /sys/kernel/debug/devices_deferred
Rollback: fastboot --set-active=b && fastboot reboot
Unproven: modem.mbn found/start/WLFW/wlan0, BT hci0, display
persistence, monitor/injection, charging (none).
