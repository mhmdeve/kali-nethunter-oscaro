# KDE Plasma Mobile on Oscar o — complete guide

Phosh is the default session. KDE Plasma Mobile is an option
(M5.35+); both use the same kernel, touch, display and GPU.

## 1. Build + flash (PC)

```bash
git pull
bash scripts/build-and-flash.sh
```

Boot once into Phosh and confirm touch/display/GPU first
(see README-TEST-M5.35.md). Plasma needs the GPU
(freedreno/Adreno 619) for usable performance; do not judge
Plasma on llvmpipe software rendering.

## 2. Install Plasma (phone, as root, Wi-Fi up)

Copy `scripts/install-kde-plasma.sh` to the phone (or paste
its commands), then:

```bash
bash install-kde-plasma.sh
```

It installs `plasma-mobile plasma-workspace kwin-wayland
plasma-nm plasma-pa xwayland powerdevil bluez rfkill
upower qml6-module-org-kde-kirigami, then optional
plasma-keyboard (M5.58: maliit-keyboard has no candidate
in Kali rolling arm64, Plasma 6.7 replaced it; naming it
in one apt line aborted the whole install)` from Kali
(powerdevil/bluez named explicitly: only Recommends, and
`--no-install-recommends` dropped them, killing brightness
slider, power button and BT — M5.50) (kali.download
mirror + apt sandbox workaround already proven on device),
falling back to the core Plasma Wayland set if
`plasma-mobile` is unavailable. Plasma 6 names: obsolete
`plasma-workspace-wayland` is replaced by `plasma-workspace`,
kirigami is `qml6-module-*`. The script syncs NTP first: a
phone clock behind real time makes apt reject InRelease as
"Not live until ..." and use stale indexes, so packages look
missing (seen 2026-12-24); it retries apt without date
checks if sync fails, and fails loud listing any package
with no install candidate before installing. Entry point
is `startplasmamobile` (Plasma Mobile session), falling back
to `startplasma-wayland` (desktop shell).

## 3. Switch session (phone, as root)

```bash
oscaro-session plasma   # KDE Plasma Mobile
oscaro-session phosh    # back to Phosh
oscaro-session status   # current selection
```

Selection is stored in `/etc/oscaro-session` and survives
reboot. The GUI service (`phosh.service`, kept name) runs
`/usr/local/sbin/oscaro-session-launcher`, which execs
`/usr/local/sbin/oscaro-plasma-session` or
`/usr/local/sbin/oscaro-phosh-debug`. Init rewrites all
three scripts every boot; if Plasma is selected but not
installed, it falls back to Phosh instead of a black screen.

Plasma session environment (in `oscaro-plasma-session`):
`LIBSEAT_BACKEND=seatd`, `QT_QPA_PLATFORM=wayland`,
`PLASMA_PLATFORM=phone:handset`,
`PLASMA_DEFAULT_SHELL=org.kde.plasma.mobileshell`,
`KWIN_DRM_DEVICES=/dev/dri/card1` (M5.53: card0 is the
Adreno GPU-only card with no connector; KWin on card0 =
black panel, card1 is DPU+DSI like phoc), log at
`/var/log/oscaro-plasma.log`. On Plasma exit, missing core
packages, or plasmashell not up in 30s, session falls back
to Phosh instead of staying black; backlight 0 is restored
to 80% at start.

## 4. First Plasma boot checklist

1. Lockscreen/home appears, touch + slide works.
2. On-screen keyboard (plasma-keyboard) appears in a text field.
3. Wi-Fi via Plasma NM applet; `ip link` shows `wlan0`.
4. Power lock -> wake; volume keys.
5. Scroll app list: flicker boxes gone with GPU?
6. Log if anything fails:
   `tail -n 80 /var/log/oscaro-plasma.log`
   `dmesg | grep -iE "adreno|zap|ath10k|ili7807s|pll|dsi_err"`

## 5. Troubleshooting

- Black screen after switch: ssh/serial in,
  `oscaro-session phosh`, then
  `grep -iE "KWIN_DRM|backlight|WARN|ERROR|exited|plasmashell" /var/log/oscaro-plasma.log`.
  M5.53 pins KWin to card1 and falls back to Phosh on
  Plasma exit, so black-forever should not happen.
- Plasma desktop shell instead of mobile shell:
  `startplasmamobile` missing -> reinstall plasma-mobile.
- Slow/flicker: GPU not bound; check
  `ls /dev/dri`, zap firmware, phoc/plasma log renderer.
- No Wi-Fi in either session: see README-TEST-M5.35 WiFi
  capture (ath10k/modem/pd-mapper), not a Plasma fault.

Unproven until device test: Plasma Mobile boot,
plasma-keyboard, power wake under KWin, Plasma NM Wi-Fi.
