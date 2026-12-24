# M5.60 upower.service failed to start

Hamza: upower.service failed to start (after M5.59
powerdevil offscreen fix; slider backend needs UPower).

Audit:
- Unit: Type=dbus, BusName=org.freedesktop.UPower,
  ProtectSystem=strict, ReadWritePaths=/var/lib/upower,
  ProtectHome, PrivateTmp, RestrictAddressFamilies
  AF_UNIX+AF_NETLINK (udev). Runs as root, no unit
  Condition. Missing /var/lib/upower makes systemd mount
  namespace setup fail before upowerd ever execs.
- Deps: system D-Bus, udev (GUdev enumeration), polkit
  authority. polkitd was never installed
  (--no-install-recommends dropped it).
- Power supply: battery bq27541-0 proven working;
  chargers SC8547/SY6974B nodes disabled (no mainline
  driver), so /sys/class/power_supply has battery only.
  UPower must still start and report the battery.
- Kernel: NAMESPACES/USER_NS/SECCOMP/POWER_SUPPLY/
  BATTERY_BQ27XXX all =y, sandbox itself is fine.

Fix (init + overlay parity, every boot):
- /var/lib/upower created 755 every boot.
- upower.service.d/oscaro.conf drop-in: After/Wants
  dbus.service, After systemd-udevd, StateDirectory=
  upower (systemd creates state dir before namespace),
  ExecStartPre=+mkdir/chown /var/lib/upower,
  ProtectSystem=strict + ReadWritePaths re-asserted,
  ProtectKernelTunables=false, TimeoutStartSec=60,
  Restart=on-failure RestartSec=5, start limit 5/300s.
- oscaro-fix-bt-brightness: polkitd added to essential
  individual installs; mkdir/chown state dir,
  daemon-reload, enable polkit, reset-failed + enable
  --now upower, fail loud with status + journal +
  power_supply listing if it still fails.
- oscaro-brightness diagnostics: upower/polkitd pkgs,
  /var/lib/upower, upower/dbus/polkit status, busctl
  org.freedesktop.UPower, upower -e/-d, power_supply
  uevents, journalctl -b -u upower.service tail.
- Plasma installer names polkitd, creates state dir.

## Test
PC:
  git pull
  bash scripts/build-and-flash.sh
Build log must show:
  M5.60 upower StateDirectory+polkitd+journal-diag OK
  firmware check OK
  LP synthetic test OK

Phone (root):
  oscaro-fix-bt-brightness
  systemctl status upower.service --no-pager
  upower -e; upower -d | head -40
  oscaro-session plasma
  # move brightness slider, then:
  oscaro-brightness

Expect: upower active (running), battery device listed
(bq27541), no failed unit, powerdevil running, slider
changes brightness. If upower still fails, the
oscaro-brightness upower journal + power_supply output
is the verdict.

Immediate no-reflash stop-gap (phone root):
  apt-get install -y --no-install-recommends polkitd
  mkdir -p /var/lib/upower /etc/systemd/system/upower.service.d
  printf '[Unit]\nAfter=dbus.service systemd-udevd.service\nWants=dbus.service\n[Service]\nStateDirectory=upower\nTimeoutStartSec=60\nRestart=on-failure\nRestartSec=5\n' > /etc/systemd/system/upower.service.d/oscaro.conf
  systemctl daemon-reload
  systemctl reset-failed upower.service
  systemctl enable --now upower.service
  journalctl -b -u upower.service --no-pager | tail -30
