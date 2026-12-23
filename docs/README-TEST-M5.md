# Oscar o M5 — GUI/panel/touch/GPU (partial, honest)
M4.3 Kali booted userdata, wifi+internet proven.
M5: DRM_MSM DPU/DSI + new panel-ilitek-ili7807s driver (OnePlusOSS
panel dtsi:5-21,24,44-55,163-244,284-313,315-317 verbatim DCS/DSC),
mdss/dsi/phy/dispcc nodes (holi/blair-sde, blair.dtsi:1238-1249),
simplefb disabled (msm takeover), GPU/GMU enabled (firmware in rootfs),
touch SPI driver bring-up only: protocol unknown (downstream tp absent),
raw capture debugfs, NO touch events yet. Phosh via install script.
Flash boot_a+vendor_boot_a only, erase dtbo_a, vbmeta-disabled, set-active=a.
Userdata NOT reflashed. Then ssh: sh install-phosh-m5.sh --yes; reboot.
Test: DRM console/photo, ls /dev/dri, dmesg|grep -iE 'msm|dsi|panel|adreno|ili7807',
touch debugfs irq_count, Phosh screen.
Rollback M4.3 boot/vendor_boot if black (telnet fallback should stay).
Unproven: panel variant, mdss irq186, bias rails, PPS/DSC, GPU fw, touch protocol, Phosh.
