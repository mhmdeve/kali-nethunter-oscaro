# M5.47 test — GPU IOMMU per-process page tables

## M5.46 verdict
Zap finally loaded: vendor erofs mounted, all `a615_zap.*` split
files present, `zap extract rc=0`, `GPU_OK=1`, wlan0 present,
phoc opened the GPU and zap.mdt loaded from the new location.
Then: `No per-process page tables` (msm_iommu.c:524, phoc
get_param -> create_private_vm) and reboot / no GUI.

## Root cause
Upstream `sm6375.dtsi` adreno_smmu compatible is only
`"qcom,sm6375-smmu-v2", "qcom,smmu-v2"` — missing
`"qcom,adreno-smmu"` that every other SoC carries (sm6350:
`"qcom,sm6350-smmu-v2", "qcom,adreno-smmu", "qcom,smmu-v2"`;
sm6115, same GPU addresses + GMU wrapper, likewise).
`qcom_smmu_create()` (arm-smmu-qcom.c) selects the adreno impl
only when that compatible is present; without it the generic
impl runs, `qcom_adreno_smmu_init_context()` never installs the
TTBR1 split-pagetable priv callbacks, and per-process VM
creation fails `-ENODEV`.
Downstream `msm-arm-smmu-holi.dtsi` kgsl_smmu@5940000 confirms
reg/IRQs/clock/GDSC are already exact upstream — only the
compatible was missing.

## Fix
Board DTS `&adreno_smmu` compatible override adding
`"qcom,adreno-smmu"`. Setup asserts it in the installed DTS
every build (`M5.47 adreno-smmu compatible OK`, fail-loud).
Nothing else changed: GPU on by default, zap extract, rebind,
GPU_OK gate, pixman fallback, `OSCARO_GPU=0` escape all kept.

## Test
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `M5.47 adreno-smmu compatible OK`,
`firmware check OK`, `LP synthetic test OK`.
Then on phone (short log only):
```bash
uptime; ip link; ls -l /dev/dri /etc/oscaro-gpu-ok
dmesg | grep -iE "OSCARO M5.4|zap|erofs|gpu|adreno|per-process|ath10k|wlan0"
oscaro-wifi scan
grep -iE "renderer|pixman|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
```
Expect: no `No per-process page tables`, no gpu fault storm,
GUI up, renderer Adreno/freedreno, scroll fast, no flicker.
Retest power lock->wake x3 and volume.
If it still reboots: `OSCARO_GPU=0 bash
scripts/build-and-flash.sh` restores M5.45, send grep above.

Unproven until device test: per-process VM, freedreno render
speed/flicker, wake.
