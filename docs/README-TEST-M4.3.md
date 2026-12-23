# Oscar o M4.3 — Kali on userdata, no-journal ext4 fix

M4.2 device result: EXT4-fs (sda15) JBD2: no valid journal superblock /
Could not load journal inode -> fallback telnet, no panic, batt 9%.
Locally the M4.2 image was valid (fsck clean, journal inode 8, 128M
journal at ~8.7G offset in a 16G sparse file). Likely cause: fastboot
sparse conversion turns zero runs into don't-care chunks, leaving old
userdata bytes where the journal superblock should land.

M4.3 fix: builder makes 4G ext4, 4K blocks, NO journal
(mke2fs -O ^has_journal), fsck-gated, marker/systemd verified in-image.
Init mounts rw,noatime,noload. Add journal later in Kali:
  resize2fs /dev/disk/by-partlabel/userdata
  tune2fs -j /dev/disk/by-partlabel/userdata

## Steps (no Kali tar in zip — use tar you already have)
1. bash make-userdata-rootfs-image.sh kali-oscaro-m4-rootfs.tar.gz
   (must end: fsck clean, no has_journal, DONE)
2. Charge first. Flash:
   fastboot flash userdata userdata-kali-m4.3.img
   fastboot flash boot_a boot-oscaro-m4.3-7.2-oscaro-m4.3.img
   fastboot flash vendor_boot_a vendor_boot-oscaro-m4.3-7.2-oscaro-m4.3.img
   fastboot erase dtbo_a
   fastboot flash vbmeta_a vbmeta-disabled.img
   fastboot --set-active=a
   fastboot reboot
   WARNING: userdata flash erases all Android data (already done in M4.2).
3. Test: validation lines, Kali banner stays >2min (photo),
   telnet/ssh 172.16.42.1, iw dev wlan0 scan | grep SSID
   If fallback: cat /tmp/mount-root.log
