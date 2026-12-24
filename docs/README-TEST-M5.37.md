# M5.37 test — WiFi restore (+ M5.36 zap race fix)

WiFi worked M3/M4: modem remoteproc + rmtfs -s starts
wlan_pd, ath10k_snoc WLFW -> wlan0. Later missing
(ath10k initcall only, no wlan0). Probe alone never
creates wlan0; modem wlan_pd does.

Changes:
- init waits up to 30s for wlan0 after modem start, logs
  remoteproc name/state + rmtfs/tqftp logs, retries modem
  start via remoteproc sysfs once, waits 30s more, logs
  "M5.37 wlan0 present=0/1" to kmsg.
- Rootfs modem daemons: separate oscaro-tqftpserv +
  oscaro-modem (rmtfs -r -P -s) services, Restart=always,
  no pgrep race (M5.35 single service could exit clean
  and never restart, modem/wlan_pd died after switch).
- oscaro-wifi helper installed by init (was rootfs-image
  only): oscaro-wifi scan | oscaro-wifi "SSID" "PASS".
- M5.36 zap-first + DRM rebind + llvmpipe fallback kept.

Build: git pull; bash scripts/build-and-flash.sh
Test:
ip link; ls /sys/class/net/
dmesg | grep -iE "M5.3[67]|remoteproc|wlfw|ath10k|zap|gpu hw"
systemctl status oscaro-modem oscaro-tqftpserv --no-pager
oscaro-wifi scan
Expect wlan0 present=1, scan lists networks, connect works.
Unproven: wlan0 return, zap timing, wake, Plasma.
