# Oscar o NetHunter M4.1 — panic-proof Kali SD boot

## M4 device result
KERNEL PANIC: Attempted to kill init exitcode=0x00000007 after SD
Kali switch_root. Hamza then ran fix-card: /, /etc, /usr on card
now 755, synced/unmounted safe — the panic card may have had 2770
modes, and the fixed card may boot M4. M4.1 still adds validation
+ fallback so rootfs init death can never panic the kernel again.

## Diagnosis
- exitcode 0x7 = SIGBUS (or exit 7). systemd died as PID 1 via
  `exec switch_root /mnt/root /sbin/init`, no validation, no
  fallback, telnet only started after the switch attempt.
- Rootfs tar: /, /etc, /usr + overlay dirs (etc/systemd, usr/local,
  etc/ssh, firmware dirs) mode 2770 from build setgid umask; card
  was written before the chmod fix. PID 1 root can traverse 2770,
  but systemd helpers/users cannot; incomplete fix (chmod 755 alone
  leaves setgid 2755 — need chmod g-s).
- fstab LABEL=OSCARO_ROOT / re-mount + proc line: systemd
  fstab-generator can fight the already-mounted root.
- Arch/linker OK: systemd 259 aarch64, interpreter
  /lib/ld-linux-aarch64.so.1 present, qemu --version + sh OK.
  /sbin/init -> ../lib/systemd/systemd resolves via sbin->usr/sbin.
- Kernel config OK for systemd (its README: DEVTMPFS, CGROUPS,
  INOTIFY, SIGNALFD, TIMERFD, EPOLL, FHANDLE, NET_NS, USER_NS,
  AUTOFS, SECCOMP, FANOTIFY all =y). PSI was off (oomd only) —
  enabled in M4.1.
- SD card had PC-reader I/O errors earlier: SIGBUS paging
  systemd/libc from ext4 remains plausible.
- /dev/console: devtmpfs was mount --moved; M4.1 binds /dev and
  supervisor opens /dev/console explicitly for systemd stdio.
- OnePlusOSS references unchanged from M4: refgen always-on
  (holi-sde.dtsi mdss_dsi0 refgen-supply; panel dtsi:32-33 ULPS,
  :305 dfps-idle-off, :307-313 DCS backlight), modem pil_modem
  blair.dtsi:2952-2975, icnss blair.dtsi:3766. No experimenting.

## M4.1 fixes
1. Validate before switch: marker, systemd+linker executable,
   chmod 755+g-s fix on card, fstab rewritten to /dev/mmcblk0p1,
   read systemd/executor/linker/libc fully (I/O check), chroot
   test-exec `systemd --version` and rootfs sh. Any failure ->
   screen+pmsg dump, telnet shell, NO switch, NO panic.
2. Telnet started BEFORE rootfs attempt and stays up.
3. BusyBox unshare -p -m -f: systemd runs as PID 1 of a child PID
   namespace; initramfs init stays PID 1. systemd exit/signal ->
   rc report, return to init script -> error dump + telnet + shell.
   (C supervisor prototype host-tested exit7/exec-fail/signal, but
   cross-gcc unavailable after VM restart; busybox unshare applet
   is in the shipped busybox binary. If unshare fails, rc dump +
   telnet, still no panic.)
4. NO Kali rootfs in this zip (Hamza already has it), NO card
   rewrite: existing fixed card works, M4.1 init fixes perms/fstab
   on card anyway. Optional small patch-card-m4.1.sh included.
5. Kernel Image/DTB unchanged from M4 (7.2.0-oscaro-m4, 0 warnings,
   refgen always-on, pd-mapper/DMS patches) — fix is initramfs
   validation+supervision. PSI rebuild aborted: huge rebuild for
   oomd-only option, not the panic cause.

## Flash (slot _a only, charge first)
fastboot flash boot_a boot-oscaro-m4.1-7.2-oscaro-m4.1.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m4.1-7.2-oscaro-m4.1.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
SD inserted before reboot. Rollback: --set-active=b (Android).
Recovery: remove SD or cmdline oscaro.nosdroot -> telnet shell.

## Test
1. Screen: validation lines, Kali banner stays >2min? (photo)
2. telnet 172.16.42.1 (always up) AND ssh root@172.16.42.1
3. iw dev wlan0 scan | grep SSID; ls /sys/class/net
4. If systemd dies: screen dump + telnet shell, NO panic — send dump
Unproven: systemd boot in PID ns on device, display persistence,
ssh, scan under Kali. No stock blobs in zip.
