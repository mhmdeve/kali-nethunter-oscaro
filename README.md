# Kali NetHunter for OnePlus Nord CE 2 Lite (oscaro)

Device-specific Kali NetHunter for the OnePlus Nord CE 2 Lite 5G
(codename **oscaro**, models CPH2381 / CPH2409, Qualcomm SM6375 /
Snapdragon 695): **LineageOS 24.0 + custom NetHunter kernel +
Magisk + Kali generic ARM64 full chroot**.

Maintainer: Muhammad Hamza Mushtaq ([@mhmdeve](https://github.com/mhmdeve))

## Branches

- **`main`** — active development: LineageOS-based NetHunter
  (this README). All Lineage NetHunter work lives in
  [`lineage-nethunter/`](lineage-nethunter/).
- **`mainline-linux`** — paused bare-metal Kali port (mainline
  Linux 7.2 replacing Android, Phosh/KDE). Preserved at `b69d15d`;
  do not mix its boot images/scripts with the Lineage route.
- `lineage-nethunter` — merged into `main` 2026-12-25 (PR #1);
  kept for history, develop on `main` now.

> The bare-metal files at repo root (`dts/`, `config/`, `docs/`,
> `patches/`, `scripts/`, `initramfs/`) are inherited history from
> before the branch split. The Lineage NetHunter project is
> `lineage-nethunter/` — use only that on `main`.

## Status (device-proven 2026-12-25, CPH2409)

- LineageOS `24.0-20261221-NIGHTLY-oscaro` (Android 17), kernel
  `5.4.302-qgki` built from LineageOS `android_kernel_oneplus_sm6375`
  (`lineage-24.0`) with NetHunter config: HID gadget, external USB
  Wi-Fi (ath9k_htc, rt2800usb, rtl8xxxu, mt76, rtl8187, zd1211rw),
  mac80211 injection patch, Bluetooth, CAN, SDR, USB serial.
  Stock and NetHunter kernels both booted on device.
- Magisk v31.1 root (patched NetHunter boot, slot `_b` on the test
  device) and NetHunter app running; full chroot installing.
- Internal Qualcomm Wi-Fi injection is **not** promised — external
  USB adapter (OTG) is the monitor/injection target. Internal
  qcacld injection patch is documented, not yet applied.
- Android 17 chroot space-check bug fixed by
  `lineage-nethunter/scripts/fix-chroot-space-check.sh`.

## Easy install (other users)

See [`lineage-nethunter/docs/EASY-INSTALL.md`](lineage-nethunter/docs/EASY-INSTALL.md).
Release zip (`make-release.sh`) bundles only our unpatched
`boot-nethunter.img` + scripts + guide; LineageOS, Magisk and
NetHunter are downloaded from official sources, and every user
patches their own boot image (PC auto-patch:
`lineage-nethunter/scripts/patch-magisk.sh`, official Magisk
`boot_patch.sh`/`magiskboot` from the pinned sha256-verified APK).

## Build it yourself (PC, incremental)

```bash
git clone https://github.com/mhmdeve/kali-nethunter-oscaro.git
cd kali-nethunter-oscaro   # branch main
bash lineage-nethunter/scripts/fetch-sources.sh
bash lineage-nethunter/scripts/build-kernel.sh
bash lineage-nethunter/scripts/repack-boot.sh
bash lineage-nethunter/scripts/patch-magisk.sh
bash lineage-nethunter/scripts/flash-boot.sh --magisk
```

Exact-build `boot.img` only (20261221); never flash/patch
`vendor_boot` (Lineage Recovery lives there); no `init_boot` on
oscaro. Charge 50%+ before flashing, keep stock
boot/vendor_boot/dtbo/vbmeta for rollback, never relock the
bootloader. LineageOS OTA overwrites boot (kernel + Magisk gone,
chroot in /data survives) — rebuild/repatch for the new build.

## Warning

Flashing custom boot images can brick your phone. Codename is
**oscaro** only (`oscar` is a realme device; Kali `oneplus-nord`
is a different phone). Keep a full backup and the stock firmware
for your exact build; never erase `persist`, `modemst*`, `fsg`.

## License

Kernel config/patch work is GPL-2.0, matching the Linux kernel.
Magisk, LineageOS and Kali NetHunter are their own projects,
downloaded from their official sources, not redistributed here.
