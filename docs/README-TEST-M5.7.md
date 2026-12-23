# M5.7 ext4 corruption prevention (boot/init only, no Kali tar)

## Diagnosis
Repeated userdata corruption (extent tree corrupt, checksum invalid
iget, journal files corrupted) root cause chain:
1. Userdata image is no-journal ext4 (builder -O ^has_journal):
   fastboot sparse don't-care chunks skip zero regions, so a shipped
   journal superblock never lands (M4.2 JBD2 failure).
2. Init mounted `rw,noatime,noload` - no journal replay possible.
3. Repeated unclean resets (watchdog, Phosh-start reboots, battery)
   tore ext4 metadata writes -> extent tree/checksum corruption.
   Reflashing userdata only resets the clock.
4. Builder run non-root strips tar ownership to uid 1000 + setuid
   (broken sudo); tar itself is correct (45054 root-owned files).
Android avoids this: userdata is F2FS checkpoint=fs
(fstab.default:46), atomic checkpoints, fsync_mode=nobarrier.
OnePlusOSS blair.dtsi:2584 ufshc@4804000 has no write-booster
property; UFS flush itself is not the culprit - missing journal is.
Kernel: CONFIG_EXT4_FS=y, CONFIG_F2FS_FS=y, CONFIG_SCSI_UFS_QCOM=y.

## Fix
- Init embeds e2fsck/tune2fs/resize2fs (+libs) from Kali rootfs.
- Before rw mount: e2fsck -p, create journal ON DEVICE
  (tune2fs -j, sparse-safe), sync.
- Mount rw,noatime,data=ordered,barrier=1,commit=5 (NO noload):
  journal replays after any unclean shutdown.
- fstab same options. systemd exit: sync + remount ro.
- Builder: root/fakeroot enforced, tar --numeric-owner -p,
  metadata_csum+64bit explicit/asserted, has_journal absent
  asserted, e2fsck gate, sudo owner/setuid verified in image.
- F2FS verdict: not now. Kernel supports it and Android uses it,
  but builder/fsck/resize tooling here is ext4-proven; journalled
  ext4 addresses the actual cause. Revisit if corruption persists.

## Flash (userdata reflash with corrected builder, as root)
sudo bash make-userdata-rootfs-image.sh kali-oscaro-m5.4-full-rootfs.tar.gz
fastboot flash userdata userdata-kali-m5.4-full.img
fastboot flash boot_a boot-oscaro-m5.7-7.2-oscaro-m5.7.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m5.7-7.2-oscaro-m5.7.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot

## Test
Screen: "OSCARO M5.7 e2fsck" + "creating on-device journal" first
boot only; Kali banner; ssh root@172.16.42.1;
dumpe2fs -h /dev/disk/by-partlabel/userdata | grep features
(has_journal + metadata_csum); sudo works as kali user.
Rollback: M5.6/M4.3 boot+vendor_boot.
