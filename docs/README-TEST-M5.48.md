# M5.48 test — GPU hang + malformed fonts: GX rail vote

## M5.47 verdict
Per-process page tables fixed (no `No per-process page tables`),
zap loaded, GPU_OK=1, wlan0 associated. Then phoc first
submission hung: `adreno_idle timeout waiting to drain
ringbuffer 0 rptr/wptr = 0/C`, gpu fault `00C40001`, hangcheck
on phoc, fonts malformed on screen.

## Root cause (OnePlus source, no guessing)
Downstream `holi-gpu.dtsi` + `blair.dtsi` GPU regulators:
`vddcx = gpu_cx_gdsc`, `vdd = gpu_gx_gdsc`,
`vdd-parent = S8A_LEVEL` — the GPU core rail is GX (S8A),
scaled per pwrlevel (blair bins 0/190/177/148, max
900/900/840/700 MHz, initial pwrlevel = lowest 266 MHz).
Our DTS copied the sm6115 template `power-domains =
<&rpmpd SM6375_VDDCX>` only. sm6115 has no GX rpmpd domain;
sm6375 does (`SM6375_VDDGX`, gpucc votes it low_svs). So OPP
required-opps raised only CX; GX stayed at low_svs while
msm devfreq `initial_freq = fast_rate` ran the core clock at
max OPP (900/840/700 MHz) on a low_svs rail: CP never drains
(rptr stuck 0), garbled glyph rendering (malformed fonts).
GMU-less wrapper, zap, SQE, SMMU, clocks, OPP table and
speed-bin masks were re-checked against downstream and are
exact; no interconnect provider exists mainline for sm6375
and mem clocks are enabled, so that was not it.

## Fix
- DTS: GPU `power-domains = <&rpmpd SM6375_VDDGX>,
  <&rpmpd SM6375_VDDCX>`; every GPU OPP `required-opps`
  duplicated in the same order so dev_pm_opp votes both
  rails to the OPP corner. Setup asserts both, fail-loud
  (`M5.48 GPU VDDGX+VDDCX vote OK`).
- gpucc-sm6375 GX freq table had no 700 MHz entry (blair
  bin148 max OPP); setup adds exact
  `F(700000000, P_GPU_CC_PLL0_OUT_EVEN, 2, 0, 0)`,
  asserted (`gpucc-sm6375 M5.48 700MHz OK`), validated on a
  pristine copy before push.
- Init extracts exact vendor `a630_sqe.fw` alongside
  `a615_zap.*` (was linux-firmware copy in initramfs).
Nothing else changed: GPU on default, zap/rebind/GPU_OK,
pixman fallback, `OSCARO_GPU=0` escape kept.

## Test
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `M5.48 GPU VDDGX+VDDCX vote OK`,
`gpucc-sm6375 M5.48 700MHz OK`, `firmware check OK`,
`LP synthetic test OK`.
Then on phone (short log only):
```bash
uptime; ip link; ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "OSCARO M5.4|zap|erofs|gpu|adreno|per-process|ath10k|wlan0"
oscaro-wifi scan
grep -iE "renderer|pixman|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
cat /sys/kernel/debug/ili7807s/status
```
Expect: GUI up, fonts clean, no adreno_idle timeout / gpu
fault / hangcheck, renderer freedreno, scroll fast, no
flicker. Retest power lock->wake x3 and volume direction.
If it still hangs/reboots: `OSCARO_GPU=0 bash
scripts/build-and-flash.sh` restores M5.45 clean pixman,
send grep above + lockscreen photo.

Unproven until device test: freedreno render, fonts,
flicker, wake.
