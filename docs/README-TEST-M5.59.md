# M5.59 powerdevil xcb crash loop + plasma log

Hamza journal: plasma-powerdevil.service restart counter 94,
qt.qpa.xcb "could not connect to display", Qt platform plugin
xcb failed, ABRT every ~3s. Also /var/log/oscaro-plasma.log
did not exist.

Root causes:
- Powerdevil autostarts via default.target.wants at
  user-manager start, before any compositor. No
  QT_QPA_PLATFORM set, Qt defaults to xcb, no X display,
  abort. Restart=on-failure RestartSec=2, no start limit:
  crash loop forever, also under Phosh.
- Wayland is not the fix for the autostart timing: the
  socket does not exist yet when the user manager starts,
  and Phosh uses a different socket name. Brightness/power
  via D-Bus + sysfs needs no display at all.
- Plasma log: kali cannot create files in root-owned
  /var/log, so the session `exec >>` redirect failed and
  no log was ever created.

Fix (init + overlay parity, every boot):
- plasma-powerdevil.service.d/oscaro.conf drop-in now:
  Environment=QT_QPA_PLATFORM=offscreen,
  Environment=XDG_RUNTIME_DIR=/run/user/1000,
  RestartSec=10, [Unit] StartLimitIntervalSec=300
  StartLimitBurst=5 (plus M5.58 timeouts).
- /var/log/oscaro-plasma.log and oscaro-phosh.log
  pre-created touch + chmod 666 every boot; plasma session
  also falls back to ~/oscaro-plasma.log if /var/log log
  is not writable.
- Plasma session exports WAYLAND_DISPLAY=wayland-0 (kwin
  default after socket cleanup) and imports
  WAYLAND_DISPLAY + XDG_RUNTIME_DIR into systemd user
  manager + D-Bus activation env; reset-failed before
  powerdevil restart; private-bus fallback runs
  QT_QPA_PLATFORM=offscreen powerdevil.

## Test
PC:
  git pull
  bash scripts/build-and-flash.sh
Build log must show:
  M5.59 powerdevil offscreen + crash-loop limit + plasma log OK
  firmware check OK
  LP synthetic test OK

Phone (root):
  oscaro-fix-bt-brightness
  oscaro-session plasma
  # move brightness slider, then:
  oscaro-brightness
  tail -n 50 /var/log/oscaro-plasma.log
  journalctl -b --no-pager | grep -i powerdevil | tail -n 20

Expect: no qt.qpa.xcb, no restart counter climbing,
powerdevil running once, slider changes brightness,
plasma log exists with session start line.

Immediate no-reflash stop-gap (phone root):
  mkdir -p /home/kali/.config/systemd/user/plasma-powerdevil.service.d
  printf '[Unit]\nStartLimitIntervalSec=300\nStartLimitBurst=5\n[Service]\nEnvironment=QT_QPA_PLATFORM=offscreen\nRestartSec=10\n' > /home/kali/.config/systemd/user/plasma-powerdevil.service.d/oscaro.conf
  chown -R kali:kali /home/kali/.config/systemd
  touch /var/log/oscaro-plasma.log; chmod 666 /var/log/oscaro-plasma.log
  runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user daemon-reload
  runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user reset-failed plasma-powerdevil.service
  runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user restart plasma-powerdevil.service
