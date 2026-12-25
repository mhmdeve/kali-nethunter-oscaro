# M5.80 test

Kali boot animation: Plymouth theme `oscaro` (dark,
KALI wordmark, NetHunter Pro subtitle, progress bar).
Custom busybox initramfs has no plymouth binary, so
splash starts under systemd from the rootfs; fbcon
logs show before that (no `quiet`, logs stay visible).
Theme/conf/helpers rewritten every boot (init+overlay).
Fallback: plymouth missing/failing = plain boot, GUI
untouched (no Requires, 10s service timeouts, quit
ordered Before phosh so phoc gets DRM master).

```bash
git pull
bash scripts/build-and-flash.sh
# phone root, once (needs Wi-Fi):
oscaro-plymouth-install
reboot
# expect: KALI boot animation, then Phosh home
oscaro-plymouth status
cat /var/log/oscaro-plymouth.log
```

Battery was 2% at request time: charge first, test
after charge. Device-unproven until flashed.
