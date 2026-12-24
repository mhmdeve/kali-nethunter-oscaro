# M5.42 test — M5.41 log audit + zap/GPU hardening

## M5.41 log verdict (pasted-text-eee72d4c.txt)
Log is truncated: 2579 lines ending at 14.889s, mid-initcall.
Init runs ~18s, so it contains NO OSCARO/zap/lp/wifi/phosh lines
and cannot verdict M5.41. Do not paste full `dmesg -w`; it
truncates before the useful part. Use the grep below instead.

## Audit fixes (check all first, then commit)
- Zap success now requires all split files non-empty
  (a615_zap.mdt+elf+b00+b01+b02, proprietary-files:1087-1091),
  not just .mdt existence. mdt alone cannot PIL-load.
- LP helper: geometry sanity (max_size/slots), header/tables and
  partition/extent/blockdev descriptor ranges bounds-checked.
  Extent entries were read unchecked vs tables_size (OOB read).
  Extent with target_source >= blockdev count now rejected.
- Init: lp log one kmsg record per line; losetup read-only (-r,
  super must never be written); mount/cp failures to kmsg.
- GPU rebind: unbind/bind rc logged; GPU_OK=1 only if card+render
  nodes exist after rebind and no new gpu hw init failure.
  Otherwise pixman fallback (phosh must still boot).

## Build + flash (Hamza, incremental)
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `firmware check OK` + `LP synthetic test OK`.

## Test (short log, not full dmesg)
```bash
ip link; ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "OSCARO M5.4|lp:|zap|gpu hw|gpu fault|ath10k|wlan0|GPU_OK|rebind"
oscaro-wifi scan
grep -iE "renderer|pixman|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
```
Expect lp: slot/part vendor lines, zap all split files present,
GPU_OK=1, freedreno. If GPU_OK=0, phosh must boot on pixman and
the grep above shows exactly which step failed.
Retest flicker + power wake x3.
Unproven until device test: zap load, GPU render, flicker, wake.
