# M5.64 scale revert + Phosh slider deeper

Hamza: M5.63 scale 2 scaled down everything, revert previous
DPI; brightness slider still not working in Phosh (worked in
Plasma = sysfs write + DCS proven, backlight type platform).

Fix, every boot (init + overlay parity):
- Scale revert: /etc/phosh/oscaro-phoc.ini removed, launcher
  uses stock /usr/share/phosh/phoc.ini only (previous 300%
  DPI). gmobile cutout json kept.
- Slider chain: Phosh writes via logind session
  SetBrightness/TakeDevice (needs ACTIVE seat session; tty7
  was never VT-switched and seatd bypasses logind, so session
  inactive) and/or gsd-power (never started; session script
  ran only squeekboard+phosh). Now: phosh.service
  UtmpIdentifier=tty7 + ExecStartPre chvt 7, gsd-power +
  gsd-media-keys user services enabled and started in the
  session script, gnome-settings-daemon in fix-helper
  essential list, backlight udev TAG uaccess + chmod 666
  (kali writes regardless of session/group cache), polkit
  login1 YES rules already in M5.63.
- oscaro-brightness diag: gsd package/service/D-Bus
  Brightness get, backlight type/scale, logind sessions
  Active/Seat/Type/Class.

Test:
  git pull
  bash scripts/build-and-flash.sh
  # build log: M5.64 scale-revert + gsd-power/logind-session/uaccess slider OK
  oscaro-session phosh
  # UI back to previous size; move brightness slider
  oscaro-brightness
  loginctl list-sessions
Expect: previous DPI, slider changes brightness. If still
dead, send oscaro-brightness output (gsd + session Active
lines decide next step). Device-unproven until Hamza tests.
