# Oscar o M5.5 — DSC slice-per-pkt=2, narrow-strip fix
M5.4 device: display visible, fbcon squeezed into narrow left strip.
Root cause trace: OnePlusOSS panel dtsi qcom,mdss-dsc-slice-per-pkt=<2>
(slice 540x12, pic 1080x2412, chunk 540, PPS exact, bitclk 1.107Gbps
= downstream dyn-clk). Mainline msm DSI hard-coded slice_per_pkt=1:
540-byte packets, 2 pkt/line. Panel expects 1080-byte packet with
both slices, 1 pkt/line. M5.5 implements slice_per_pkt in
mipi_dsi_device + msm host; panel sets 2.
Also included: fix-gui-m5.4.sh (Phosh TTYVHangup=no override +
watchdog petter disable) — scp to phone, sh fix-gui-m5.4.sh.
Flash boot_a+vendor_boot_a only, erase dtbo_a, vbmeta-disabled,
set-active=a. Userdata NOT reflashed, no Kali tar.
Test: photo screen (full-width text?), ls /sys/class/drm,
dmesg|grep -iE 'pll|msm|dsi|panel|adreno|zap|lucid'
Rollback M5.4/M4.3. Unproven: full-width scanout, Phosh GUI, touch.
