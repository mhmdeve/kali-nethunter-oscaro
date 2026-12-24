# M5.43 test — reboot before/at init (M5.41 log)

## What the M5.41 log actually shows
`dmesg -w` was run from a root shell, so that boot DID reach rootfs.
Output is a replay from t=0 and stops at 14.889s mid-initcall
(2579 lines) because Hamza says the phone rebooted during it.
Build #45 was 13:48, log sent 13:50 — reboot ~1-2 min after power-on.
No panic/oops/GPU line is in the captured part, so cause is unproven.

## Prime suspect + A/B gate
M5.41 was the first build where the LP metadata offset fix could
actually extract zap. First-ever zap load / Adreno hw init / msm
rebind is the prime reboot suspect (M5.39 loading died+reboot was
GPU fault/hangcheck; M5.40 zap-absent + pixman was stable).
- GPU OFF by default now: no zap extract, no msm rebind, GPU absent,
  renderD128 blocked, pixman phosh (proven M5.32/M5.40 path).
- Enable GPU test: add `oscaro.gpu=1` to CMDLINE in
  scripts/setup-and-build.sh, rebuild. One word, no other change.
- If default M5.43 still reboots, GPU is exonerated.

## Other fixes
- No `initcall_debug`, `loglevel=7` (was 8+ignore_loglevel): printk
  flood made boot ~18s to init and dmesg unpasteable. Vendor_boot
  cmdline now empty (ABL concatenates DTS+boot+vendor; M5.41 log
  had the cmdline three times).
- Watchdog petter: `/dev/watchdog0` fallback (devtmpfs name; old
  code only tried `/dev/watchdog` and exited silently), ping `1`
  not `V` (V = magic-close, watchdog_dev.c), V only on stop, logged.
  qcom-wdt default timeout 30s, pet every 5s.
- Init dumps previous-boot pstore (ramoops) to kmsg first, so a
  reboot leaves a retrievable reason next boot.

## Build + flash (Hamza, incremental)
```bash
git pull
bash scripts/build-and-flash.sh
```

## Test
Leave it on the lockscreen 5 minutes (past the ~2 min reboot point),
then:
```bash
uptime; ip link; ls -l /dev/dri
dmesg | grep -iE "OSCARO M5.43|pstore|watchdog|zap|gpu|ath10k|wlan0"
oscaro-wifi scan
```
Expect: no reboot, `GPU_ENABLE=0`, watchdog petting line, wlan0,
pixman phosh, normal colors, touch works. Retest power wake x3.
If it reboots again: boot once more and send the pstore grep above
(it now contains the previous boot's tail).
Unproven until device test: reboot fixed, wake, flicker (GPU off).
