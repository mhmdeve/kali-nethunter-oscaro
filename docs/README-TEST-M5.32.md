# M5.32 test — pink root cause + wake unwind

## Device evidence (M5.31)
Touch works, display visible but same pink. Power lock
does not wake.

## Pink: phoc debug overlay, not panel/DSC
`PHOC_DEBUG=all` was set in the phosh wrapper
(initramfs/init + scripts/apply-rootfs-overlay.sh, since
M5.8). phoc `damage-tracking` debug draws translucent
magenta {0.5,0,0.5,alpha<=0.8} over damaged regions,
fading 250ms; `all` also enables `damage-whole`
(full-screen damage every frame). Flat pink + flickering
real-color detail boxes + white text = exactly that.
Pink survived every panel sequence/PPS/renderer change
because none touch the overlay. Panel/DSC traced exact
vs official (540x12, slice-per-pkt 2, convert_rgb=1,
rgb_swap_rgb, vendor PPS byte-identical); fbcon colors
were correct pre-phoc.

Fix: remove `PHOC_DEBUG=all` both copies. Keep
WLR_DEBUG/G_MESSAGES_DEBUG (log only). Standard-82
sequence kept. Color-bars not needed unless pink
survives this.

## Wake
Key/logind path traced correct (PON wakeup-source,
logind ignore, phoc DPMS blank). Deterministic defect
fixed: panel prepare error path (DCS accum_err) reset
panel/bias/rails but never unwound early-hook touch
(running/vcc_enabled stayed set, next wake hook no-op,
unrecoverable). Now `ili7807s_touch_unload_fw()` unwinds
on prepare failure; prepare/unprepare completion logs
added to discriminate next capture.

Validated: panel+touch objects compile W=1 zero
warnings (LLVM, local 7.2), bash -n setup, sh -n init.
No full build here, Hamza builds.

## Build
```bash
git pull
bash scripts/build-and-flash.sh
```

## Test
Lockscreen photo (expect normal colors, no flicker),
slide-up unlock, power lock -> power wake, volume, and:
```bash
dmesg | grep -iE "ili7807s|prepare|unprepare|TP_LOAD_FW|ESD|pll|dsi_err"
cat /sys/kernel/debug/ili7807s/status
```
If wake still fails, capture after lock+10s+power+10s:
```bash
dmesg | grep -iE "ili7807s|prepare|TP_LOAD_FW|ESD|pll|dsi_err|suspend|resume"
journalctl -b --no-pager | grep -iE "suspend|logind|phoc|phosh" | tail -n 60
tail -n 80 /var/log/oscaro-phosh.log
```
No second "prepare (wake) start" = phoc/key/suspend;
prepare without "done" = DCS/touch hook; done + black
= host enable/backlight.

Unproven until device test: colors, wake.
