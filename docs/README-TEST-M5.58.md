# M5.58 essential-individual install + plasma-keyboard + powerdevil timeout

Hamza log: apt Hit kali.download, then
"E: Unable to locate package maliit-keyboard" and the whole
install aborted, bluez/rfkill still missing. Journal also:
plasma-powerdevil.service "start operation timed out",
restart counter 3; xdg-desktop-portal timeout.

Root causes:
- maliit-keyboard has NO candidate in Kali rolling arm64.
  Plasma 6.7 replaced maliit with plasma-keyboard
  (kali-rolling 6.7.4-3, arch any; plasma-mobile 6.7.4
  only depends on maliit on hppa/m68k). One apt line naming
  maliit fails atomically: nothing installs.
- powerdevil unit is Type=dbus,
  BusName=org.kde.Solid.PowerManagement, upstream
  TimeoutSec=5s. UPower was missing (--no-install-
  recommends dropped it), so bus name acquisition timed
  out and systemd killed/restarted it.

Fix (init + overlay parity, installer too):
- Essential bluez/powerdevil/rfkill/upower installed
  INDIVIDUALLY in oscaro-fix-bt-brightness, dpkg-verified,
  fail loud only on essential. Keyboard optional:
  plasma-keyboard first, maliit-keyboard fallback, first
  candidate that exists, never fatal.
- upower.service enabled every boot + enable --now in fix
  helper and KDE installer.
- plasma-powerdevil.service.d/oscaro.conf drop-in written
  every boot: TimeoutStartSec=60, TimeoutStopSec=10,
  Restart=on-failure.
- Plasma session warn now names plasma-keyboard;
  oscaro-brightness diagnostics show upower + powerdevil
  unit status.

## Test
PC:
  git pull
  bash scripts/build-and-flash.sh
Build log must show:
  M5.58 essential-individual + plasma-keyboard + upower/powerdevil-timeout OK
  firmware check OK, LP synthetic test OK
Phone root:
  oscaro-fix-bt-brightness
  oscaro-bt --scan
  oscaro-session plasma
  # move brightness slider, then:
  oscaro-brightness
  journalctl --user -u plasma-powerdevil -n 30 --no-pager
Expect: each essential installs on its own line, keyboard
OK: plasma-keyboard (or WARN optional), no "Unable to
locate" abort, bluez present, hci0/scan, powerdevil running
(no timeout in journal), slider changes brightness.
Immediate no-reflash alternative (phone root):
  apt-get install -y --no-install-recommends bluez
  apt-get install -y --no-install-recommends rfkill upower plasma-keyboard
  systemctl enable --now bluetooth upower
