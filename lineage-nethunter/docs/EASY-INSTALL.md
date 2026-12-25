# NetHunter for OnePlus Nord CE 2 Lite (oscaro) — Easy Install

LineageOS 24.0 (Android 17) + custom NetHunter kernel (HID/BadUSB,
USB gadget RNDIS/ECM/mass-storage, external USB Wi-Fi
monitor/injection: ath9k_htc, rt2800usb, rtl8187, rtl8xxxu,
zd1211rw, mt76x0u/x2u/7601u; Bluetooth USB/BNEP; CAN USB adapters;
SDR RTL-SDR/AirSpy/HackRF; USB serial; netfilter for EvilTwin/MANA)
+ Magisk + Kali NetHunter full chroot. Release v1.1, see
`VERSION.txt` in the zip for exact builds/source commit.
Tested on CPH2409, LineageOS `24.0-20261221-NIGHTLY-oscaro`,
kernel `5.4.302-qgki`. Internal Wi-Fi injection NOT supported —
use external USB adapter (OTG).

> Codename warning: only **oscaro**. `oscar` = realme, Kali
> `oneplus-nord` = different phone. Wrong image = brick risk.
> Unlocking bootloader wipes data. Charge 50%+, backup first.
> Never relock bootloader with this installed.

## Why not bundled (read first)
This zip contains only our work: unpatched kernel boot image,
`README.md` (this guide), `VERSION.txt`, `DOWNLOADS.txt`,
`SHA256SUMS.txt` (every file), and the complete
`lineage-nethunter/` tree — all scripts (build/repack/flash,
auto-Magisk `patch-magisk.sh`, prepare/fix-chroot/install-chroot,
make-release), all docs, config fragment and kernel patches.
LineageOS ROM, Magisk, and NetHunter are **not** inside:
- **Magisk-patched boot image**: every user must patch their own.
  A pre-patched image from someone else is a trust/security risk
  (root binary you didn't create), breaks when Magisk updates, and
  Magisk's own docs say patch your own boot image. Our
  `boot-nethunter.img` is unpatched — you patch it in step 3.
- **LineageOS / NetHunter / Magisk downloads**: official sources
  only (links in `DOWNLOADS.txt`), so you get verified, current
  files with their checksums. Kernel is GPL-2.0; source + patches:
  github.com/mhmdeve/kali-nethunter-oscaro branch `main`
  (bare-metal mainline port: branch `mainline-linux`).

## 1. Install LineageOS (exact build)
Follow https://wiki.lineageos.org/devices/oscaro/install/ with
build **20261221** (this kernel matches that build only; other
builds need a rebuilt boot image). Keep its `boot.img`,
`vendor_boot.img`, `dtbo.img`, `vbmeta.img` for rollback.
Boot LineageOS once, enable USB debugging, free space 15 GB+.
Unzip this release on PC, verify, and keep the exact-build stock
images beside the boot image with these names (flash script and
rollback expect them):
```bash
unzip oscaro-nethunter-v1.1-lineage24-20261221.zip
cd oscaro-nethunter-v1.1-lineage24-20261221
sha256sum -c SHA256SUMS.txt
cp /path/to/lineage/boot.img stock-boot.img
cp /path/to/lineage/vbmeta.img stock-vbmeta.img
export OSCARO_OUT_DIR="$PWD"
```

## 2. Flash NetHunter kernel
Verify zip contents: `sha256sum -c SHA256SUMS.txt`
Phone in bootloader mode, PC:
```bash
fastboot getvar current-slot        # note _a or _b
fastboot flash boot_<slot> boot-nethunter.img
fastboot flash vbmeta --disable-verity --disable-verification vbmeta.img
fastboot reboot
```
Or scripted (checks product/unlocked/current slot, typed FLASH,
flashes vbmeta disable-verity/verification + boot, never
vendor_boot/dtbo/userdata):
```bash
bash lineage-nethunter/scripts/flash-boot.sh
```
Verify: Settings → About →
Kernel `5.4.302-qgki-...-dirty`. Rollback: flash stock
`boot.img`+`vbmeta.img` back to same slot. Never flash
vendor_boot (Lineage Recovery lives there).

## 3. Magisk root (patch OUR boot image)
Install Magisk APK v31.1 on the phone (official GitHub release
only, see DOWNLOADS.txt) — needed as manager either way.
Patch on PC (auto, official Magisk boot_patch.sh/magiskboot
extracted from the pinned, sha256-verified APK):
```bash
bash lineage-nethunter/scripts/patch-magisk.sh boot-nethunter.img
# -> $OSCARO_OUT_DIR/boot-magisk.img (zip folder, from step 1 export)
bash lineage-nethunter/scripts/flash-boot.sh --magisk
# rollback any time: bash lineage-nethunter/scripts/flash-boot.sh --rollback
```
Or patch in the app instead: push `boot-nethunter.img` to
Download/, Magisk → Install → Select and Patch a File, pull
`magisk_patched-*.img`, flash same slot. Either way patch OUR
boot image (NOT stock — that loses the NetHunter kernel; never
vendor_boot; no init_boot on oscaro). Reboot, Magisk shows
Installed. PC-patched image is device-unproven until you boot it;
rollback is stock/unpatched boot to same slot.

## 4. NetHunter
Download minimal zip + full rootfs (DOWNLOADS.txt, verify sha256),
push to phone Download/ (rootfs renamed `kalifs-full.tar.xz`):
```bash
adb push kali-nethunter-2026.1-generic-arm64-minimal.zip /sdcard/Download/
adb push kalifs-full.tar.xz /sdcard/Download/
```
Magisk → Modules → Install from storage → minimal zip. Keep
screen awake. Reboot, open NetHunter, grant root.
Then Kali Chroot Manager → Install → Full.
Known Android 17 bug: "not enough space / 6798 MB" with 100 GB
free (app looks for sdcardfs, gone in Android 17). Fix first:
```bash
bash lineage-nethunter/scripts/fix-chroot-space-check.sh
```
then Install Full in app normally, screen awake.

After chroot install, stop Android MediaScanner indexing the
whole Kali tree (logcat spam `UNIQUE constraint failed:
files._data`, battery drain):
```bash
bash lineage-nethunter/scripts/fix-media-scanner.sh
```

## 5. Test
- NetHunter terminal: `uname -a; id; apt update`
- KeX Manager: set password, start, connect VNC client
- HID: NetHunter → USB Arsenal / HID attacks
- External Wi-Fi: plug adapter, `iwconfig`, monitor mode,
  `aireplay-ng --test wlan1`

## Updates warning
LineageOS OTA overwrites boot → kernel + Magisk gone (chroot in
/data survives). After OTA: do NOT reuse this boot image if
build changed — wait for matching release, redo steps 2–3.
