# M5.57 Plasma slider + bluez install

Hamza M5.56 log: brightness DCS works, readback follows
(996->891, 2656->2376), sysfs group video writable. Slider dead
= userspace chain: plasma ran on private dbus-run-session bus,
powerdevil systemd user service on /run/user/1000/bus invisible
to plasmashell. bluez missing = oscaro-fix-bt-brightness set -e
aborted on apt update sqv clock rejection before install.

Fix: plasma uses systemd user bus + explicit
plasma-powerdevil.service restart + enable symlink; fix helper
never aborts on apt update, installs, verifies dpkg, enables
bluetooth, restarts powerdevil; oscaro-brightness prints slider
chain (powerdevil proc, Solid bus, loginctl, kali write test).

## Test
PC: git pull; bash scripts/build-and-flash.sh
(log: M5.57 slider powerdevil-bus + bluez install OK)
Phone root:
  oscaro-fix-bt-brightness
  oscaro-bt --scan
  oscaro-session plasma
  # move brightness slider, then:
  oscaro-brightness
Expect bluez installed, hci0/scan, slider changes brightness,
powerdevil running + Solid bus present in diagnostics.
