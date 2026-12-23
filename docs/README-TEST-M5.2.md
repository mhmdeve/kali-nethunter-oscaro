# Oscar o M5.2 — GPU OPP/wrapper + DSI vdda + dispcc DIV parent
M5.1 device: card0=simpledrm only, white then black, DSI PLL lock
failed status=0, msm_dsi vdda dummy, adreno no OPP table, adev
bind -19, no card0-DSI-1. OnePlusOSS trace (file:line):
- GPU OPP blair.dtsi:3441-3520 bin0 900/840/770/650/490/390/266
  TURBO_L1/TURBO/NOM_L1/NOM/SVS_L1/SVS/LOW_SVS; :3531 bin190
  same, :3621 bin177 max840. Our DTS had NO opp table/clocks.
- holi-gpu.dtsi:12-19 a619-holi regs incl gmu_wrapper
  596a000/30000, :20 irq177, :23-31 clocks, :39 speed_bin.
  A619_holi GMU-less: gmu node -> adreno-gmu-wrapper,
  catalog patch a6xx_gmuwrapper_funcs, no a619_gmu.bin.
- qfprom blair.dtsi:3265-3280 @1b40000/7000 speed_bin@6015.
- DSI vdda blair-sde.dtsi:4 vdda-1p2=<&L4A> overrides
  holi-sde:133 L22A; L4A=pm6125_l4 (holi-regulators-pm6125:474)
  1.2V/21.8mA holi-sde-common:187-194. Added vdda-supply.
- dispcc blair.dtsi:1238-1245 clocks XO+GCC_DISP_GPLL0_DIV
  (ours was non-DIV gate parent). Fixed to DIV.
- mdss irq186 kept: holi-sde-common:18 (binding ex 83 wrong).
Flash boot_a+vendor_boot_a only, erase dtbo_a, vbmeta-disabled,
set-active=a. Userdata NOT reflashed, no Kali tar.
Test: photo, ls /dev/dri, ls /sys/class/drm,
dmesg|grep -iE 'disp_cc|msm|dsi|panel|adreno|ili7807|gpu'
Rollback M4.3 boot/vendor_boot.
Unproven: PLL lock, panel variant, bias, PPS/DSC, GPU fw
(a630_sqe/a615_zap via rootfs), touch protocol, Phosh.
