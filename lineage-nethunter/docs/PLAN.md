# oscaro Lineage NetHunter — plan

## Goal
Device-specific NetHunter for oscaro: LineageOS 24.0 + custom kernel
from LineageOS/android_kernel_oneplus_sm6375 (`lineage-24.0`, 5.4.302)
+ Kali generic ARM64 installer (Magisk module). Full features:
HID/BadUSB, external Wi-Fi monitor/injection, Bluetooth Arsenal,
chroot, KeX.

## Milestones
- **L0 (this commit):** repo folder, verified sources, config fragment,
  scripts, patch list. No build.
- **L1:** clone kernel, build unmodified `holi-qgki_defconfig`,
  repack into exact Lineage build `boot.img`, boot test on slot A.
  Rollback = original boot.img.
- **L2:** apply `config/nethunter.fragment`, rebuild, boot test.
  Check `/proc/config.gz` for required CONFIGs.
- **L3:** mac80211 injection patch (see patches/README.md), rebuild.
  Test external adapter (ath9k_htc first) monitor + injection.
- **L4:** Magisk + Kali generic ARM64 full module, NetHunter app,
  chroot, KeX, HID test, BT test.
- **L5:** AnyKernel3 zip + release notes, firmware for adapters
  (ath9k_htc/htc_9271.fw etc. via module), OTA re-apply guide.

## Rules
- Exact-build boot.img only; never patch vendor_boot casually
  (contains Lineage Recovery on oscaro).
- Charge 50%+ before flashing. Keep original boot/vendor_boot/dtbo/
  vbmeta of installed build for recovery.
- Lineage OTA overwrites boot: re-apply Magisk + kernel after OTA.
- Internal WCN3990 injection not promised.
- Patch-only pushes, Hamza builds locally, no workflows.
