# M5.45 test — GPU disabled in DT by default (fault storm fix)

## M5.44 log verdict (pasted-text-3/4, identical files)
GPU_ENABLE=0, renderD128 blocked, wlan0 present=1, modem running,
touch/display ok. But at 24.7s phoc/GTK opened card1 anyway:
zap -2, gpu hw init failed, then gpu fault iova=8000 +
hangcheck storm (107 faults by 27.8s, log truncated there).
MODE=0000 + pixman does NOT stop card1 open / GPU submission.
M5.44 LP offset fix was not tested (GPU_ENABLE=0 skips extract).

## Fix
GPU + GMU-wrapper `status="disabled"` in DTS by default — the
proven clean M5.32 state, no zap request, no fault storm.
GPU test is now one build flag, no manual CMDLINE edit:
```bash
OSCARO_GPU=1 bash scripts/build-and-flash.sh
```
That flips gpu+gmu to okay in the kernel-tree DTS copy and adds
`oscaro.gpu=1` to cmdline (zap extract + rebind). Setup asserts
the DT gate every build and normalizes it, so a GPU build cannot
leak into a default build. Build log: `M5.45 GPU DT status=...`.

## Test default first
```bash
git pull
bash scripts/build-and-flash.sh
```
Leave lockscreen 5 min, then short log only (dmesg -w truncates):
```bash
uptime; ip link; ls -l /dev/dri
dmesg | grep -iE "OSCARO M5.4|zap|gpu|ath10k|wlan0"
oscaro-wifi scan
```
Expect: no zap/gpu fault lines at all, wlan0, pixman phosh,
no reboot. Retest flicker + power wake x3.
Then GPU step: `OSCARO_GPU=1 bash scripts/build-and-flash.sh`
Expect erofs mount ok, zap split files, GPU_OK=1, freedreno.
