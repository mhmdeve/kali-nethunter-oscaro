# M5.40 test — zap LP names/backup + GPU-absent render block

## M5.39 log verdict
WiFi associated, touch/display ok. Zap still -2: `LP vendor extent
not found`, GPU_OK=0. Helper stderr went to console only, so dmesg
hid the cause. Then loading died/reboot: phoc pixman still opened
render node -> adreno_load_gpu -2, gpu fault iova=0, hangcheck.

## Fix
- LP helper: accept `vendor`/`vendor_a`/`vendor_b`, scan backup
  metadata slots too, log every partition name.
- init: LP helper log copied to kmsg (`OSCARO M5.40 lp: ...`).
- GPU absent: renderD128 blocked (udev MODE=0000 + chmod), pixman
  + llvmpipe forced incl. MESA_LOADER_DRIVER_OVERRIDE. Phosh must
  boot clean like M5.32, no fault, no reboot. GPU returns only
  when zap extract rc=0 and GPU_OK=1.

## Build + flash (Hamza, incremental)
```bash
git pull
bash scripts/build-and-flash.sh
```
## Test
```bash
ip link; ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "M5.40|lp:|zap|gpu hw|gpu fault|ath10k|wlan0"
oscaro-wifi scan
grep -iE "renderer|pixman|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
```
Expect either zap rc=0/GPU_OK=1/freedreno, or clean pixman phosh
with lp: lines showing partition names. Retest flicker + wake x3.
Unproven until device test: zap load, GPU render, flicker, wake.
