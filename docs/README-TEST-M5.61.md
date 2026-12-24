# M5.61 old userdata no-journal: stuck initramfs, no Phosh

Hamza flashed the old userdata image sent the night before.
Telnet dmesg ends with:

  EXT4-fs (sda15): can't mount with data=, fs mounted w/o journal

then initramfs shell, no Phosh.

Root cause: userdata image ships without a journal (fastboot
sparse don't-care chunks corrupt a shipped journal, M4.2).
Init was supposed to create it on-device with tune2fs -j
before mounting data=ordered, but the initramfs carries no
e2fsprogs (busybox only): /sbin/e2fsck and /sbin/tune2fs do
not exist there, both calls were absent-binary no-ops with
rc ignored, journal never created, mount data=ordered
rejected on the no-journal fs, boot fell to initramfs shell.
It only worked before because that userdata already had a
journal from an earlier rootfs-side tune2fs/resize.

Fix (initramfs/init):
- Journal detected from the ext4 superblock directly
  (s_feature_compat byte at 1024+92=1116, has_journal=0x4,
  dd+od, no tune2fs needed).
- Journal present: mount rw,noatime,data=ordered,barrier=1,
  commit=5 as before.
- No journal: mount rw,noatime (no journal-only data=/
  commit=/barrier= opts), retry plain then ro,noatime.
  Every attempt logged: OSCARO M5.61 mount FAILED/mounted
  with opts + journal state, to console and kmsg. Never
  stuck silent.
- e2fsck only run if present in initramfs, else logged
  skipped (was silent rc=127).
- After mount, journal added via the rootfs's own
  /usr/sbin/tune2fs -j in chroot with /dev bound; active
  next boot, when detect picks the data=ordered opts.
  Missing tune2fs = loud WARN, boot continues no-journal.
- fstab rewritten without journal-only opts
  (defaults,noatime): defaults already mean data=ordered/
  barrier/commit=5 when a journal exists, and systemd
  remount no longer breaks on no-journal userdata.
  Same fix in scripts/make-userdata-rootfs-image.sh.

## Recovery now, no rebuild (initramfs telnet)

PC: telnet 172.16.42.1
Then in the initramfs shell:

  mkdir -p /mnt/root
  mount -t ext4 -o rw,noatime /dev/disk/by-partlabel/userdata /mnt/root
  ls /mnt/root/etc/oscaro-rootfs
  mount -o bind /dev /mnt/root/dev
  chroot /mnt/root /usr/sbin/tune2fs -j /dev/disk/by-partlabel/userdata
  umount /mnt/root/dev
  umount /mnt/root
  sync
  reboot

Journal now exists, so the current init mounts
data=ordered on reboot and Phosh starts. If tune2fs is
missing in that rootfs, skip to the M5.61 rebuild below:
it boots no-journal and warns loud instead of sticking.

## Permanent test

PC:
  git pull
  bash scripts/build-and-flash.sh
Build log must show:
  M5.61 no-journal userdata mount retry + rootfs tune2fs OK
  firmware check OK
  LP synthetic test OK

Phone: boot the old no-journal userdata, then:
  dmesg | grep -iE "M5.61|EXT4-fs"
Expect first boot: journal=0, mounted opts=rw,noatime,
rootfs tune2fs -j rc=0, journal added active next boot,
Phosh/Plasma up. Reboot: journal=1, mounted
opts=rw,noatime,data=ordered,barrier=1,commit=5.
