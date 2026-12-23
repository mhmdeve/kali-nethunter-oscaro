# M5.13 session-script fix (boot only, no Kali tar)
M5.12: phoc CRITICAL Failed to execute /usr/local/sbin/oscaro-phosh-session
(No such file). Root cause: M5.12 init wrote only oscaro-phosh-debug;
the session script was written at runtime BY oscaro-phosh-debug running
as user kali, who cannot write /usr/local/sbin -> silently missing.
Fix: init (root) now writes BOTH oscaro-phosh-debug and
oscaro-phosh-session into rootfs, chmod 755 both, sh -n both, ls -l
verify, "session executable OK" into /var/log/oscaro-phosh.log, sync.
Debug script no longer writes session; it ls -l verifies before phoc.
Simulated init patch on fake root: both 755, syntax OK.
Kernel otherwise M5.12 (7.2.0-oscaro-m5.13, 0 warnings).
fastboot flash boot_a boot-oscaro-m5.13-7.2-oscaro-m5.13.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m5.13-7.2-oscaro-m5.13.img
fastboot erase dtbo_a
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot --set-active=a
fastboot reboot
Test: photo GUI; ssh ls -l /usr/local/sbin/oscaro-phosh-*;
cat /var/log/oscaro-phosh.log (expect session executable OK + session start)
Rollback M5.12.
