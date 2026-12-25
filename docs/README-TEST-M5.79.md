# M5.79 test

Fix: phosh Gtk "cannot open display :0", squeekboard
empty display. DISPLAY=:0 inherited (phoc Xwayland/
stock unit) + stale wayland socket from previous phoc
sent GTK to dead X11. Now: unset DISPLAY everywhere,
GDK_BACKEND=wayland (also CLUTTER/QT/SDL/MOZ), stale
wayland sockets cleaned before phoc, session discovers
newest live socket and re-checks before every phosh
try, no DISPLAY import into dbus/systemd user env,
squeekboard explicit wayland env. Fallback terminal
5s max (was sleep 20 stuck), watchdog restart
timeout 20 + 45s grace, TimeoutStopSec=10.
oscaro-gui-log now shows battery %.

```bash
git pull
bash scripts/build-and-flash.sh
# phone: expect Phosh HOME directly
# phone root if not:
oscaro-gui-log
```
