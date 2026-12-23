# M5.12 magenta fix (boot only, no Kali tar)
M5.11: magenta both pixman+gles2, white spinner, jerky loading.
DSC trace: OnePlusOSS panel dtsi:11 bpp=24, :12 color-order=rgb_swap_rgb
(binding mdss-dsi-panel.txt:287 = DSI_RGB_SWAP_RGB default, NO swap),
DSC 540x12/slice-per-pkt2/8bpc/8bpp/block-pred :284-290, PPS in
on-command :121-136 decoded = driver config (convert_rgb=1, chunk540).
DPU dpu_hw_dsc.c:71 programs convert_rgb<<1 from same config; PPS pack
from same struct -> encoder/decoder agree. Fbcon green cursor + white
spinner arc prove green channel through DSC/panel. Magenta is phoc
clear color: shell stuck at splash, no session env/OSK started.
Fix: session script (activation env, squeekboard, phosh foreground),
XDG_SESSION_DESKTOP/DESKTOP_SESSION=phosh. Kernel otherwise M5.11.
fastboot flash boot_a boot-oscaro-m5.12-7.2-oscaro-m5.12.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m5.12-7.2-oscaro-m5.12.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Test: photo GUI; ssh cat /var/log/oscaro-phosh.log
Rollback M5.11.
