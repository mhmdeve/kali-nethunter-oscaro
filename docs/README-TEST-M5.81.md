# M5.81 test

Phosh Gtk "cannot open display: " (empty) although
wayland=wayland-0: relative socket name resolved via a
foreign/empty XDG_RUNTIME_DIR from the PAM user-switch.
Fix: force XDG_RUNTIME_DIR=/run/user/1000 + HOME in
launcher/session/drop-in, WAYLAND_DISPLAY passed as the
full socket path /run/user/1000/wayland-0 to phosh,
squeekboard and fallback terminal, connect probe logged.

Battery was 4% charging - charge before flashing.

```bash
git pull
bash scripts/build-and-flash.sh
# phone: expect Phosh HOME directly
# phone root if not:
oscaro-gui-log
```
