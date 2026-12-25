# L4 Magisk + NetHunter (reuse existing full rootfs)

State: L2 NetHunter kernel booted on LineageOS 24.0-20261221-oscaro
(Android 17). Hamza already has `kali-nethunter-rootfs-full-arm64.tar.xz`
(2.1 GiB) — do NOT download the 2.3 GiB generic-full zip again.
Route: official generic-arm64-**minimal** zip (321.5 MiB, apps +
scripts + minimal chroot) as Magisk module, then replace chroot with
the full tarball already on hand.

Official sources verified 2026-12-25:
- Kali docs: https://www.kali.org/docs/nethunter/installing-nethunter/
  (Magisk module = recommended method, keep screen awake)
- Images: https://old.kali.org/nethunter-images/kali-2026.1/
  - `kali-nethunter-2026.1-generic-arm64-minimal.zip`
    sha256 `ab38edc4d97acc63b4cd701028b6ee265db2094d76a0e628f985dbedc38547fe`
  - `kali-nethunter-2026.1-generic-arm64-full.zip` (not needed)
    sha256 `3e402f0177aba920dc36b63ce56582d38f451e963740df6f2f229ada6bd19e77`
  - rootfs `kali-nethunter-rootfs-full-arm64.tar.xz`
    sha256 `b8098fc90ed74a553592f7019a1d88dfe3c65b16c60af487b0658860554dc5aa`
    (if Hamza's copy hashes different it is another Kali version —
    still usable, just note version; do not re-download)
- Magisk: only https://github.com/topjohnwu/Magisk/releases
  (latest stable v31.1 at check time; no other download site)

Android 17 note: Kali docs list support to Android 15/16 kernels;
generic module on Android 17 is unproven for oscaro. If module
install fails, stop and report exact error — do not force.

## 0. Prepare (PC, phone booted + USB debugging)
Charge 50%+, free space on phone 15 GB+.
```bash
git pull
bash lineage-nethunter/scripts/prepare-nethunter.sh ~/path/to/kali-nethunter-rootfs-full-arm64.tar.xz
```
Downloads+verifies minimal zip, checks tarball, adb-pushes to phone
Download/: minimal zip, `kalifs-full.tar.xz` (renamed copy),
`boot-nethunter.img`. Nothing flashed by this script.

## 1. Magisk root — patch OUR boot, not stock
Critical: patch `boot-nethunter.img` (contains L2 kernel). Patching
stock boot.img loses NetHunter kernel. Never patch vendor_boot
(Lineage Recovery lives there). No init_boot on oscaro.
1. Install Magisk APK v31.1 (official GitHub release only) on
   phone — manager app needed either way.
2. Patch on PC automatically (official Magisk `boot_patch.sh` +
   host `magiskboot` + arm64 payload extracted from pinned
   sha256-verified APK; downloads APK if not cached):
```bash
bash lineage-nethunter/scripts/patch-magisk.sh
# ~/oscaro-lineage/out/boot-nethunter.img -> boot-magisk.img
bash lineage-nethunter/scripts/flash-boot.sh --magisk
```
   (flash-boot checks product/unlocked/slot, typed FLASH.)
   App alternative: Magisk → Install → Select and Patch a File →
   `Download/boot-nethunter.img`, pull `magisk_patched-*.img`,
   flash `boot_<slot>` (same slot as L2) manually.
   PC patch note: `PREINITDEVICE` is not set (only the phone app
   can probe it; an arm64 `magisk --preinit-device` cannot run on
   PC) — device-unproven until booted, rollback below.
vbmeta disable flags already flashed in L1/L2, no repeat needed.
Rollback: `bash lineage-nethunter/scripts/flash-boot.sh --rollback`
(stock) or reflash unpatched `boot-nethunter.img` (kernel, no root).
5. Verify: Magisk app shows Installed; `adb shell uname -r` still
   our kernel; grant root when prompted.

## 2. NetHunter module (minimal zip)
Magisk → Modules → Install from storage →
`kali-nethunter-2026.1-generic-arm64-minimal.zip`.
Keep screen awake whole install (Android kills it locked).
Reboot when offered. Open NetHunter app, grant root prompts,
let first setup finish.

## 3. Replace minimal chroot with full tarball
App route: NetHunter → Kali Chroot Manager → remove minimal →
Install → Full (`/sdcard/Download/kalifs-full.tar.xz`).

KNOWN BUG on oscaro/Android 17 (seen 2026-12-25): app says
"Available size of  partition: 6798 MB / not enough space" (blank
partition) while /data has ~105 GB free. Root cause in app script
`chrootmgr` (restore): it finds the partition via
`mount | grep sdcardfs`; Android 17 has no sdcardfs (FUSE instead),
so the variable is empty and bare `df | tail -1` reports an
unrelated small mount. Fix the check, then use the app normally:
```bash
bash lineage-nethunter/scripts/fix-chroot-space-check.sh
```
Patches `/data/data/com.offsec.nethunter/scripts/chrootmgr` to
`df /data/local/nhsystem` (the real install target), backup
`chrootmgr.orig`, verifies free MB > 8000. Persists until app
update/data-clear; re-run then. Then Chroot Manager → Install →
Full, screen awake. Fallback only if app route still fails:
`install-chroot.sh` (manual extract, same destination).
4. Start chroot, then in NetHunter terminal:
```bash
uname -a; id; apt update
```
KeX: NetHunter → KeX Manager → set password → start, connect
with NetHunter KeX client / VNC.

After chroot install, stop Android MediaScanner indexing the
whole Kali tree (logcat spam `UNIQUE constraint failed:
files._data`, battery drain):
```bash
bash lineage-nethunter/scripts/fix-media-scanner.sh
```

## 4. Test list (report each)
- `adb shell su -c id` root OK, kernel still L2
- NetHunter app opens, chroot starts, `apt update` works
- HID: NetHunter → HID attacks (kernel has USB_CONFIGFS_F_HID)
- External USB Wi-Fi (ath9k_htc/rt2800usb/rtl8187/zd1211rw):
  monitor + `aireplay-ng --test`. Internal WCN3990 injection
  NOT promised.
- Bluetooth Arsenal / BT scan

## OTA warning
Lineage OTA overwrites boot: Magisk + NetHunter kernel gone,
chroot in /data survives. After any OTA: rebuild/repack kernel
for new build, re-patch with Magisk, reflash. Never relock
bootloader. Never flash patched boot from another build/person.
