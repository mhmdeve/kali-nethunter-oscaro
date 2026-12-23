# Oscar o M3 firmware plan (Wi-Fi WCN3990 + Bluetooth)

## Needed files (kernel request_firmware paths)
- `ath10k/WCN3990/hw1.0/firmware-5.bin`  (ath10k_snoc)
- `ath10k/WCN3990/hw1.0/board-2.bin`     (board data; may need oscaro entry)
- `regulatory.db` (+ .p7s)               (cfg80211, signed regdb)
- `qca/crbtfw21.tlv` + `qca/crnv21.bin`  (hci_qca WCN3990, rom ver may vary:
  driver prints exact name in dmesg if missing)

## Where to get them (licensing)
1. **linux-firmware** (preferred): ath10k WCN3990 + qca BT files are
   redistributable under Qualcomm Atheros / linux-firmware licences.
   On Kali/Debian rootfs: `apt install firmware-atheros firmware-qcom-soc
   wireless-regdb` (package names vary) or copy from
   git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git
   paths `ath10k/WCN3990/hw1.0/`, `qca/`, `regulatory.db*`.
   These may be included in a rootfs image; do NOT commit stock-extracted
   proprietary blobs to the public repo.
2. **Stock board data fallback**: if linux-firmware board-2.bin has no
   matching entry for oscaro (ath10k: "failed to fetch board-2.bin"),
   extract board file from Hamza's own rooted Android (his device, his
   firmware, local use only):
   ```
   adb shell su -c 'ls /vendor/firmware_mnt/image/ | grep -iE "wlan|bdw|ath|qca"'
   adb shell su -c 'ls /vendor/firmware/ /odm/firmware/ 2>/dev/null'
   ```
   Downstream names are typically `bdwlan.bin` / `wlanmdsp.mbn` (modem-side,
   NOT ath10k firmware-5 format). wlanmdsp.mbn is loaded by modem/WPSS in
   downstream; mainline ath10k_snoc uses firmware-5.bin via QMI WLFW -
   do not rename stock files blindly. Report exact listing to Dash first.
3. Local stock imgs on Dash VM: only boot/vendor_boot/dtbo/vbmeta
   (stock-3000-imgs) - no vendor partition, and the 3000 OTA zip download
   is incomplete/corrupt (BadZipFile, md5 mismatch). So no local extraction
   was possible for M3; firmware is intentionally NOT in the M3 zip.

## Loading order
- ath10k/BT drivers are built-in (=y, initramfs has no modules), so they
  probe before SD rootfs mounts. Firmware must be either:
  a) in initramfs `/lib/firmware/...` (future M3.1 if Hamza supplies files), or
  b) in SD rootfs `/lib/firmware/...` - write-kali-sd-rootfs.sh installs
     oscaro-usb-gadget.service which reprobes ath10k_snoc after switch_root.
- Without firmware: probe runs, firmware load fails in dmesg, boot continues
  to telnet shell. That is the expected M3 first-test result if SD rootfs
  has no firmware yet. Capture: `dmesg | grep -iE 'ath10k|hci|firmware'`.

## Monitor mode / injection
ath10k mac80211 supports monitor mode on WCN3990 in principle (rhodep
same-SoC report). NOT proven on oscaro; test only after firmware loads:
`iw dev wlan0 interface add mon0 type monitor` in Kali rootfs.
