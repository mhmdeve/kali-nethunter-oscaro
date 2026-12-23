# M5.9 DSC soft-slice + phosh override verify (boot only, no Kali tar)
M5.8: GPU off no reboot, squeezed narrow, plane1080x2412 XR24 atomic ok,
pclk184.5M byte138M PLL1.107G (DSC-adjusted correct), phoc exits, no phosh log.
Fix: downstream exact DSC slice540x12 count2 chunk540 slice-per-pkt2 (was
1080x1), DPU MULTIPLEX when slice_count>num_dsc (soft slices, 1 DSC block),
init override-verify cat + graphical.target.wants symlink + log marker.
fastboot flash boot_a boot-oscaro-m5.9-7.2-oscaro-m5.9.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m5.9-7.2-oscaro-m5.9.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Test: photo GUI/full-width; ssh cat /var/log/oscaro-phosh.log; systemctl status phosh
Rollback M5.8.
