# L1 repack + flash + rollback (exact build 20261221)

Installed: LineageOS `24.0-20261221-NIGHTLY-oscaro`,
kernel `5.4.302-qgki-ga18d58d8be17`. Stock kernel built locally:
`~/oscaro-lineage/kernel/out/arch/arm64/boot/Image.gz` (20M).

## Repack (PC)
```bash
bash lineage-nethunter/scripts/repack-boot.sh
```
Downloads exact-build `boot.img` + `vbmeta.img` from
`mirrorbits.lineageos.org/full/oscaro/20261221/`, verifies pinned
SHA256 (Lineage API 2026-12-25):
- boot.img `8144008791ad0e8e1a3ce58c81ab4e04d62cb6a2e0ff938d19c08cc78c67afe4`
- vbmeta.img `36f8f5196b48b9751581bceccf28f7de106c6227156ba3a9cae4a7c53a483cc5`

Keeps `~/oscaro-lineage/out/stock-boot.img` + `stock-vbmeta.img`
(rollback), writes `boot-nethunter.img`: header v3/v4, only kernel
replaced, ramdisk/cmdline preserved, v4 signature + AVB footer dropped.
Never touches vendor_boot (Lineage Recovery) or dtbo.

## Flash (charge 50%+ first)
Phone: bootloader mode (power + volume-down), USB connected.
```bash
bash lineage-nethunter/scripts/flash-boot.sh
```
Checks product oscaro/holi, unlocked, current slot; typed `FLASH`.
Flashes vbmeta with `--disable-verity --disable-verification`
(custom kernel cannot pass stock AVB), then `boot_<current-slot>`,
reboots. Other slot untouched.

Manual equivalent:
```bash
fastboot getvar current-slot
fastboot --disable-verity --disable-verification flash vbmeta ~/oscaro-lineage/out/stock-vbmeta.img
fastboot flash boot_a ~/oscaro-lineage/out/boot-nethunter.img   # slot from getvar
fastboot reboot
```

## Verify
```bash
adb shell getprop ro.lineage.version
adb shell uname -r
```
Lineage must boot normally (Wi-Fi, touch, camera). L1 = unmodified
kernel, so behaviour should match stock; only build string differs.

## Rollback (bootloop / no boot)
Bootloader mode again:
```bash
bash lineage-nethunter/scripts/flash-boot.sh --rollback
```
Flashes stock boot.img back to same slot (+ vbmeta disable flags;
harmless with stock kernel). If fastboot unreachable, other slot:
`fastboot --set-active=<other> && fastboot reboot` — note OTA slot
may hold older Lineage build. Never relock bootloader.

## Next
L1 boot proven → L2 NetHunter config fragment rebuild → repack/flash
same way → L4 Magisk + Kali generic full module (rootfs tar.xz on hand).
