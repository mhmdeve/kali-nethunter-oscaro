# M5.11 GUI color fix (boot only, no Kali tar)
M5.10: GUI stays, full-width, pink/magenta loading + spinner.
Trace: OnePlusOSS panel dtsi:11 bpp=24, :12 color-order=rgb_swap_rgb,
DSC 540x12/2pkt/8bpc/8bpp :284-290 — panel/DSC format correct, driver
MIPI_DSI_FMT_RGB888 matches. Fbcon white/orange/blue text correct on
same XR24 plane+DSC, so green channel works through panel path.
Magenta = green missing in phoc buffer only -> pixman renderer format
bug. Fix: WLR_RENDERER=gles2 (llvmpipe software GLES) in phosh wrapper.
Also dropped drm.debug=0x1e + initcall_debug cmdline spam.
fastboot flash boot_a boot-oscaro-m5.11-7.2-oscaro-m5.11.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m5.11-7.2-oscaro-m5.11.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Test: photo GUI color; ssh cat /var/log/oscaro-phosh.log
Rollback M5.10.
