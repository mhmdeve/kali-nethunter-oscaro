# M5.51 test — userdata auto-expand to full 125 GB

Hamza: apt install hit `mandb: No space left on device`
while phone has 125 GB. Correct guess: userdata fs never
expanded. Image shipped 8G ext4 on the 125G userdata
partition; `resize2fs` was manual-only (flash.sh hint),
never automated in init or systemd.

## Immediate fix, no reflash (phone, root)
```bash
resize2fs /dev/disk/by-partlabel/userdata
df -h /
apt clean
```
Online grow on mounted root, safe, seconds. Then rerun
the apt install that ran out of space.

## Permanent fix (this commit)
- Initramfs init, every boot after mounting userdata:
  online `resize2fs` from the rootfs itself via chroot
  with /dev+/proc bound (so it sees the mounted fs and
  grows online, never offline). Logs df before/after +
  `OSCARO M5.51 resize2fs rc=`. No-op once full,
  failure never blocks boot.
- Fallback: `oscaro-grow-rootfs.service` oneshot +
  `oscaro-grow` helper written every boot (init + overlay
  parity), in case initramfs grow is skipped.
- Setup asserts `M5.51 userdata grow OK`, fail-loud.

## Build (PC)
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `M5.51 userdata grow OK`,
`M5.50 BT swctrl+S5A OK`, `firmware check OK`,
`LP synthetic test OK`.

## Test (phone)
```bash
df -h /
oscaro-grow
dmesg | grep -iE "M5.51|resize2fs"
systemctl status oscaro-grow-rootfs --no-pager
```
Expect `/` ~117G total (125G partition minus metadata),
not 8G. Reboot once more: grow is no-op, df unchanged.
