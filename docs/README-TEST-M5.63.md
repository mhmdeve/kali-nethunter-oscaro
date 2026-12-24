# M5.63 Phosh slider / polkit setuid / battery / alignment

Hamza photos: Phosh brightness slider dead (worked in
Plasma), "Incorrect permissions on
/usr/lib/polkit-1/polkit-agent-helper-1 (needs to be setuid
root)" on WiFi auth, battery tile 0%, top-bar cutout
overlap, settings narrow/right-aligned (scale 300%).

Fix, every boot (init + overlay parity):
- chown root + chmod 4755 polkit-agent-helper-1, sudo,
  pkexec, su (userdata extraction stripped setuid).
- polkit rules YES for kali: NetworkManager, UPower,
  login1, bluez (JS rules.d + legacy pkla).
- Backlight udev ACTION add|change, group video, 664;
  oscaro-perms.service repairs setuid/backlight live,
  starts polkit+upower, logs power_supply uevents.
- kali groups + netdev/plugdev/audio/sudo/seat.
- Phosh on systemd user bus (private dbus-run-session hid
  user services), phoc scale=2 ini (settings full width),
  gmobile cutout json unchanged (oneplus,nord-ce2-lite).

Test:
  git pull
  bash scripts/build-and-flash.sh
  # build log: M5.63 phosh slider/polkit-setuid/battery/cutout-scale OK
  oscaro-session phosh
  # move brightness slider, connect WiFi (no auth prompt)
  oscaro-brightness
  ls -l /usr/lib/polkit-1/polkit-agent-helper-1 /sys/class/backlight/*/brightness
  upower -e; upower -d | head -30
Expect: slider changes brightness, WiFi connects without
password prompt, battery % real (not 0), settings wider.
