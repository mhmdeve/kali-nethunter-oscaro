# M5.49 test — GPU reboot: single VDDGX power-domain

## M5.48 verdict
Rebooted, no GUI (Hamza photo: init console, zap present,
GPU_OK=1, modem/wlan0 up, then reboot). The M5.48 GX+CX
two-domain vote made it worse than M5.47, not better.

## Root cause (exact, mainline genpd + OnePlus source)
Core rail is GX: downstream `blair.dtsi` `vdd-parent =
S8A_LEVEL`, `vdd = gpu_gx_gdsc`, `vddcx = gpu_cx_gdsc`
(M5.48, still correct). But genpd only registers the OPP
required-dev for a SINGLE power domain —
`drivers/pmdomain/core.c` `__genpd_dev_pm_attach()`:
"For a single PM domain the index of the required OPP
must be zero... In the multiple PM domains case, we need
platform code to specify the index." The msm/adreno
driver never attaches a power-domain list and never calls
`dev_pm_opp_set_config()` with required-dev indexes, so
with M5.48's two domains `dev_pm_opp_set_opp()` applied
required-opps to NEITHER GX nor CX: both rails stayed at
their floor votes while devfreq `initial_freq = fast_rate`
ran the core clock at max OPP. CP hang -> reboot.
M5.47 (single VDDCX) at least voted CX; M5.48 voted none.

## Fix
- DTS: GPU `power-domains = <&rpmpd SM6375_VDDGX>;`
  (single domain, genpd registers required-dev index 0,
  OPP votes GX to the pwrlevel corner: 266 low_svs /
  390 svs / 490 svs_plus / 650 nom / 700 nom_plus /
  770 nom_plus / 840 turbo / 900 turbo_no_cpr, blair
  exact). All 8 GPU OPP `required-opps` back to single.
- CX GDSC still enabled via gmu-wrapper `cxpd` attach by
  name; CX rail voted by dispcc/DPU consumers (display
  already proven). Downstream CX is GDSC-enable only,
  pwrlevel scaling is on the GX parent (S8A).
- Setup asserts fail-loud: single VDDGX present, two
  domains absent, duplicated required-opps absent
  (`M5.49 GPU single VDDGX vote OK`). VER m5.49.
Nothing else changed: GPU on default, zap/rebind/GPU_OK,
700 MHz gpucc entry, vendor SQE, pixman fallback,
`OSCARO_GPU=0` escape kept.

## Test
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `M5.49 GPU single VDDGX vote OK`,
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
fault / hangcheck, no reboot, renderer freedreno, scroll
fast, no flicker. Retest power lock->wake x3 and volume.
If it still hangs/reboots: `OSCARO_GPU=0 bash
scripts/build-and-flash.sh` restores M5.45 clean pixman,
send grep above + lockscreen photo.

Unproven until device test: freedreno render, fonts,
flicker, wake.
