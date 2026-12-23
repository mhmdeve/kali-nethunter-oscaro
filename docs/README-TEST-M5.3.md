# Oscar o M5.3 — CX/MX opp votes for DSI PHY + dispcc PLL, GPU fw
M5.2 device: card1-DSI-1 renderD128 msm fb0, gpu/dsi bound.
Fail: DSI PLL lock status=0, Lucid PLL latch failed, panel DCS
ff780706 -22, a630_sqe.fw -2, adreno vdd/vddcx dummy, dsi_err 5.
Trace (OnePlusOSS first):
- Panel DCS format CORRECT: panel dtsi on-cmd dtype 0x39 DCS long
  (FF 78 07 06), 0x15 short-param, 0x05 short; LP mode state.
  -22 = msm host !power_on (dsi_host.c transfer) because bridge
  power_on failed at phy_enable/PLL. Fix PLL, DCS follows.
- PHY vdda-0p9=<&S1E_LEVEL> SVS_L1..TURBO_L1 blair-sde.dtsi:22,29-32
  (S1E=MX). Mainline 6375 phy cfg: no regulator_data. Added phy
  power-domains=<&rpmpd SM6375_VDDMX> required-opps=svs_plus.
- dispcc vdd_cx=<&S2E_LEVEL> blair.dtsi:1242 (S2E=CX). Added dispcc
  power-domains=<&rpmpd SM6375_VDDCX> required-opps=low_svs
  (qcom_cc genpd attach). Lucid latch = disp_cc_pll0 alpha PLL.
- GPU vddcx=gpu_cx_gdsc vdd=gpu_gx_gdsc holi-gpu.dtsi:33-34,
  vdd-parent S8A blair.dtsi:3422: GDSCs are power-domains in
  mainline (gmu cx/gx + gpucc VDDGX), no regulator to supply;
  dummy vdd/vddcx cosmetic, same as sm6115 template. Unchanged.
- a630_sqe.fw embedded initramfs lib/firmware/qcom/ (linux-firmware).
  a615_zap NOT in linux-firmware (signed): init copies a615_zap.*
  from phone modem vfat image/ to lib/firmware/qcom/ at boot.
Flash boot_a+vendor_boot_a only, erase dtbo_a, vbmeta-disabled,
set-active=a. Userdata NOT reflashed, no Kali tar.
Test: photo, ls /sys/class/drm, dmesg|grep -iE 'pll|msm|dsi|panel|adreno|sqe|zap'
Rollback M4.3. Unproven: PLL lock, panel/bias, PPS/DSC, zap copy, Phosh.
