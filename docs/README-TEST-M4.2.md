# Oscar o M4.2 — Kali rootfs on internal userdata

SD card gave Bus error / Exec format error (bad card). M4.2 puts Kali
rootfs on the internal UFS `userdata` partition instead.

## WARNING — DATA LOSS
`fastboot flash userdata` ERASES all Android user data (apps, photos,
internal storage) on BOTH slots — userdata is shared, not A/B.
Android system on slot _b stays, but first boot back = factory-fresh,
and /metadata encryption keys will mismatch: format data in recovery
before Android will boot normally again.
Charge first: battery was 1%.

## Rollback to Android
1. fastboot --set-active=b ; fastboot reboot  (may fail on encrypted /data)
2. Recovery > Format data, or: fastboot erase userdata ; fastboot erase metadata
3. Android _b boots factory-fresh. Restore your backup.
Full stock restore alternative: flash stock 14.0.0.3000 images (already have).

## Steps
1. Build image from tar you already have (no Kali in this zip):
   bash make-userdata-rootfs-image.sh kali-oscaro-m4-rootfs.tar.gz
2. Flash (charge >50% first):
   fastboot flash userdata userdata-kali-m4.2.img
   fastboot flash boot_a boot-oscaro-m4.2-7.2-oscaro-m4.2.img
   fastboot flash vendor_boot_a vendor_boot-oscaro-m4.2-7.2-oscaro-m4.2.img
   fastboot erase dtbo_a
   fastboot flash vbmeta_a vbmeta-disabled.img
   fastboot --set-active=a
   fastboot reboot
3. Test: validation lines, Kali banner stays, telnet 172.16.42.1,
   ssh root@172.16.42.1, iw dev wlan0 scan | grep SSID
4. Grow rootfs to full partition inside Kali:
   resize2fs /dev/disk/by-partlabel/userdata

Init validates rootfs + supervised systemd + telnet fallback (M4.1
no-panic design), root device = /dev/disk/by-partlabel/userdata.
Super/persist/modem partitions untouched.
