# NetHunter for oscaro (LineageOS based)

Full Kali NetHunter build for OnePlus Nord CE 2 Lite 5G (**oscaro**,
CPH2381 / CPH2409, SM6375) on top of **LineageOS**. This is the
active development on **`main`** (2026-12-25). The paused bare-metal
mainline-Linux Kali port lives on branch **`mainline-linux`**.

No official NetHunter image exists for oscaro, so we build our own:
LineageOS + NetHunter kernel (this folder) + Kali generic ARM64
installer as Magisk module.

## Verified sources (2026-12-25)

| Piece | Source | Branch |
|---|---|---|
| Device tree | https://github.com/LineageOS/android_device_oneplus_oscaro | `lineage-24.0` |
| Common tree | https://github.com/LineageOS/android_device_oneplus_sm6375-common | `lineage-24.0` |
| **Kernel** | **https://github.com/LineageOS/android_kernel_oneplus_sm6375** | **`lineage-24.0`** |
| Kernel version | 5.4.302 (downstream qgki) | |
| Kernel config | `vendor/holi-qgki_defconfig` + `vendor/debugfs.config` (`TARGET_KERNEL_CONFIG` in sm6375-common BoardConfig) | |
| Kernel path in ROM tree | `kernel/oneplus/sm6375` | |
| LineageOS builds | https://download.lineageos.org/devices/oscaro/builds (24.0 nightly) | |

Local checkouts used for verification: device `72187cc`,
common `8cb8724`, kernel `a18d58d` (all `lineage-24.0`).

## Already in stock Lineage kernel config

Good news, `holi-qgki_defconfig` already has:
`CONFIG_USB_CONFIGFS_F_HID=y` (HID/BadUSB), `CONFIG_MAC80211=y`,
`CONFIG_CFG80211=y`, `CONFIG_NAMESPACES=y`, `CONFIG_BT_RFCOMM/HIDP`,
`CONFIG_USB_CONFIGFS_ACM/NCM/MASS_STORAGE/F_FS`, `CONFIG_TUN=y`,
`CONFIG_WIREGUARD=y`, `CONFIG_OVERLAY_FS=y`.

Missing / to add: external USB Wi-Fi drivers (ath9k_htc, rt2800usb,
rtl8xxxu, mt76, rtl8187, zd1211rw), USB serial, CAN, SysV IPC,
user/net namespaces, mac80211 injection patch. See
`config/nethunter.fragment`.

## Plan

See `docs/PLAN.md`. Short version:

1. Build unmodified Lineage kernel, boot it (prove toolchain/packaging).
2. Apply `config/nethunter.fragment` + patches in `patches/`, rebuild.
3. Package kernel into exact-build `boot.img` (or AnyKernel3 zip).
4. Magisk root, install Kali generic ARM64 full zip as module.
5. Test: HID, external Wi-Fi monitor/injection, BT, chroot, KeX.

## Scripts

```bash
bash lineage-nethunter/scripts/fetch-sources.sh     # clone kernel+device trees
bash lineage-nethunter/scripts/apply-config.sh      # merge fragment + patches (idempotent)
bash lineage-nethunter/scripts/build-kernel.sh      # build kernel (local, incremental, clang)
bash lineage-nethunter/scripts/check-config.sh      # verify required CONFIGs
bash lineage-nethunter/scripts/repack-boot.sh       # kernel into exact-build boot.img
bash lineage-nethunter/scripts/patch-magisk.sh      # auto-Magisk patch on PC (official APK)
bash lineage-nethunter/scripts/flash-boot.sh        # flash current slot [--magisk|--rollback]
bash lineage-nethunter/scripts/prepare-nethunter.sh # download/push NetHunter minimal+rootfs
bash lineage-nethunter/scripts/fix-chroot-space-check.sh # Android 17 chroot space-check fix
bash lineage-nethunter/scripts/fix-media-scanner.sh # .nomedia: stop MediaScanner indexing chroot
bash lineage-nethunter/scripts/install-chroot.sh    # manual chroot install (fallback)
bash lineage-nethunter/scripts/make-release.sh      # easy-install release zip for other users
```

Release zip (v1.1): unpatched boot image + complete
`lineage-nethunter/` tree (all scripts/docs/config/patches) +
guide, `VERSION.txt`, `DOWNLOADS.txt`, `SHA256SUMS.txt`.
LineageOS/Magisk/NetHunter are official downloads, never bundled;
users patch Magisk themselves. See `docs/EASY-INSTALL.md`.

No build/flash is done by these docs; Hamza builds locally.
Internal Qualcomm Wi-Fi injection is not promised — external USB
adapter is the target. Never relock bootloader.
