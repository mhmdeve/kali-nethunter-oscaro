#!/bin/sh
# Run inside Kali as root: Phosh SIGHUP (capsh/chvt/TTYVHangup) +
# oscaro-watchdog petter busy-loop fix. Idempotent.
set -e
[ "$(date +%Y)" -lt 2025 ] && date -s "2026-12-23 17:50:00" || true
systemctl enable systemd-timesyncd 2>/dev/null || true
# systemd RuntimeWatchdogSec owns /dev/watchdog; petter loops busy.
systemctl disable --now oscaro-watchdog.service 2>/dev/null || true
mkdir -p /etc/systemd/system/phosh.service.d /etc/systemd/system.conf.d
cat > /etc/systemd/system/phosh.service.d/oscaro.conf <<'EOC'
[Unit]
After=seatd.service systemd-user-sessions.service
Wants=seatd.service
StartLimitIntervalSec=120
StartLimitBurst=3

[Service]
User=kali
# Packaged unit: capsh wrapper + ExecStartPost chvt 7 + TTYVHangup=yes
# -> phosh-session killed by SIGHUP instantly on device (M5.4 full).
# Direct start, no chvt, no vhangup.
ExecStart=
ExecStart=/usr/bin/phosh-session
ExecStartPost=
TTYPath=/dev/tty7
TTYReset=no
TTYVHangup=no
TTYVTDisallocate=no
StandardInput=tty
StandardOutput=journal
StandardError=journal
PAMName=login
Environment=LIBSEAT_BACKEND=seatd
Environment=WLR_RENDERER=pixman
Environment=WLR_RENDERER_ALLOW_SOFTWARE=1
Environment=WLR_NO_HARDWARE_CURSORS=1
Environment=LIBGL_ALWAYS_SOFTWARE=1
Environment=GALLIUM_DRIVER=llvmpipe
Environment=MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
Environment=__GLX_VENDOR_LIBRARY_NAME=mesa
Environment=XDG_SESSION_TYPE=wayland
Environment=XDG_CURRENT_DESKTOP=Phosh:GNOME
Restart=on-failure
RestartSec=5
EOC
printf '[Manager]\nRuntimeWatchdogSec=15\nRebootWatchdogSec=2min\n' > /etc/systemd/system.conf.d/oscaro.conf
cat > /usr/local/sbin/oscaro-wifi <<'EOC'
#!/bin/sh
set -e
[ $# -eq 0 ] && exec nmcli dev wifi list
[ $# -eq 2 ] || { echo 'usage: oscaro-wifi "SSID" "PASSWORD"'; exit 2; }
ip link set wlan0 up 2>/dev/null || true
systemctl start NetworkManager 2>/dev/null || true; sleep 2
nmcli dev wifi connect "$1" password "$2" ifname wlan0
EOC
chmod +x /usr/local/sbin/oscaro-wifi
systemctl daemon-reload
systemctl restart phosh.service || true
echo "Fixed. Persistent Wi-Fi: oscaro-wifi \"SSID\" \"PASSWORD\""
