# M5.38 test — busybox applets cp/tee/touch/chmod/rm not found

## Root cause (M5.37 photos)
`cp: not found`, `tee: not found`, `touch: not found` in init.
Busybox defconfig compiles the applets in, but the initramfs assembly
only symlinked a hardcoded applet list into `/bin` — and that list
missed `cp tee touch chmod rm mv chown` etc. So modem firmware copy,
zap copy, udhcpd leases and every `tee /dev/kmsg` log silently failed:
modem.mdt never landed, remoteproc boot -2, no wlan0, zap -2.

## Fix
- `initramfs/init`: `/bin/busybox --install -s /bin` first thing —
  installs every compiled applet, immune to list omissions.
- `scripts/setup-and-build.sh`: applet list completed (140), required
  symlinks asserted (fail loud), CP/TEE/TOUCH/CHMOD/CHOWN/RM/MV/RMDIR/
  INSTALL forced `=y` on busybox rebuild.
- `scripts/build-initramfs.sh`: same completed list.
- Version bumped to m5.38. No kernel/display/touch change.

## Build + flash (Hamza, incremental)
```bash
git pull
bash scripts/build-and-flash.sh
```

## Test
Boot log must show NO `not found` lines. Then:
```bash
ip link
ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "M5.3[678]|remoteproc|wlfw|ath10k|zap|gpu hw|not found"
oscaro-wifi scan
grep -iE "renderer|adreno|llvmpipe|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
```
Expect: modem firmware copied, wlan0 present, zap extracted early,
phosh up (freedreno if GPU_OK=1, llvmpipe fallback otherwise).
Also retest: scroll flicker, power lock→wait→wake ×3.

Unproven until device test: all of the above.
