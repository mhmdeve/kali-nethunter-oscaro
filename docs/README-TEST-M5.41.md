# M5.41 test — LP metadata offset exact + build firmware fail-loud

## M5.40 log verdict
Geometry ok (`max_size=65536 slots=3`) but no slot/part lines:
header magic failed at every probed offset, vendor not found,
zap -2, GPU_OK=0, WiFi/touch/display ok.

## Root cause (AOSP liblp utility.cpp exact)
Super layout: reserved 4096, primary geometry @4096, **backup
geometry @8192**, primary metadata **@12288+slot*max_size**,
backup metadata @12288+slots*max_size+slot*max_size.
Helper probed 8192 (backup geometry) and end-of-super. Fixed;
helper now logs `slot N off=... no header magic` if it ever
misses again.

## Build firmware check (fail loud)
setup-and-build.sh now exits 1 before packaging if any required
initramfs firmware is missing/empty (a630_sqe, ath10k board/fw,
qca crbtfw/crnv, regulatory.db/.p7s, touch AB258, rmtfs,
tqftpserv, oscaro-lp-vendor). Zap is device-signed in vendor
(runtime extract, never in git), so build instead host-compiles
oscaro-lp-vendor and runs it on a synthetic super with exact
AOSP layout; wrong extent = build fails. Expect in build log:
`firmware check OK: ...` and `LP synthetic test OK: ...`.

## Build + flash (Hamza, incremental)
```bash
git pull
bash scripts/build-and-flash.sh
```
## Test
```bash
ip link; ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "M5.41|lp:|zap|gpu hw|gpu fault|ath10k|wlan0"
oscaro-wifi scan
grep -iE "renderer|pixman|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
```
Expect lp: slot/part vendor_b lines, zap rc=0, GPU_OK=1,
freedreno renderer. Retest flicker + power wake x3.
Unproven until device test: zap load, GPU render, flicker, wake.
