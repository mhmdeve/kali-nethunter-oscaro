# M5.62 ext4 checksum errors: real e2fsprogs in initramfs

Hamza M5.61 log: mounted `journal=0 opts=rw,noatime`, rootfs
`tune2fs -j rc=1`, resize ok (8G -> full), then under systemd:

  EXT4-fs error: ext4_validate_block_bitmap: bad block bitmap checksum
  EXT4-fs warning: ext4_dirblock_csum_verify: No space for
    directory leaf checksum. Please run e2fsck -D.

Root cause: initramfs carried no e2fsprogs (busybox only), so
no offline repair/journal-create was possible before mount.
M5.61 mounted the damaged no-journal fs rw and systemd ran on
it, checksum errors spamming.

## Fix

- Setup fetches arm64 e2fsprogs at build like firmware (never
  in git): Debian bookworm arm64 debs (e2fsprogs, libext2fs2,
  libcom-err2, libss2, libblkid1, libuuid1, libc6, libgcc-s1),
  sha256 from binary-arm64 Packages.gz verified, extracted
  with dpkg-deb, `e2fsck`/`tune2fs`/`resize2fs` + libs +
  `/lib/ld-linux-aarch64.so.1` into the initramfs (~4.1M).
  Fail loud: missing package/deb, sha256 mismatch, missing
  binary/lib, or non-arm64 binary stops the build.
  Firmware check now includes the e2fsprogs files.
- Init, all OFFLINE before mount:
  1. journal detect (superblock byte 1116)
  2. journal absent, or `e2fsck -p` rc>2 -> `e2fsck -D -y`
     (directory rehash + checksum repair)
  3. journal absent -> `tune2fs -j`, redetect
  4. `resize2fs` to full userdata partition
  5. mount `data=ordered,barrier=1,commit=5` with journal
     (plain/ro retry + loud verdicts kept from M5.61)
- Userdata extends full + df verify (no-space fix): after
  mount, init compares `df` total vs partition bytes, logs
  `OSCARO M5.62 df verify partition_bytes=... fs_bytes=...`,
  retries online resize2fs once if fs < 95% of partition,
  verdict `userdata full size OK` or loud ERROR. Same df
  verify in `oscaro-grow` (init + overlay parity).

First M5.62 boot on the damaged userdata runs the offline
`e2fsck -D -y` before systemd: expect a pause there, then
journal=1, full-size df (~117G total), no checksum spam.
Later boots: journal present -> `e2fsck -p` preen only.

## Recovery / test

PC:
  git pull
  bash scripts/build-and-flash.sh

Build log must show:
  M5.62 initramfs e2fsprogs offline fsck/journal/resize + df verify OK
  e2fsprogs arm64 in initramfs: e2fsck tune2fs resize2fs + libs
  firmware check OK: ... e2fsprogs ...
  LP synthetic test OK

Phone (root):
  dmesg | grep -iE "M5.62|EXT4-fs" | tail -n 40
  df -h /
  oscaro-grow
  oscaro-session plasma

Expect: `e2fsck -D -y rc=0/1`, `tune2fs -j rc=0`,
`offline resize2fs rc=0`, `journal=1`,
`mounted opts=rw,noatime,data=ordered,...`,
`df verify ... fs_bytes` near partition_bytes,
`userdata full size OK`, df total ~117G (not 8G),
no new `ext4_dirblock_csum_verify` lines, GUI up.

If still checksum errors after first boot, reboot once
(e2fsck -p path) and send:
  dmesg | grep -iE "M5.62|EXT4-fs" | tail -n 40
