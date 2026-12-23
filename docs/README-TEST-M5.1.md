# Oscar o M5.1 — dispcc halt_reg fix + simplefb fallback
M5 device: white screen, disp_cc_sleep_clk EBUSY probe -16, mdss deferred -110, no /dev/dri, touch ok irq149.
Root cause: mainline dispcc-sm6375.c disp_cc_sleep_clk (enable 0x5004, CLK_IS_CRITICAL)
and disp_cc_xo_clk (0x5008) missing .halt_reg (all other branches have it;
sm6350 dispcc:654-679 has halt_reg=enable_reg). clk_branch2 halt check read
regmap offset 0 (PLL) -> status stuck -> -EBUSY at critical-clk enable
(clk.c __clk_core_init, clk-branch.c:89). Dispcc probe died -> mdss deferred timeout.
Fix: halt_reg 0x5004/0x5008. OnePlusOSS blair.dtsi:1238-1249 dispcc
vdd_cx=S2E, clocks rpmcc XO + gcc gpll0_div (mainline binding adds phy byte/dsi).
Simplefb re-enabled: if mdss fails, console stays (not white); msm removes on takeover.
Flash boot_a+vendor_boot_a only, erase dtbo_a, vbmeta-disabled, set-active=a.
Userdata NOT reflashed, no Kali tar.
Test: photo, ls /dev/dri, dmesg|grep -iE 'disp_cc|msm|dsi|panel|adreno|ili7807'
Rollback M4.3 boot/vendor_boot.
Unproven: panel variant, mdss irq186, bias, PPS/DSC, GPU fw, touch protocol, Phosh.
