#!/bin/bash
set -euo pipefail
R="$1"
# mirror + apt sandbox
mkdir -p "$R/var/lib/dpkg" "$R/var/cache/apt/archives/partial" "$R/var/lib/apt/lists/partial" "$R/var/lib/systemd/timesync"
touch "$R/var/lib/dpkg/lock-frontend" "$R/var/lib/dpkg/lock"
printf 'deb http://kali.download/kali kali-rolling main contrib non-free non-free-firmware\n' > "$R/etc/apt/sources.list"
mkdir -p "$R/etc/apt/apt.conf.d"
printf 'APT::Sandbox::User "root";\nAcquire::ForceIPv4 "true";\nAcquire::Check-Date "false";\nAcquire::Check-Valid-Until "false";\n' > "$R/etc/apt/apt.conf.d/99oscaro"
# clock: NTP on (RTC behind -> apt InRelease "Not live until")
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
ln -sf /lib/systemd/system/systemd-timesyncd.service "$R/etc/systemd/system/multi-user.target.wants/systemd-timesyncd.service"
rm -f "$R/etc/systemd/system/systemd-timesyncd.service"
printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > "$R/etc/resolv.conf"; chmod 644 "$R/etc/resolv.conf"
sed -i '/hatch-egress-proxy/d' "$R/etc/hosts" || true
rm -f "$R/etc/ld.so.preload" "$R/usr/bin/qemu-aarch64-static"
# session scripts (same as M5.13 init writes, baked in too)
mkdir -p "$R/usr/local/sbin" "$R/etc/systemd/system/phosh.service.d" "$R/etc/systemd/system.conf.d" "$R/var/log/journal" "$R/etc/systemd/journald.conf.d"
cat > "$R/usr/local/sbin/oscaro-phosh-debug" <<'EOP'
#!/bin/sh
# M5.73 lockscreen->login crash loop: rotate huge debug log,
# drop WLR_DEBUG/G_MESSAGES_DEBUG flood (5MB log, slow unlock)
[ -f /var/log/oscaro-phosh.log ] && [ "$(stat -c%s /var/log/oscaro-phosh.log 2>/dev/null || echo 0)" -gt 2097152 ] && mv -f /var/log/oscaro-phosh.log /var/log/oscaro-phosh.log.1 2>/dev/null
exec >>/var/log/oscaro-phosh.log 2>&1
export GLYCIN_DISABLE_SANDBOX=i-know-the-risks
echo "=== phosh start $(date) uid=$(id -u) ==="; ls -l /dev/dri/ 2>&1
ls -l /usr/bin/phoc /usr/libexec/phosh /usr/bin/gnome-session 2>&1
export HOME=/home/kali XDG_RUNTIME_DIR=/run/user/1000 XDG_SESSION_TYPE=wayland XDG_CURRENT_DESKTOP=Phosh:GNOME
mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
export LIBSEAT_BACKEND=seatd WLR_BACKENDS=drm,libinput WLR_DRM_DEVICES=/dev/dri/card1 WLR_RENDERER=gles2 WLR_RENDERER_ALLOW_SOFTWARE=1 WLR_NO_HARDWARE_CURSORS=1 WLR_DRM_NO_MODIFIERS=1
if [ ! -f /etc/oscaro-gpu-ok ]; then
  echo "OSCARO M5.40 GPU absent, pixman fallback, render node blocked"
  export WLR_RENDERER=pixman LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
fi
# M5.50 status-bar padding: gmobile cutout for punch-hole camera
export G_RESOURCE_OVERLAYS=/mobi/phosh/gmobile/devices/display-panels=$HOME/.local/share/gmobile/display-panels
export XDG_SESSION_DESKTOP=phosh DESKTOP_SESSION=phosh GNOME_SHELL_SESSION_MODE=phosh
# M5.79 Gtk "cannot open display :0": DISPLAY=:0 inherited
# (phoc Xwayland/stock unit) + stale wayland socket from a
# previous phoc made GTK fall back to dead X11. Wayland only.
unset DISPLAY
export GDK_BACKEND=wayland CLUTTER_BACKEND=wayland QT_QPA_PLATFORM=wayland SDL_VIDEODRIVER=wayland MOZ_ENABLE_WAYLAND=1
rm -f "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null; echo "stale wayland sockets cleaned"
ls -l /usr/local/sbin/oscaro-phosh-session; [ -x /usr/local/sbin/oscaro-phosh-session ] || echo "ERROR session script missing/not executable"
# M5.63 phosh on systemd user bus (private bus hid user
# services/polkit agent). M5.64 Hamza: scale 2 scaled down
# EVERYTHING, revert previous DPI: stock phoc.ini only
# (300% default), oscaro-phoc.ini removed every boot below,
# gmobile cutout kept. Fallback private bus.
# M5.73 seat: wait for seatd socket (race = phoc exit to login)
for i in 1 2 3 4 5 6 7 8 9 10; do [ -S /run/seatd.sock ] && break; echo "waiting seatd.sock $i"; sleep 1; done
ls -l /run/seatd.sock 2>&1 || echo "ERROR seatd.sock missing"
# M5.73 crash-loop fallback: 2 fast phoc exits (<60s, e.g. GPU
# crash on unlock) -> pixman/llvmpipe next start, never login loop
CRASHES=$(cat /tmp/oscaro-phosh-crashes 2>/dev/null || echo 0)
case "$CRASHES" in ''|*[!0-9]*) CRASHES=0;; esac
echo "oscaro-phosh crashes=$CRASHES gpu-ok=$([ -f /etc/oscaro-gpu-ok ] && echo 1 || echo 0)"
if [ "$CRASHES" -ge 2 ] || [ -f /tmp/oscaro-phosh-pixman-next ]; then
  echo "OSCARO M5.75 crash-loop pixman fallback (crashes=$CRASHES marker=$([ -f /tmp/oscaro-phosh-pixman-next ] && echo 1 || echo 0))"
  export WLR_RENDERER=pixman LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe MESA_LOADER_DRIVER_OVERRIDE=llvmpipe OSCARO_PIXMAN=1
fi
PHOC_INI=/usr/share/phosh/phoc.ini
echo "phoc ini=$PHOC_INI backlight: $(ls -l /sys/class/backlight/*/brightness 2>&1)"
START=$(date +%s)
df -h / 2>&1 | tail -1
if [ -S "$XDG_RUNTIME_DIR/bus" ]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
  /usr/bin/phoc -S -C "$PHOC_INI" -E /usr/local/sbin/oscaro-phosh-session &
else
  dbus-run-session -- /usr/bin/phoc -S -C "$PHOC_INI" -E /usr/local/sbin/oscaro-phosh-session &
fi
PHOC_PID=$!
echo "phoc pid=$PHOC_PID started $(date)"
# M5.77 in-debug watchdog: phoc alive but no phosh proc
# after 45s = session stuck pre-phosh; kill phoc, exit so
# systemd restarts clean instead of hung launcher (8min).
while kill -0 "$PHOC_PID" 2>/dev/null; do
  sleep 5
  ELAPSED=$(( $(date +%s) - START ))
  if [ "$ELAPSED" -gt 45 ] && ! pgrep -x phosh >/dev/null 2>&1 && ! pgrep -x kwin_wayland >/dev/null 2>&1; then
    echo "ERROR watchdog: phoc up ${ELAPSED}s, no phosh proc, killing phoc for clean restart"
    kill "$PHOC_PID" 2>/dev/null; sleep 2; kill -9 "$PHOC_PID" 2>/dev/null
    break
  fi
done
wait "$PHOC_PID"; RC=$?
DUR=$(( $(date +%s) - START )); echo "=== phoc exited rc=$RC dur=${DUR}s crashes=$CRASHES $(date) ==="
if [ "$DUR" -lt 60 ]; then echo $((CRASHES+1)) > /tmp/oscaro-phosh-crashes; else echo 0 > /tmp/oscaro-phosh-crashes; rm -f /tmp/oscaro-phosh-pixman-next; fi
exit $RC
EOP
cat > "$R/usr/local/sbin/oscaro-phosh-session" <<'EOS'
#!/bin/sh
# M5.77 session-exit audit (Hamza log): previous boot phosh
# ready, current boot session died ~2s after start, last log
# lines were gsettings/dconf warnings, phosh_bin/phosh-start
# lines never printed; restarted launcher then hung 8min
# single-task, no phoc/phosh. No set -e here, but every
# pre-phosh call (dbus-update, systemctl --user, gsettings,
# loginctl) could block/die on user-bus/dconf races before
# phosh ever started. Fix: phosh FIRST, everything else
# background + timeout-guarded, HUP ignored, step logging.
set +e
trap '' HUP
exec >>/var/log/oscaro-phosh.log 2>&1
export GLYCIN_DISABLE_SANDBOX=i-know-the-risks
echo "=== session start $(date) WAYLAND=$WAYLAND_DISPLAY DISPLAY=$DISPLAY DBUS=$DBUS_SESSION_BUS_ADDRESS ==="
# M5.79: never X11. phoc -E may pass DISPLAY=:0 (Xwayland);
# GTK then tries X first when WAYLAND_DISPLAY is stale/empty
# ("cannot open display :0", squeekboard empty display).
unset DISPLAY
export GDK_BACKEND=wayland CLUTTER_BACKEND=wayland QT_QPA_PLATFORM=wayland SDL_VIDEODRIVER=wayland MOZ_ENABLE_WAYLAND=1
# M5.81: force runtime dir. PAMName=login/user-switch can hand
# an empty or foreign XDG_RUNTIME_DIR; relative WAYLAND_DISPLAY
# then resolves nowhere -> Gtk "cannot open display: " (empty).
export XDG_RUNTIME_DIR=/run/user/1000 HOME=/home/kali
mkdir -p "$XDG_RUNTIME_DIR" 2>/dev/null; chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null
echo "runtime: $(ls -ld $XDG_RUNTIME_DIR 2>&1) uid=$(id -u)"
PHOSH_BIN=/usr/libexec/phosh; [ -x "$PHOSH_BIN" ] || PHOSH_BIN=/usr/bin/phosh
echo "phosh_bin=$PHOSH_BIN pixman=${OSCARO_PIXMAN:-0}"; id
discover_wayland() {
  # Trust phoc-provided name only if its socket exists; else
  # newest socket wins (stale wayland-0 from dead phoc must
  # not shadow live wayland-1 after a restart).
  # M5.81: WAYLAND_DISPLAY as FULL socket path (libwayland
  # accepts absolute), immune to XDG_RUNTIME_DIR mismatch.
  case "$WAYLAND_DISPLAY" in
    /*) [ -S "$WAYLAND_DISPLAY" ] && return 0 ;;
    ?*) [ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ] && { WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"; export WAYLAND_DISPLAY; return 0; } ;;
  esac
  WAYLAND_DISPLAY=""
  for s in $(ls -t "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null); do
    case "$s" in *.lock) continue;; esac
    if [ -S "$s" ]; then WAYLAND_DISPLAY="$s"; export WAYLAND_DISPLAY; return 0; fi
  done
  return 1
}
for i in 1 2 3 4 5 6 7 8 9 10; do
  discover_wayland && break
  echo "waiting wayland socket $i ($XDG_RUNTIME_DIR): $(ls "$XDG_RUNTIME_DIR" 2>/dev/null | tr '\n' ' ')"; sleep 1
done
echo "wayland=$WAYLAND_DISPLAY socket=$([ -S "$WAYLAND_DISPLAY" ] && echo ok || echo MISSING) XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR DISPLAY=${DISPLAY:-unset} GDK=$GDK_BACKEND"
ls -l "$XDG_RUNTIME_DIR"/wayland-* 2>&1
# M5.81 connect probe: socket file existing != listening.
timeout 3 python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.settimeout(2); s.connect(sys.argv[1]); print("wayland connect OK",sys.argv[1])' "$WAYLAND_DISPLAY" 2>&1 || echo "ERROR wayland connect FAILED $WAYLAND_DISPLAY rc=$?"
if [ -z "$WAYLAND_DISPLAY" ] || [ ! -S "$WAYLAND_DISPLAY" ]; then
  echo "ERROR no live wayland socket, exiting for clean phoc restart"
  exit 1
fi
# Background helpers: never block/kill phosh. Each call
# timeout-guarded; gsettings only for schemas that exist
# (mobi.phosh vs sm.puri.phosh era, missing schema = error
# spam in M5.76 log). require-unlock=false + screensaver
# off + loginctl unlock-sessions kept as belt-and-braces;
# phosh --unlocked below is the real no-lock guarantee.
(
  sleep 3
  echo "bg helpers start $(date)"
  timeout 5 dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP GDK_BACKEND XDG_RUNTIME_DIR 2>&1; echo "dbus-update rc=$?"
  timeout 5 systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP GDK_BACKEND XDG_RUNTIME_DIR 2>&1; echo "import-env rc=$?"
  timeout 5 systemctl --user unset-environment DISPLAY 2>&1; echo "unset DISPLAY rc=$?"
  timeout 8 systemctl --user start org.gnome.SettingsDaemon.Power.service org.gnome.SettingsDaemon.MediaKeys.service 2>&1; echo "gsd start rc=$? (dependency-only refusal ok if already active)"
  SCHEMAS=$(timeout 5 gsettings list-schemas 2>/dev/null)
  for kv in "org.gnome.desktop.screensaver lock-enabled false" \
            "org.gnome.desktop.screensaver idle-activation-enabled false" \
            "org.gnome.desktop.session idle-delay 0" \
            "mobi.phosh.shell.lockscreen require-unlock false" \
            "sm.puri.phosh.lockscreen require-unlock false"; do
    set -- $kv
    if echo "$SCHEMAS" | grep -qx "$1"; then
      timeout 5 gsettings set "$1" "$2" "$3" 2>&1; echo "gsettings $1 $2 rc=$?"
    else
      echo "gsettings schema absent, skip: $1"
    fi
  done
  timeout 5 loginctl unlock-sessions 2>&1; echo "unlock-sessions rc=$?"
  env -u DISPLAY GDK_BACKEND=wayland WAYLAND_DISPLAY="$WAYLAND_DISPLAY" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" /usr/bin/squeekboard & echo "squeekboard pid $! wayland=$WAYLAND_DISPLAY"
  echo "bg helpers done $(date)"
) &
echo "bg helpers pid $!"
# Robust shell loop: phosh --unlocked foreground, restart
# in-session. 3 fast exits (<20s) = fallback terminal +
# pixman-next exit; in pixman retry forever in-session,
# never login loop.
n=0; fast=0
while :; do
  n=$((n+1)); START=$(date +%s)
  discover_wayland || { echo "ERROR wayland socket lost try=$n, exiting for phoc restart"; exit 1; }
  unset DISPLAY; export GDK_BACKEND=wayland
  echo "=== phosh --unlocked start try=$n fast=$fast wayland=$WAYLAND_DISPLAY DISPLAY=${DISPLAY:-unset} GDK=$GDK_BACKEND $(date) ==="
  env -u DISPLAY GDK_BACKEND=wayland XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" HOME=/home/kali WAYLAND_DISPLAY="$WAYLAND_DISPLAY" "$PHOSH_BIN" --unlocked; rc=$?
  DUR=$(( $(date +%s) - START ))
  echo "=== phosh exited rc=$rc dur=${DUR}s try=$n $(date), restart in-session ==="
  if [ "$DUR" -lt 20 ]; then fast=$((fast+1)); else fast=0; fi
  if [ "$fast" -ge 3 ] && [ "${OSCARO_PIXMAN:-0}" = 1 ]; then
    echo "ERROR phosh fast exits in pixman too, retry forever in-session (never login loop)"
    fast=0; sleep 10; continue
  fi
  if [ "$fast" -ge 3 ]; then
    echo "ERROR phosh 3 fast exits, fallback terminal + pixman-next"
    touch /tmp/oscaro-phosh-pixman-next
    for t in gnome-console kgx foot weston-terminal gnome-terminal xterm; do
      if command -v "$t" >/dev/null 2>&1; then
        echo "fallback terminal: $t (log tail, 5s max)"
        timeout 8 env -u DISPLAY GDK_BACKEND=wayland XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" WAYLAND_DISPLAY="$WAYLAND_DISPLAY" "$t" -- sh -c 'tail -n 40 /var/log/oscaro-phosh.log; sleep 5' 2>&1 || true
        break
      fi
    done
    exit ${rc:-1}
  fi
  sleep 2
done
EOS
chmod 755 "$R/usr/local/sbin/oscaro-phosh-debug" "$R/usr/local/sbin/oscaro-phosh-session"
sh -n "$R/usr/local/sbin/oscaro-phosh-debug"; sh -n "$R/usr/local/sbin/oscaro-phosh-session"
      # M5.35 KDE Plasma Mobile option: launcher + plasma + switch.
      # Default phosh; /etc/oscaro-session selects phosh|plasma.
      cat > "$R/usr/local/sbin/oscaro-plasma-session" <<'EOK'
#!/bin/sh
# M5.53 black-screen fix. Plasma ran once (2026-12-24 photo),
# then black on re-switch. Causes fixed here:
# 1. KWin had no DRM device pinned: two cards exist (card0 =
#    Adreno GPU-only, no connector; card1 = DPU+DSI panel, the
#    card phoc uses via WLR_DRM_DEVICES). KWin picking card0 =
#    running compositor, black panel. Pin KWIN_DRM_DEVICES.
# 2. exec startplasmamobile: if it exited, service Restart hit
#    StartLimitBurst and stayed dead/black, no fallback. Now
#    capture rc, log it, fall back to phosh, never black.
# 3. Backlight left 0 by powerdevil blank/dim = black but
#    running. Restore 80% if 0 at session start.
# 4. Missing keyboard/powerdevil only warned in log (keyboard/
#    power), missing core (kwin/plasmashell) = phosh fallback.
export HOME=/home/kali
if [ -w /var/log/oscaro-plasma.log ] || touch /var/log/oscaro-plasma.log 2>/dev/null; then
  exec >>/var/log/oscaro-plasma.log 2>&1
else
  exec >>"$HOME/oscaro-plasma.log" 2>&1
fi
echo "=== plasma start $(date) uid=$(id -u) ==="; ls -l /dev/dri/ 2>&1; id
export HOME=/home/kali XDG_RUNTIME_DIR=/run/user/1000 XDG_SESSION_TYPE=wayland
export XDG_CURRENT_DESKTOP=KDE XDG_SESSION_DESKTOP=KDE DESKTOP_SESSION=plasma
mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
rm -f "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null
export LIBSEAT_BACKEND=seatd QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME=KDE
export PLASMA_PLATFORM=phone:handset PLASMA_DEFAULT_SHELL=org.kde.plasma.mobileshell
export GLYCIN_DISABLE_SANDBOX=i-know-the-risks EGL_PLATFORM=wayland
export KWIN_DRM_DEVICES=/dev/dri/card1
# M5.59: kwin creates wayland-0 (sockets cleaned above);
# export + import below so user services see the display.
# Powerdevil itself is pinned offscreen in its drop-in
# (autostarts before compositor, xcb crash loop x94).
export WAYLAND_DISPLAY=wayland-0
echo "KWIN_DRM_DEVICES=$KWIN_DRM_DEVICES LIBSEAT_BACKEND=$LIBSEAT_BACKEND"
# GPU absent (zap failed): software GL, never hang on adreno.
if [ ! -f /etc/oscaro-gpu-ok ]; then
  echo "OSCARO M5.53 GPU absent, llvmpipe fallback for plasma"
  export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
fi
for b in /sys/class/backlight/*; do
  [ -e "$b/max_brightness" ] || continue
  max=$(cat "$b/max_brightness"); cur=$(cat "$b/brightness")
  echo "backlight $b cur=$cur max=$max"
  if [ "$cur" = 0 ] && [ "$max" -gt 0 ]; then
    echo $((max*80/100)) > "$b/brightness" 2>/dev/null && echo "backlight was 0, set 80%"
  fi
done
missing=""
for c in kwin_wayland plasmashell; do
  command -v "$c" >/dev/null 2>&1 || missing="$missing $c"
done
command -v startplasmamobile >/dev/null 2>&1 || command -v startplasma-wayland >/dev/null 2>&1 || missing="$missing startplasmamobile"
for c in plasma-keyboard powerdevil; do
  command -v "$c" >/dev/null 2>&1 || echo "WARN $c missing: oscaro-fix-bt-brightness"
done
if [ -n "$missing" ]; then
  echo "ERROR Plasma core missing:$missing - run install-kde-plasma.sh, falling back to phosh"
  exec /usr/local/sbin/oscaro-phosh-debug
fi
# Watchdog: kwin up but plasmashell never appears = black.
# Kill kwin so session exits and phosh fallback below runs.
if command -v pgrep >/dev/null 2>&1; then
  ( sleep 30
    if ! pgrep -x plasmashell >/dev/null 2>&1; then
      echo "ERROR plasmashell not running after 30s, killing kwin for phosh fallback"
      pkill -x kwin_wayland 2>/dev/null; pkill -f startplasmamobile 2>/dev/null
    else
      echo "plasmashell running OK"
    fi ) &
fi
# M5.57 slider: dbus-run-session private bus hid powerdevil
# (systemd user service on /run/user/1000/bus) from plasmashell
# -> brightness slider dead while DCS write worked. Use the
# systemd user bus, import env, start powerdevil explicitly.
START=$(date +%s)
if [ -S "$XDG_RUNTIME_DIR/bus" ]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
  systemctl --user import-environment WAYLAND_DISPLAY XDG_RUNTIME_DIR XDG_CURRENT_DESKTOP XDG_SESSION_TYPE DISPLAY 2>&1
  dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_RUNTIME_DIR XDG_CURRENT_DESKTOP DISPLAY 2>&1
  systemctl --user reset-failed plasma-powerdevil.service 2>&1 || true
  systemctl --user restart plasma-powerdevil.service 2>&1 || echo "WARN plasma-powerdevil.service restart failed"
  sleep 1; pgrep -a powerdevil || echo "WARN powerdevil not running after restart"
  if command -v startplasmamobile >/dev/null 2>&1; then startplasmamobile; RC=$?; else startplasma-wayland; RC=$?; fi
else
  echo "WARN no systemd user bus, private bus + manual powerdevil"
  if command -v startplasmamobile >/dev/null 2>&1; then
    dbus-run-session -- sh -c 'QT_QPA_PLATFORM=offscreen powerdevil & exec startplasmamobile'; RC=$?
  else
    dbus-run-session -- sh -c 'QT_QPA_PLATFORM=offscreen powerdevil & exec startplasma-wayland'; RC=$?
  fi
fi
echo "=== plasma exited rc=$RC after $(( $(date +%s) - START ))s $(date), falling back to phosh ==="
sync
exec /usr/local/sbin/oscaro-phosh-debug
EOK
      cat > "$R/usr/local/sbin/oscaro-session-launcher" <<'EOL2'
#!/bin/sh
SEL=$(cat /etc/oscaro-session 2>/dev/null || echo phosh)
# M5.81 launcher user-switch env: service User=kali + PAMName=login
# can leave XDG_RUNTIME_DIR empty/foreign and DISPLAY=:0 behind.
export XDG_RUNTIME_DIR=/run/user/1000 HOME=/home/kali
unset DISPLAY; export GDK_BACKEND=wayland
# M5.71 never black: backlight restore + log verdict
for b in /sys/class/backlight/*/brightness; do
  [ -e "$b" ] || continue
  cur=$(cat "$b" 2>/dev/null); max=$(cat "${b%brightness}max_brightness" 2>/dev/null)
  echo "oscaro-gui backlight cur=$cur max=$max sel=$SEL date=$(date -u)" >>/var/log/oscaro-phosh.log 2>/dev/null
  [ "${cur:-0}" = 0 ] && [ -n "$max" ] && echo $((max*80/100)) > "$b" 2>/dev/null
done
# M5.73 VT7 active for logind session, timeout-guarded
# (ExecStartPre chvt hung M5.72; here max 2s, never blocks GUI)
timeout 2 chvt 7 2>/dev/null || echo "oscaro-gui chvt7 timeout/failed rc=$?" >>/var/log/oscaro-phosh.log 2>/dev/null
case "$SEL" in
  plasma|kde) exec /usr/local/sbin/oscaro-plasma-session ;;
  *) exec /usr/local/sbin/oscaro-phosh-debug ;;
esac
EOL2
      cat > "$R/usr/local/sbin/oscaro-session" <<'EOS2'
#!/bin/sh
# oscaro-session phosh|plasma|status  (root to switch)
case "${1:-status}" in
  phosh|plasma)
    [ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
    echo "$1" > /etc/oscaro-session; sync
    echo "session=$1, restarting GUI service"
    systemctl restart phosh.service ;;
  status) cat /etc/oscaro-session 2>/dev/null || echo phosh ;;
  *) echo "usage: oscaro-session phosh|plasma|status" >&2; exit 2 ;;
esac
EOS2
      chmod 755 "$R/usr/local/sbin/oscaro-plasma-session" "$R/usr/local/sbin/oscaro-session-launcher" "$R/usr/local/sbin/oscaro-session"
      [ -f "$R/etc/oscaro-session" ] || echo phosh > "$R/etc/oscaro-session"
      sh -n "$R/usr/local/sbin/oscaro-plasma-session" && sh -n "$R/usr/local/sbin/oscaro-session-launcher" && sh -n "$R/usr/local/sbin/oscaro-session" && echo "kde session scripts sh -n OK"
cat > "$R/etc/systemd/system/phosh.service.d/oscaro.conf" <<'EOP'
[Unit]
After=seatd.service systemd-user-sessions.service
Wants=seatd.service
StartLimitIntervalSec=0
# M5.71 no start-limit: 3 fast phoc crashes = dead GUI forever
[Service]
User=kali
ExecStart=
ExecStart=/usr/local/sbin/oscaro-session-launcher
ExecStartPost=
TTYPath=/dev/tty7
UtmpIdentifier=tty7
# M5.72 chvt ExecStartPre REMOVED: hung in start-pre (PID stuck, no Phosh).
# Session active via PAMName=login+UtmpIdentifier=tty7+TTYPath; slider via gsd-power/uaccess.
TTYReset=no
TTYVHangup=no
TTYVTDisallocate=no
StandardInput=tty
StandardOutput=journal
StandardError=journal
PAMName=login
Environment=GLYCIN_DISABLE_SANDBOX=i-know-the-risks
Environment=GDK_BACKEND=wayland
Environment=XDG_RUNTIME_DIR=/run/user/1000
Environment=HOME=/home/kali
TimeoutStopSec=10
Restart=always
RestartSec=5
EOP
mkdir -p "$R/etc/environment.d"; printf 'GLYCIN_DISABLE_SANDBOX=i-know-the-risks\n' > "$R/etc/environment.d/oscaro-glycin.conf"
printf '[Manager]\nRuntimeWatchdogSec=0\nRebootWatchdogSec=0\n' > "$R/etc/systemd/system.conf.d/oscaro.conf"
# M5.50 BT/power/brightness/status-bar padding (userspace).
# bluez/powerdevil were dropped by --no-install-recommends
# (install script now names them); enable BT service, give
# kali video/bluetooth/input/render groups + backlight udev
# write (slider), Plasma Mobile device preset + phosh
# gmobile cutout so status bar ducks punch-hole camera.
# Cutout exact Lineage overlay: circle centre 99,68.5 r34,
# bounding rect 164x123 @left, status bar 123px portrait.
mkdir -p "$R/etc/udev/rules.d" "$R/etc/xdg" \
  "$R/usr/share/plasma-mobile-device-presets" \
  "$R/home/kali/.config/plasma-mobile" \
  "$R/home/kali/.local/share/gmobile/display-panels" \
  "$R/etc/systemd/system/multi-user.target.wants"
ln -sf /lib/systemd/system/bluetooth.service \
  "$R/etc/systemd/system/multi-user.target.wants/bluetooth.service" 2>/dev/null
# M5.70 BT DOWN RAW fix: AutoEnable + explicit hciconfig up
# service (bluetoothd alone left hci0 down, Hamza log).
mkdir -p "$R/etc/bluetooth"
printf '[General]\nAutoEnable=true\n[Policy]\nAutoEnable=true\n' > "$R/etc/bluetooth/main.conf"
# M5.74 BT EOPNOTSUPP(95) root cause (mainline traced):
# qca_check_bdaddr: chip BD == generic crnv21.bin NVM BD tag
# -> HCI_QUIRK_USE_BDADDR_PROPERTY, no local-bd-address in DT
# -> HCI_UNCONFIGURED -> hciconfig up = -EOPNOTSUPP, DOWN RAW,
# no default controller. Fix = mgmt SET_PUBLIC_ADDRESS
# (btmgmt public-addr) with persistent per-device address
# derived from machine-id (never hard-coded in repo), then
# kernel clears UNCONFIGURED + queues power_on.
cat > "$R/usr/local/sbin/oscaro-bt-up" <<'EOBTUP'
#!/bin/sh
# oscaro-bt-up M5.75: configure BD addr + power hci0
# (root, idempotent, logged). Timing audit vs M5.74:
# public-addr during HCI_AUTO_OFF grace (~2s after QCA
# setup, HCI_UP but mgmt counts off) can remove the mgmt
# index and never re-add it; bluetoothd AutoEnable racing
# the unconfigured controller can also claim/reject.
# Fix: wait out grace, stop bluetoothd, apply addr to
# unclaimed controller, power on, verify UP, rfkill
# power-cycle + retry x3, then start bluetoothd.
set +e
exec >>/var/log/oscaro-bt.log 2>&1
echo "=== oscaro-bt-up $(date -u) ==="
rfkill unblock bluetooth 2>/dev/null
for i in $(seq 1 30); do [ -e /sys/class/bluetooth/hci0 ] && break; sleep 1; done
ls -l /sys/class/bluetooth/ 2>&1
sleep 3
mkdir -p /var/lib/oscaro
ADDR=$(cat /var/lib/oscaro/bt-public-addr 2>/dev/null)
case "$ADDR" in 02:*|'') ADDR="";; esac
if [ -z "$ADDR" ]; then
  H=$(cat /etc/machine-id 2>/dev/null | tr -cd '0-9a-f' | cut -c1-12)
  [ ${#H} -lt 12 ] && H=$(od -An -tx1 -N6 /dev/urandom | tr -d ' \n')
  B1=$((0x$(echo $H|cut -c1-2) & 252)); [ "$B1" = 0 ] && B1=16
  ADDR=$(printf '%02x:%s:%s:%s:%s:%s' "$B1" "$(echo $H|cut -c3-4)" "$(echo $H|cut -c5-6)" "$(echo $H|cut -c7-8)" "$(echo $H|cut -c9-10)" "$(echo $H|cut -c11-12)")
  echo "$ADDR" > /var/lib/oscaro/bt-public-addr; sync
fi
echo "oscaro-bt-up addr=$ADDR btmgmt=$(command -v btmgmt || echo MISSING)"
command -v btmgmt >/dev/null 2>&1 || { echo "ERROR btmgmt missing (bluez): oscaro-fix-bt-brightness"; exit 0; }
systemctl stop bluetooth.service 2>&1
UP=0
for try in 1 2 3; do
  echo "-- bt try $try $(date -u)"
  rfkill unblock bluetooth 2>/dev/null; sleep 1
  btmgmt --index 0 public-addr "$ADDR" 2>&1; sleep 2
  btmgmt --index 0 power on 2>&1; sleep 2
  hciconfig hci0 up 2>&1; sleep 1
  hciconfig hci0 2>&1
  if hciconfig hci0 2>/dev/null | grep -q "UP"; then UP=1; break; fi
  echo "hci0 not UP, rfkill power-cycle"
  rfkill block bluetooth 2>/dev/null; sleep 2
  rfkill unblock bluetooth 2>/dev/null; sleep 4
done
systemctl start bluetooth.service 2>&1; sleep 2
bluetoothctl power on 2>&1
echo "oscaro-bt-up verdict UP=$UP"
hciconfig -a 2>&1
bluetoothctl show 2>&1 | head -8
sync; exit 0
EOBTUP
chmod 755 "$R/usr/local/sbin/oscaro-bt-up"
cat > "$R/etc/systemd/system/oscaro-bt-up.service" <<'EOBTU'
[Unit]
Description=Oscar o Bluetooth hci0 up
After=bluetooth.service
Wants=bluetooth.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/oscaro-bt-up
RemainAfterExit=yes
TimeoutStartSec=120
[Install]
WantedBy=multi-user.target
EOBTU
ln -sf /etc/systemd/system/oscaro-bt-up.service \
  "$R/etc/systemd/system/multi-user.target.wants/oscaro-bt-up.service"
# M5.58 upower: powerdevil waits on UPower; dropped by
# --no-install-recommends, service timed out (Type=dbus).
ln -sf /lib/systemd/system/upower.service \
  "$R/etc/systemd/system/multi-user.target.wants/upower.service" 2>/dev/null
# M5.60 upower.service failed to start (Hamza). Audit:
# unit Type=dbus BusName=org.freedesktop.UPower,
# ProtectSystem=strict + ReadWritePaths=/var/lib/upower:
# missing state dir = namespace setup fails before exec.
# polkitd never installed (--no-install-recommends).
# Battery bq27541-0 proven, chargers disabled (no driver)
# so power_supply has battery only - upower must still run.
mkdir -p $R/var/lib/upower $R/etc/systemd/system/upower.service.d
chmod 755 $R/var/lib/upower
cat > $R/etc/systemd/system/upower.service.d/oscaro.conf <<'EOUP'
[Unit]
After=dbus.service systemd-udevd.service
Wants=dbus.service
StartLimitIntervalSec=300
StartLimitBurst=5
[Service]
StateDirectory=upower
ExecStartPre=+/bin/mkdir -p /var/lib/upower
ExecStartPre=+/bin/chown root:root /var/lib/upower
# M5.69: 217/USER "Failed to set up user namespacing:
# Operation not permitted" (Hamza) - upstream sandbox
# (DynamicUser/PrivateUsers/Protect*) cannot run here.
# Run plain root, no namespaces.
DynamicUser=no
User=root
Group=root
PrivateUsers=false
PrivateTmp=false
ProtectSystem=false
ProtectHome=false
ProtectKernelTunables=false
ProtectControlGroups=false
ProtectHostname=false
LockPersonality=false
RestrictNamespaces=
SystemCallFilter=
ReadWritePaths=/var/lib/upower
TimeoutStartSec=60
Restart=on-failure
RestartSec=5
EOUP
mkdir -p $R/home/kali/.config/systemd/user/default.target.wants
ln -sf /usr/lib/systemd/user/plasma-powerdevil.service $R/home/kali/.config/systemd/user/default.target.wants/plasma-powerdevil.service 2>/dev/null
# M5.58 powerdevil start timeout: upstream unit Type=dbus
# BusName=org.kde.Solid.PowerManagement TimeoutSec=5s;
# Hamza journal: "start operation timed out" + restart x3.
# Slow first start (UPower/logind/KWin) needs longer.
mkdir -p "$R/home/kali/.config/systemd/user/plasma-powerdevil.service.d"
cat > "$R/home/kali/.config/systemd/user/plasma-powerdevil.service.d/oscaro.conf" <<'EOPDD'
[Unit]
StartLimitIntervalSec=300
StartLimitBurst=5
[Service]
Environment=QT_QPA_PLATFORM=offscreen
Environment=XDG_RUNTIME_DIR=/run/user/1000
TimeoutStartSec=60
TimeoutStopSec=10
Restart=on-failure
RestartSec=10
EOPDD
  # M5.59 powerdevil crash loop: autostarted via
  # default.target before any compositor, Qt defaulted to
  # xcb, "could not connect to display", ABRT restart x94
  # (Hamza journal). Wayland socket does not exist yet at
  # user-manager start (phosh socket name differs too), so
  # drop-in sets QT_QPA_PLATFORM=offscreen: brightness/
  # power via D-Bus+sysfs needs no display. RestartSec=10
  # + StartLimitBurst=5 stops any future crash loop.
  # Plasma log missing: kali cannot create files in
  # root-owned /var/log, exec redirect failed. Pre-create
  # both logs world-writable every boot.
  mkdir -p "$R/var/log"
  touch "$R/var/log/oscaro-plasma.log" "$R/var/log/oscaro-phosh.log"
  chmod 666 "$R/var/log/oscaro-plasma.log" "$R/var/log/oscaro-phosh.log"
printf 'SUBSYSTEM=="backlight", ACTION=="add", RUN+="/bin/chgrp video /sys/class/backlight/%%k/brightness", RUN+="/bin/chmod g+w /sys/class/backlight/%%k/brightness"\n' \
  > "$R/etc/udev/rules.d/99-oscaro-backlight.rules"
for g in video bluetooth input render netdev plugdev audio sudo seat; do
  grep -q "^$g:" "$R/etc/group" 2>/dev/null || continue
  grep -q "^$g:.*kali" "$R/etc/group" || \
    sed -i "s/^$g:\([^:]*:[^:]*:\)\(.*\)/$g:\1\2,kali/" "$R/etc/group"
  sed -i "s/^$g:\([^:]*:[^:]*:\),kali/$g:\1kali/" "$R/etc/group"
done
      # M5.63 Hamza photos: Phosh slider dead (Plasma worked),
      # polkit "Incorrect permissions on polkit-agent-helper-1
      # (needs to be setuid root)", battery tile 0%, WiFi auth
      # prompt. Root cause class: userdata image extraction
      # stripped setuid bits (make-userdata fixed sudo only),
      # udev backlight rule ACTION=add only, phosh on private
      # dbus-run-session bus. Repair EVERY boot, fail loud:
      for f in "$R"/usr/lib/polkit-1/polkit-agent-helper-1 \
               "$R"/usr/libexec/polkit-agent-helper-1 \
               "$R"/usr/bin/sudo "$R"/usr/bin/pkexec "$R"/usr/bin/su; do
        [ -e "$f" ] || continue
        chown root:root "$f" 2>/dev/null; chmod 4755 "$f" 2>/dev/null
        echo "M5.63 setuid: $(ls -l "$f")"
      done
      # polkit rules: kali is the phone owner, no auth prompts
      # for NM/upower/logind/bluetooth (JS rules + legacy pkla).
      mkdir -p "$R"/etc/polkit-1/rules.d \
        "$R"/etc/polkit-1/localauthority/50-local.d
      cat > "$R"/etc/polkit-1/rules.d/49-oscaro-kali.rules <<'EOPK'
polkit.addRule(function(action, subject) {
    if (subject.user == "kali" && (
        action.id.indexOf("org.freedesktop.NetworkManager.") == 0 ||
        action.id.indexOf("org.freedesktop.UPower.") == 0 ||
        action.id.indexOf("org.freedesktop.login1.") == 0 ||
        action.id.indexOf("org.bluez.") == 0)) {
        return polkit.Result.YES;
    }
});
EOPK
      cat > "$R"/etc/polkit-1/localauthority/50-local.d/49-oscaro-kali.pkla <<'EOPK2'
[Oscar o kali network/power]
Identity=unix-user:kali
Action=org.freedesktop.NetworkManager.*;org.freedesktop.UPower.*;org.freedesktop.login1.*;org.bluez.*
ResultAny=yes
ResultInactive=yes
ResultActive=yes
EOPK2
      # Backlight: udev add+change, group video writable; also
      # fix live sysfs now (init) / at boot (oscaro-perms svc),
      # phosh writes sysfs via logind session, powerdevil direct.
      printf 'SUBSYSTEM=="backlight", ACTION=="add|change", RUN+="/bin/chgrp video /sys/class/backlight/%%k/brightness", RUN+="/bin/chmod 664 /sys/class/backlight/%%k/brightness"\n' \
        > "$R"/etc/udev/rules.d/99-oscaro-backlight.rules
      cat > "$R"/usr/local/sbin/oscaro-perms <<'EOPERMS'
#!/bin/sh
# oscaro-perms: setuid + backlight + polkit repair (root, boot)
for f in /usr/lib/polkit-1/polkit-agent-helper-1 \
         /usr/libexec/polkit-agent-helper-1 \
         /usr/bin/sudo /usr/bin/pkexec /usr/bin/su; do
  [ -e "$f" ] || continue
  chown root:root "$f" 2>/dev/null; chmod 4755 "$f" 2>/dev/null
  ls -l "$f"
done
for b in /sys/class/backlight/*; do
  [ -e "$b/brightness" ] || continue
  chgrp video "$b/brightness" 2>/dev/null; chmod 666 "$b/brightness" 2>/dev/null
  ls -l "$b/brightness"; echo "$b type=$(cat $b/type 2>/dev/null) scale=$(cat $b/scale 2>/dev/null) cur=$(cat $b/brightness) max=$(cat $b/max_brightness)"
done
for d in /sys/class/power_supply/*; do
  [ -e "$d/uevent" ] && echo "-- $d" && grep -E "NAME|TYPE|STATUS|CAPACITY|PRESENT|ONLINE" "$d/uevent"
done
systemctl start polkit.service upower.service 2>/dev/null || true
loginctl list-sessions --no-legend 2>&1 | head -5
for sid in $(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}'); do loginctl show-session "$sid" -p Id -p Name -p Active -p Seat -p Type -p Class 2>&1; done
upower -e 2>&1 | head -10
EOPERMS
      chmod 755 "$R"/usr/local/sbin/oscaro-perms
      cat > "$R"/etc/systemd/system/oscaro-perms.service <<'EOPS'
[Unit]
Description=Oscar o setuid/backlight/polkit repair
After=systemd-udevd.service dbus.service
Before=phosh.service multi-user.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/oscaro-perms
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOPS
      ln -sf /etc/systemd/system/oscaro-perms.service \
        "$R"/etc/systemd/system/multi-user.target.wants/oscaro-perms.service
      ln -sf /lib/systemd/system/polkit.service \
        "$R"/etc/systemd/system/multi-user.target.wants/polkit.service 2>/dev/null
      # M5.64 Hamza: scale 2 scaled down everything, revert
      # previous DPI. Remove M5.63 ini, stock phoc.ini (300%),
      # gmobile cutout json kept below.
      rm -f "$R"/etc/phosh/oscaro-phoc.ini
      # M5.64 slider deeper: phosh writes backlight via logind
      # session (SetBrightness/TakeDevice, needs ACTIVE seat
      # session; tty7 never VT-switched + seatd bypass = session
      # inactive, Plasma powerdevil sysfs-direct worked) and/or
      # gsd-power (never started). Fixes: chvt 7 + UtmpIdentifier
      # in phosh.service drop-in, gsd-power user service enabled
      # + started in session script, uaccess ACL + 666 sysfs so
      # kali writes regardless of session/group cache.
      printf 'SUBSYSTEM=="backlight", ACTION=="add|change", TAG+="uaccess", RUN+="/bin/chgrp video /sys/class/backlight/%%k/brightness", RUN+="/bin/chmod 666 /sys/class/backlight/%%k/brightness"\n' \
        > "$R"/etc/udev/rules.d/99-oscaro-backlight.rules
      mkdir -p "$R"/home/kali/.config/systemd/user/default.target.wants
      rm -f "$R"/home/kali/.config/systemd/user/default.target.wants/gsd-power.service "$R"/home/kali/.config/systemd/user/default.target.wants/gsd-media-keys.service
      ln -sf /usr/lib/systemd/user/org.gnome.SettingsDaemon.Power.service "$R"/home/kali/.config/systemd/user/default.target.wants/org.gnome.SettingsDaemon.Power.service 2>/dev/null
      ln -sf /usr/lib/systemd/user/org.gnome.SettingsDaemon.MediaKeys.service "$R"/home/kali/.config/systemd/user/default.target.wants/org.gnome.SettingsDaemon.MediaKeys.service 2>/dev/null
      echo "M5.64 scale-revert/gsd-power/uaccess written"
cat > "$R/usr/share/plasma-mobile-device-presets/oneplus,nord-ce2-lite.conf" <<'EOPRESET'
[Panels][Top]
statusBarHeight=123
leftPadding=164
rightPadding=24
EOPRESET
for f in "$R/etc/xdg/plasmamobilerc" \
         "$R/home/kali/.config/plasmamobilerc" \
         "$R/home/kali/.config/plasma-mobile/plasmamobilerc"; do
  cat > "$f" <<'EOPMRC'
[Device]
device=oneplus,nord-ce2-lite
[Panels][WhenOnTop]
statusBarHeight=123
statusBarLeftPadding=164
statusBarRightPadding=24
EOPMRC
done
cat > "$R/home/kali/.local/share/gmobile/display-panels/oneplus,nord-ce2-lite.json" <<'EOGM'
{"name":"OnePlus Nord CE 2 Lite","x-res":1080,"y-res":2412,"width":68,"height":153,"corner-radii":[97,97,97,97],"cutouts":[{"name":"camera","path":"M 65,68.5 A 34,34 0 1,0 133,68.5 A 34,34 0 1,0 65,68.5 Z"}]}
EOGM
# Power button: turn screen off (64), never suspend (wake
# unproven). Only seed if absent, keep user changes.
if [ ! -f "$R/home/kali/.config/powerdevilrc" ]; then
  cat > "$R/home/kali/.config/powerdevilrc" <<'EOPD'
[AC][HandleButtonEvents]
powerButtonAction=64
[Battery][HandleButtonEvents]
powerButtonAction=64
[LowBattery][HandleButtonEvents]
powerButtonAction=64
[AC][SuspendAndShutdown]
PowerButtonAction=64
AutoSuspendAction=0
[Battery][SuspendAndShutdown]
PowerButtonAction=64
AutoSuspendAction=0
[LowBattery][SuspendAndShutdown]
PowerButtonAction=64
AutoSuspendAction=0
EOPD
fi
chown -R 1000:1000 "$R/home/kali/.config" "$R/home/kali/.local" 2>/dev/null
cat > "$R/usr/local/sbin/oscaro-bt" <<'EOBT'
#!/bin/sh
# oscaro-bt [--scan]: verbose BT verdict + unblock/power (root)
echo "== hci =="; ls -l /sys/class/bluetooth/ 2>&1
echo "== rfkill =="; rfkill list bluetooth 2>&1
echo "== bluez pkg/service =="
dpkg -l bluez 2>/dev/null | grep '^ii' || echo "MISSING bluez: oscaro-fix-bt-brightness"
systemctl status bluetooth.service --no-pager 2>&1 | head -5
echo "== firmware =="; ls -l /usr/lib/firmware/qca/ 2>&1
echo "== gpio69 swctrl =="; cat /sys/kernel/debug/gpio 2>/dev/null | grep -i "gpio-69\|swctrl" || echo "no debugfs gpio69"
rfkill unblock bluetooth 2>/dev/null
systemctl start bluetooth.service 2>/dev/null
# M5.70: hci0 QCA setup completed but DOWN RAW, no default
# controller (Hamza): bluetoothd never powered it. Force up.
# M5.74 UNCONFIGURED BD addr fix (see oscaro-bt-up)
/usr/local/sbin/oscaro-bt-up 2>&1; tail -n 30 /var/log/oscaro-bt.log 2>&1
hciconfig -a 2>&1
bluetoothctl show 2>&1
[ "$1" = "--scan" ] && timeout 15 bluetoothctl scan on 2>&1
echo "== serdev/uart =="; ls -l /sys/bus/serial/devices/ /dev/ttyHS* 2>&1; cat /sys/kernel/debug/gpio 2>/dev/null | grep -iE "gpio-69|swctrl|bluetooth"
echo "== regulators =="; grep -iE "l2|l9|l16|l21|l23|s5" /sys/kernel/debug/regulator/regulator_summary 2>/dev/null | head -20
echo "== journal =="; journalctl -u bluetooth.service --no-pager -n 30 2>&1
echo "== dmesg =="; dmesg | grep -iE "hci|bluetooth|qca|wcn3990|crbtfw|crnv|4a84000|ttyHS" | tail -40
EOBT
cat > "$R/usr/local/sbin/oscaro-brightness" <<'EOBL'
#!/bin/sh
# oscaro-brightness [0-100]: verbose show/set (root for set)
echo "== powerdevil =="
dpkg -l powerdevil 2>/dev/null | grep '^ii' || echo "MISSING powerdevil (Plasma slider dead): oscaro-fix-bt-brightness"
found=0
for b in /sys/class/backlight/*; do
  [ -e "$b/max_brightness" ] || continue
  found=1
  max=$(cat "$b/max_brightness"); cur=$(cat "$b/brightness")
  act=$(cat "$b/actual_brightness" 2>/dev/null); pwr=$(cat "$b/bl_power" 2>/dev/null)
  echo "$b cur=$cur actual=$act max=$max bl_power=$pwr $((cur*100/max))%"
  ls -l "$b/brightness"
  if [ -n "$1" ]; then
    echo $((max*$1/100)) > "$b/brightness" && echo "set $1% rc=0" || echo "set FAILED rc=$?"
    sleep 1; echo "after: cur=$(cat $b/brightness) actual=$(cat $b/actual_brightness 2>/dev/null)"
  fi
done
[ "$found" = 0 ] && echo "ERROR no /sys/class/backlight device"
echo "== slider chain =="
id kali; ls -ld /run/user/1000/bus 2>&1
pgrep -a powerdevil || echo "powerdevil NOT running (slider dead)"
echo "== upower =="
dpkg -l upower polkitd 2>/dev/null | grep '^ii' || echo "MISSING upower/polkitd: oscaro-fix-bt-brightness"
ls -ld /var/lib/upower 2>&1
systemctl status upower.service dbus.service polkit.service --no-pager 2>&1 | head -25
busctl status org.freedesktop.UPower 2>&1 | head -5
upower -e 2>&1; upower -d 2>&1 | head -40
echo "== power_supply =="; ls /sys/class/power_supply/ 2>&1
for d in /sys/class/power_supply/*; do [ -e "$d/uevent" ] && echo "-- $d" && grep -E "NAME|TYPE|STATUS|CAPACITY|PRESENT|ONLINE" "$d/uevent"; done
echo "== upower journal =="; journalctl -b -u upower.service --no-pager 2>&1 | tail -30
runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus systemctl --user status plasma-powerdevil.service --no-pager 2>&1 | head -8
runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus busctl --user status org.kde.Solid.PowerManagement 2>&1 | head -5
loginctl list-sessions --no-legend 2>&1 | head -5
for b in /sys/class/backlight/*; do [ -e "$b/brightness" ] && runuser -u kali -- test -w "$b/brightness" && echo "kali can write $b/brightness OK" || echo "kali CANNOT write $b/brightness"; done
echo "== gsd-power (phosh slider) =="
dpkg -l gnome-settings-daemon 2>/dev/null | grep '^ii' || echo "MISSING gnome-settings-daemon: oscaro-fix-bt-brightness"
ls -l /usr/lib/systemd/user/org.gnome.SettingsDaemon.Power.service 2>&1
runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus systemctl --user status org.gnome.SettingsDaemon.Power.service --no-pager 2>&1 | head -8
runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus gdbus call --session --dest org.gnome.SettingsDaemon.Power --object-path /org/gnome/SettingsDaemon/Power --method org.freedesktop.DBus.Properties.Get org.gnome.SettingsDaemon.Power.Screen Brightness 2>&1
for b in /sys/class/backlight/*; do [ -e "$b/type" ] && echo "$b type=$(cat $b/type) scale=$(cat $b/scale 2>/dev/null)"; done
for sid in $(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}'); do loginctl show-session "$sid" -p Id -p Name -p Active -p Seat -p Type -p Class 2>&1; done
echo "== setuid/polkit =="; ls -l /usr/lib/polkit-1/polkit-agent-helper-1 /usr/bin/sudo /usr/bin/pkexec 2>&1
cat /etc/polkit-1/rules.d/49-oscaro-kali.rules 2>&1 | head -5
loginctl list-sessions --no-legend 2>&1; loginctl show-session $(loginctl list-sessions --no-legend 2>/dev/null | awk 'NR==1{print $1}') -p Active -p Seat -p Type 2>&1
echo "== dmesg =="; dmesg | grep -iE "ili7807s: bl|backlight" | tail -20
EOBL
cat > "$R/usr/local/sbin/oscaro-clock" <<'EOCLOCK'
#!/bin/sh
# oscaro-clock: set system clock from HTTP Date, write RTC.
# RTC raw counter reads 1971 until set; apt sqv rejects
# InRelease "Not live until" while clock behind. Try curl,
# wget, python3 against several hosts, validate year, fail
# loud. Also run at boot (oscaro-clock.service) + timesyncd.
echo "clock before: $(date -u) rtc: $(hwclock -r 2>&1)"
hdr=""
for url in http://kali.download/kali/dists/kali-rolling/InRelease \
           http://deb.debian.org/debian/dists/bookworm/InRelease \
           http://connectivitycheck.gstatic.com/generate_204 \
           http://neverssl.com/; do
  if command -v curl >/dev/null 2>&1; then
    hdr=$(curl -sI --max-time 10 "$url" 2>/dev/null | tr -d '\r' | sed -n 's/^[Dd]ate:[[:space:]]*//p' | head -1)
  fi
  if [ -z "$hdr" ] && command -v wget >/dev/null 2>&1; then
    hdr=$(wget -q -S --spider --timeout=10 "$url" 2>&1 | tr -d '\r' | sed -n 's/^[[:space:]]*[Dd]ate:[[:space:]]*//p' | head -1)
  fi
  if [ -z "$hdr" ] && command -v python3 >/dev/null 2>&1; then
    hdr=$(python3 -c "import urllib.request,sys; print(urllib.request.urlopen(sys.argv[1],timeout=10).headers.get('Date',''))" "$url" 2>/dev/null)
  fi
  [ -n "$hdr" ] && echo "HTTP Date $hdr from $url" && break
  echo "no Date header from $url"
done
if [ -n "$hdr" ]; then
  date -u -s "$hdr" || echo "ERROR date -s failed: $hdr" >&2
else
  echo "ERROR no HTTP Date from any host (WiFi up? oscaro-wifi scan)" >&2
fi
echo "clock after: $(date -u)"
if [ "$(date -u +%Y)" -lt 2026 ]; then
  echo "ERROR clock still behind: $(date -u)" >&2; exit 1
fi
# M5.70: RTC regs TZ read-only (EPERM); persist epoch so
# init restores approx clock next boot before network.
mkdir -p /var/lib/oscaro; date -u +%s > /var/lib/oscaro/last-clock
timedatectl set-ntp true 2>/dev/null
systemctl restart systemd-timesyncd 2>/dev/null || true
if hwclock --systohc --utc --verbose; then
  echo "RTC written OK: $(hwclock -r 2>&1)"
else
  echo "ERROR hwclock --systohc failed rc=$? (allow-set-time DT? ls -l /dev/rtc*)" >&2
  ls -l /dev/rtc* 2>&1; dmesg | grep -i rtc | tail -10
  exit 1
fi
EOCLOCK
      chmod 755 "$R/usr/local/sbin/oscaro-clock"
      mkdir -p "$R/usr/local/bin"; ln -sf /usr/local/sbin/oscaro-clock "$R/usr/local/bin/oscaro-clock" 2>/dev/null
      cat > "$R/etc/systemd/system/oscaro-clock.service" <<'EOCS'
[Unit]
Description=Oscar o HTTP-Date clock + RTC write
After=network-online.target NetworkManager.service
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/oscaro-clock
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOCS
      ln -sf /etc/systemd/system/oscaro-clock.service \
        "$R/etc/systemd/system/multi-user.target.wants/oscaro-clock.service"
      cat > "$R/usr/local/sbin/oscaro-fix-bt-brightness" <<'EOFIX'
#!/bin/sh
# oscaro-fix-bt-brightness: install daemons Plasma slider/BT need.
# His manual apt line omitted these (--no-install-recommends).
# M5.57: apt update used to abort this script (set -e) when
# sqv rejected InRelease (RTC behind, "Not live until") so
# bluez never installed. Never abort on update; install from
# existing indexes, verify every package, fail loud at end.
[ "$(id -u)" = 0 ] || { echo "ERROR run as root" >&2; exit 1; }
echo "date: $(date -u)"; timedatectl set-ntp true 2>/dev/null
# M5.66 clock first: sqv rejects InRelease "Not live until"
# when RTC behind; Check-Date=false does not stop sqv.
# Set clock from HTTP Date header, persist to RTC.
mkdir -p /var/lib/dpkg /var/cache/apt/archives/partial /var/lib/apt/lists/partial
touch /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock
# M5.69: wget-only '^  Date:' grep never matched on device
# (clock stayed Dec 24, sqv still rejected). oscaro-clock
# tries curl/wget/python3, validates, hwclock --systohc -v.
oscaro-clock || /usr/local/sbin/oscaro-clock || echo "WARN oscaro-clock failed, apt may reject InRelease"
mkdir -p /etc/apt/apt.conf.d
printf 'deb http://kali.download/kali kali-rolling main contrib non-free non-free-firmware\n' > /etc/apt/sources.list
printf 'APT::Sandbox::User "root";\nAcquire::ForceIPv4 "true";\nAcquire::Check-Date "false";\nAcquire::Check-Valid-Until "false";\n' > /etc/apt/apt.conf.d/99oscaro
apt-get update || echo "WARN apt update failed (clock/index), trying install anyway"
# M5.58: ONE apt line with maliit-keyboard aborted the whole
# install on Hamza device (apt Hit kali.download, then
# "Unable to locate package maliit-keyboard"): Plasma 6.7 /
# Kali rolling arm64 replaced maliit with plasma-keyboard
# 6.7.4-3, so bluez/rfkill never installed. Install essential
# packages INDIVIDUALLY, fail loud only on those; keyboard is
# optional, first candidate that exists wins, never fatal.
# upower essential too: powerdevil (Type=dbus, BusName
# org.kde.Solid.PowerManagement) timed out starting without
# it (--no-install-recommends dropped the Recommends).
export DEBIAN_FRONTEND=noninteractive
for pkg in bluez powerdevil rfkill upower polkitd gnome-settings-daemon util-linux-extra; do
  echo "== install $pkg =="
  apt-get install -y --no-install-recommends "$pkg" || {
    echo "WARN $pkg install failed, dpkg configure + retry"
    dpkg --configure -a 2>/dev/null
    apt-get install -y -f --no-install-recommends "$pkg" || echo "WARN $pkg still failed"
  }
done
kb=""
for pkg in plasma-keyboard maliit-keyboard; do
  cand=$(apt-cache policy "$pkg" 2>/dev/null | awk '/Candidate:/{print $2}')
  if [ -n "$cand" ] && [ "$cand" != "(none)" ]; then
    echo "== install keyboard $pkg ($cand, optional) =="
    apt-get install -y --no-install-recommends "$pkg" && kb="$pkg" && break
    echo "WARN keyboard $pkg failed, trying next"
  else
    echo "keyboard $pkg: no candidate, skipping"
  fi
done
[ -n "$kb" ] && echo "keyboard OK: $kb" || echo "WARN no on-screen keyboard installed (optional, BT/slider unaffected)"
# M5.80 Plymouth boot animation, optional like keyboard:
# missing/failed = plain boot, never fatal to BT/slider.
apt-get install -y --no-install-recommends plymouth plymouth-themes || echo "WARN plymouth install failed (optional, plain boot)"
fail=""
for pkg in bluez powerdevil rfkill upower polkitd gnome-settings-daemon util-linux-extra; do
  dpkg -l "$pkg" 2>/dev/null | grep -q '^ii' || fail="$fail $pkg"
done
[ -n "$fail" ] && { echo "ERROR essential still missing:$fail - check date/WiFi, rerun" >&2; exit 1; }
systemctl enable --now bluetooth.service || { echo "ERROR bluetooth.service failed"; systemctl status bluetooth.service --no-pager; exit 1; }
mkdir -p /var/lib/upower; chown root:root /var/lib/upower; chmod 755 /var/lib/upower
systemctl daemon-reload
systemctl enable --now polkit.service || echo "WARN polkit.service start failed (dbus-activated, may still work)"
systemctl reset-failed upower.service 2>/dev/null
if systemctl enable --now upower.service; then
  echo "upower OK: $(busctl status org.freedesktop.UPower 2>/dev/null | head -1)"
  upower -e 2>&1
else
  echo "ERROR upower.service failed to start:" >&2
  systemctl status upower.service --no-pager 2>&1 | head -20
  journalctl -b -u upower.service --no-pager 2>&1 | tail -30
  ls -ld /var/lib/upower; ls /sys/class/power_supply/ 2>&1
  exit 1
fi
rfkill unblock bluetooth || true
# Slider backend: powerdevil user service for kali. M5.58
# drop-in (written every boot) gives Type=dbus start 60s:
# upstream TimeoutSec=5s timed out on this device.
runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus systemctl --user daemon-reload 2>/dev/null
runuser -u kali -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus systemctl --user restart plasma-powerdevil.service 2>/dev/null || echo "WARN powerdevil user service restart failed (starts with Plasma)"
sleep 2; pgrep -a powerdevil || echo "WARN powerdevil not running yet: journalctl --user -u plasma-powerdevil -n 30"
for f in /usr/lib/polkit-1/polkit-agent-helper-1 /usr/libexec/polkit-agent-helper-1 /usr/bin/sudo /usr/bin/pkexec /usr/bin/su; do
  [ -e "$f" ] && chown root:root "$f" && chmod 4755 "$f" && ls -l "$f"
done
oscaro-perms 2>/dev/null || /usr/local/sbin/oscaro-perms 2>/dev/null || true
systemctl restart polkit.service upower.service NetworkManager.service 2>/dev/null || true
oscaro-clock || /usr/local/sbin/oscaro-clock || echo "WARN oscaro-clock still failing"
echo "OK bluez+powerdevil+upower installed. Now: oscaro-bt --scan"
echo "restart Plasma for slider: oscaro-session plasma"
EOFIX
chmod 755 "$R/usr/local/sbin/oscaro-bt" "$R/usr/local/sbin/oscaro-brightness" "$R/usr/local/sbin/oscaro-fix-bt-brightness"
# M5.54 share phone WiFi -> PC over USB gadget (init parity).
mkdir -p "$R/usr/local/bin"
cat > "$R/usr/local/sbin/oscaro-usb-internet" <<'EOUSB'
#!/bin/sh
# oscaro-usb-internet [--off]  (root, on phone)
# Share phone WiFi internet to PC over USB gadget ethernet:
# phone usb0=172.16.42.1, PC=172.16.42.2, NAT usb0 -> wlan0.
# PC side: sudo bash scripts/pc-usb-internet.sh
PHONE=172.16.42.1; PC=172.16.42.2; NET=172.16.42.0/24
if [ "$1" = "--off" ]; then
  iptables -t nat -D POSTROUTING -s $NET -o wlan0 -j MASQUERADE 2>/dev/null
  iptables -D FORWARD -i usb0 -o wlan0 -j ACCEPT 2>/dev/null
  iptables -D FORWARD -i wlan0 -o usb0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null
  nft delete table inet oscaro_usb 2>/dev/null
  [ -f /run/oscaro-usb-dhcp.pid ] && kill $(cat /run/oscaro-usb-dhcp.pid) 2>/dev/null
  rm -f /run/oscaro-usb-dhcp.pid
  echo 0 > /proc/sys/net/ipv4/ip_forward 2>/dev/null
  echo "usb internet OFF (forwarding+NAT+DHCP removed)"
  exit 0
fi
[ -e /sys/class/net/usb0 ] || { echo "ERROR no usb0 gadget iface"; exit 1; }
[ -e /sys/class/net/wlan0 ] || { echo "ERROR no wlan0 - connect WiFi first: oscaro-wifi scan"; exit 1; }
ip addr add $PHONE/24 dev usb0 2>/dev/null
ip link set usb0 up
echo 1 > /proc/sys/net/ipv4/ip_forward || { echo "ERROR cannot enable ip_forward"; exit 1; }
# NAT + forwarding, idempotent: nft preferred, iptables fallback
if command -v nft >/dev/null 2>&1; then
  nft delete table inet oscaro_usb 2>/dev/null
  nft add table inet oscaro_usb
  nft add chain inet oscaro_usb postrouting '{ type nat hook postrouting priority 100; }'
  nft add rule inet oscaro_usb postrouting ip saddr $NET oifname wlan0 masquerade
  nft add chain inet oscaro_usb forward '{ type filter hook forward priority 0; }'
  nft add rule inet oscaro_usb forward iifname usb0 oifname wlan0 accept
  nft add rule inet oscaro_usb forward iifname wlan0 oifname usb0 ct state related,established accept
  echo "NAT: nft oscaro_usb usb0->wlan0"
elif command -v iptables >/dev/null 2>&1; then
  iptables -t nat -C POSTROUTING -s $NET -o wlan0 -j MASQUERADE 2>/dev/null || \
    iptables -t nat -A POSTROUTING -s $NET -o wlan0 -j MASQUERADE
  iptables -C FORWARD -i usb0 -o wlan0 -j ACCEPT 2>/dev/null || \
    iptables -A FORWARD -i usb0 -o wlan0 -j ACCEPT
  iptables -C FORWARD -i wlan0 -o usb0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || \
    iptables -A FORWARD -i wlan0 -o usb0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
  echo "NAT: iptables usb0->wlan0"
else
  echo "ERROR no nft/iptables: apt install -y nftables"; exit 1
fi
# DHCP for PC (initramfs udhcpd dies at switch_root)
[ -f /run/oscaro-usb-dhcp.pid ] && kill $(cat /run/oscaro-usb-dhcp.pid) 2>/dev/null
if command -v dnsmasq >/dev/null 2>&1; then
  dnsmasq --interface=usb0 --bind-interfaces --except-interface=lo \
    --dhcp-range=$PC,172.16.42.10,255.255.255.0,12h \
    --dhcp-option=3,$PHONE --dhcp-option=6,1.1.1.1,8.8.8.8 \
    --pid-file=/run/oscaro-usb-dhcp.pid --no-resolv --no-hosts
  echo "DHCP: dnsmasq $PC-172.16.42.10 gw=$PHONE dns=1.1.1.1"
elif command -v udhcpd >/dev/null 2>&1; then
  printf 'start %s\nend 172.16.42.10\ninterface usb0\noption subnet 255.255.255.0\noption router %s\noption dns 1.1.1.1 8.8.8.8\n' $PC $PHONE > /run/oscaro-udhcpd.conf
  mkdir -p /var/lib/misc; touch /var/lib/misc/udhcpd.leases
  udhcpd /run/oscaro-udhcpd.conf && echo "DHCP: udhcpd $PC-172.16.42.10 gw=$PHONE dns=1.1.1.1"
else
  echo "WARN no dnsmasq/udhcpd - PC must use static $PC/24 (pc-usb-internet.sh does)"
fi
ip addr show usb0 | grep inet
ip route | grep -E "default|172.16.42"
ping -c1 -W3 $PC >/dev/null 2>&1 && echo "PC reachable $PC" || echo "PC not yet $PC - run on PC: sudo bash scripts/pc-usb-internet.sh"
ping -c1 -W3 1.1.1.1 >/dev/null 2>&1 && echo "phone internet OK" || echo "WARN phone itself has no internet - check WiFi"
echo "usb internet ON: PC gw=$PHONE dns=1.1.1.1  (off: oscaro-usb-internet --off)"
EOUSB
chmod 755 "$R/usr/local/sbin/oscaro-usb-internet"
ln -sf /usr/local/sbin/oscaro-usb-internet "$R/usr/local/bin/oscaro-usb-internet"
echo "M5.50 userspace: bt/backlight/plasma-preset/gmobile written"
# M5.51 grow userdata fs to full partition (init parity):
# systemd oneshot + helper; initramfs also grows online pre-systemd.
cat > "$R/usr/local/sbin/oscaro-grow" <<'EOGROW'
#!/bin/sh
# oscaro-grow: grow root fs to full userdata partition (root)
# M5.62 df verify: verdict if fs extends full partition
# (no-space fix: apt must not hit "No space left" at 8G).
df -h /
resize2fs /dev/disk/by-partlabel/userdata
echo "resize2fs rc=$?"
df -h /
PART_BYTES=$(blockdev --getsize64 /dev/disk/by-partlabel/userdata 2>/dev/null)
DF_KB=$(df -k / 2>/dev/null | awk 'NR==2{print $2}')
DF_BYTES=$((DF_KB * 1024))
echo "oscaro-grow df verify partition_bytes=$PART_BYTES fs_bytes=$DF_BYTES"
if [ -n "$PART_BYTES" ] && [ "$PART_BYTES" -gt 0 ] && \
   [ "$DF_BYTES" -lt $((PART_BYTES * 95 / 100)) ]; then
  echo "oscaro-grow ERROR userdata still not full size (no-space risk)"
else
  echo "oscaro-grow userdata full size OK"
fi
exit 0
EOGROW
chmod 755 "$R/usr/local/sbin/oscaro-grow"
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
cat > "$R/etc/systemd/system/oscaro-grow-rootfs.service" <<'EOGS'
[Unit]
Description=Grow Kali rootfs to full userdata partition
After=local-fs.target
Before=multi-user.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/oscaro-grow
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOGS
ln -sf /etc/systemd/system/oscaro-grow-rootfs.service \
  "$R/etc/systemd/system/multi-user.target.wants/oscaro-grow-rootfs.service"
echo "M5.51 userspace: oscaro-grow + grow-rootfs service written"
# M5.33 logind parity with initramfs/init (M5.15): power key must
# not suspend (phosh locks, wake unproven); ignore idle too.
mkdir -p "$R/etc/systemd/logind.conf.d"
cat > "$R/etc/systemd/logind.conf.d/oscaro.conf" <<'EOL'
[Login]
NAutoVTs=0
ReserveVT=7
HandlePowerKey=ignore
HandlePowerKeyLongPress=ignore
HandleSuspendKey=ignore
HandleHibernateKey=ignore
HandleLidSwitch=ignore
IdleAction=ignore
EOL
printf '[Journal]\nStorage=persistent\nSystemMaxUse=200M\n' > "$R/etc/systemd/journald.conf.d/oscaro.conf"
chmod 2755 "$R/var/log/journal" 2>/dev/null || chmod 755 "$R/var/log/journal"
mkdir -p "$R/etc/systemd/system/graphical.target.wants" "$R/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/phosh.service "$R/etc/systemd/system/graphical.target.wants/phosh.service"
ln -sf /usr/lib/systemd/system/seatd.service "$R/etc/systemd/system/multi-user.target.wants/seatd.service" 2>/dev/null || true
mkdir -p "$R/var/lib/systemd/linger"; touch "$R/var/lib/systemd/linger/kali"
ln -sf /usr/lib/systemd/system/NetworkManager.service "$R/etc/systemd/system/multi-user.target.wants/NetworkManager.service" 2>/dev/null || true
cat > "$R/usr/local/sbin/oscaro-gui-log" <<'EOGL'
#!/bin/sh
# M5.77 short gui log: verdict lines only, no flood.
echo "== gui $(date -u) sel=$(cat /etc/oscaro-session 2>/dev/null) =="
systemctl is-active phosh.service seatd.service oscaro-gui-watchdog.service 2>&1
pgrep -a 'phoc|phosh|kwin|plasmashell|seatd' || echo "no gui procs"
df -h / 2>&1 | tail -1; date -u; hwclock -r 2>&1
for b in /sys/class/power_supply/*/capacity; do echo "battery $b=$(cat $b 2>/dev/null)% status=$(cat ${b%capacity}status 2>/dev/null)"; done
echo "== phosh log tail =="; tail -n 25 /var/log/oscaro-phosh.log 2>&1
echo "== watchdog =="; tail -n 10 /var/log/oscaro-gui-watchdog.log 2>&1
echo "== journal =="; journalctl -b -u phosh -u oscaro-gui-watchdog --no-pager 2>&1 | tail -n 15
command -v coredumpctl >/dev/null 2>&1 && coredumpctl list --no-pager 2>&1 | tail -n 5
EOGL
chmod 755 "$R/usr/local/sbin/oscaro-gui-log"
cat > "$R/usr/local/sbin/oscaro-gui-watchdog" <<'EOWD'
#!/bin/sh
# M5.77 external GUI watchdog: restarted launcher hung
# 8min single-task, no phoc/phosh, systemd Restart never
# fired because main process alive. If sel=phosh, service
# active, but no phoc proc for 3 checks (45s), restart it.
exec >>/var/log/oscaro-gui-watchdog.log 2>&1
echo "watchdog start $(date)"
miss=0
while :; do
  sleep 15
  SEL=$(cat /etc/oscaro-session 2>/dev/null || echo phosh)
  [ "$SEL" = phosh ] || { miss=0; continue; }
  if pgrep -x phoc >/dev/null 2>&1 || pgrep -x phosh >/dev/null 2>&1; then miss=0; continue; fi
  if systemctl is-active --quiet phosh.service; then
    miss=$((miss+1)); echo "watchdog: phosh.service active, no phoc, miss=$miss $(date)"
    if [ "$miss" -ge 3 ]; then
      echo "ERROR watchdog: no phoc 45s, restarting phosh.service $(date)"
      echo "oscaro M5.77 gui-watchdog restart phosh (no phoc)" > /dev/kmsg 2>/dev/null
      timeout 20 systemctl restart phosh.service; echo "watchdog restart rc=$? $(date)"; miss=0; sleep 45
    fi
  else
    miss=0
  fi
done
EOWD
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
cat > "$R/etc/systemd/system/oscaro-gui-watchdog.service" <<'EOWU'
[Unit]
Description=oscaro GUI watchdog (restart hung phosh launcher)
After=phosh.service
[Service]
ExecStart=/usr/local/sbin/oscaro-gui-watchdog
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
EOWU
chmod 755 "$R/usr/local/sbin/oscaro-gui-watchdog"
ln -sf /etc/systemd/system/oscaro-gui-watchdog.service "$R/etc/systemd/system/multi-user.target.wants/oscaro-gui-watchdog.service"
touch "$R/var/log/oscaro-gui-watchdog.log"; chmod 666 "$R/var/log/oscaro-gui-watchdog.log"
ln -sf graphical.target "$R/etc/systemd/system/default.target"
rm -f "$R/etc/systemd/system/multi-user.target.wants/oscaro-watchdog.service"
# gdm3 pulled by gnome-session deps: Phosh is the shell, gdm must not run
rm -f "$R/etc/systemd/system/display-manager.service"
ln -sf /dev/null "$R/etc/systemd/system/gdm3.service"
ln -sf /dev/null "$R/etc/systemd/system/gdm.service"
ln -sf /dev/null "$R/etc/systemd/system/getty@tty7.service"
# sudo fixed
chown root:root "$R/usr/bin/sudo"; chmod 4755 "$R/usr/bin/sudo"
# no credentials: wifi/NM connections, histories, ssh host keys regenerated on device? keep host keys out
rm -f "$R"/etc/NetworkManager/system-connections/* "$R"/etc/ssh/ssh_host_* "$R/root/.bash_history" "$R/home/kali/.bash_history" "$R/home/kali/.zsh_history" 2>/dev/null || true
printf 'oscaro m5.13-full kali phosh gui gnome-session\n' > "$R/etc/oscaro-rootfs"
# clean apt cache/lists size
rm -rf "$R/var/cache/apt/archives/"*.deb "$R/var/lib/apt/lists/"* 2>/dev/null || true
mkdir -p "$R/var/lib/apt/lists/partial" "$R/var/cache/apt/archives/partial"
echo overlay-ok
ls -l "$R/usr/local/sbin/oscaro-phosh-"* "$R/usr/bin/sudo" "$R/usr/bin/gnome-session"
cat "$R/etc/apt/sources.list" "$R/etc/apt/apt.conf.d/99oscaro"

# M5.80 Kali boot animation (Plymouth theme "oscaro").
# Custom busybox initramfs carries no plymouth binary/libs,
# so splash starts under systemd from the rootfs (fbcon
# logs show until then; no quiet added, logs stay visible
# for debugging). Theme+conf+helpers rewritten every boot.
# Fallback: plymouth missing/failing = plain boot, GUI
# untouched (no Requires, timeouts on start AND quit,
# quit ordered Before phosh so phoc gets DRM master).
mkdir -p "$R/usr/share/plymouth/themes/oscaro" "$R/etc/plymouth" "$R/usr/local/sbin"
cat > "$R/usr/share/plymouth/themes/oscaro/oscaro.plymouth" <<'EOPL'
[Plymouth Theme]
Name=oscaro Kali
Description=Kali NetHunter Pro boot animation for oscaro
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/oscaro
ScriptFile=/usr/share/plymouth/themes/oscaro/oscaro.script
EOPL
cat > "$R/usr/share/plymouth/themes/oscaro/oscaro.script" <<'EOPS'
# oscaro Kali boot animation: dark bg, KALI wordmark,
# pulsing subtitle, progress bar driven by boot progress
# with a time-based fallback sweep.
Window.SetBackgroundTopColor(0.02, 0.03, 0.06);
Window.SetBackgroundBottomColor(0.0, 0.0, 0.0);
cx = Window.GetWidth() / 2;
cy = Window.GetHeight() / 2;

logo = Image.Text("KALI", 0.35, 0.75, 1.0, 1, "Sans Bold 96");
logo_sprite = Sprite(logo);
logo_sprite.SetX(cx - logo.GetWidth() / 2);
logo_sprite.SetY(cy - logo.GetHeight());

sub = Image.Text("NetHunter Pro - oscaro", 0.85, 0.9, 0.95, 1, "Sans 28");
sub_sprite = Sprite(sub);
sub_sprite.SetX(cx - sub.GetWidth() / 2);
sub_sprite.SetY(cy + 20);

bar_y = cy + 110;
progress = 0;
ticks = 0;
bar_sprite = Sprite();
last_cells = -1;

fun draw_bar(frac) {
  if (frac < 0) frac = 0;
  if (frac > 1) frac = 1;
  cells = Math.Int(frac * 40);
  if (cells == last_cells) return;
  last_cells = cells;
  text = "";
  for (i = 0; i < cells; i++) text += "█";
  for (i = cells; i < 40; i++) text += "░";
  img = Image.Text(text, 0.35, 0.75, 1.0, 1, "Sans 24");
  bar_sprite.SetImage(img);
  bar_sprite.SetX(cx - img.GetWidth() / 2);
  bar_sprite.SetY(bar_y);
}
draw_bar(0.02);

fun refresh() {
  ticks++;
  sub_sprite.SetOpacity(0.55 + 0.45 * Math.Sin(ticks / 8));
  if (progress <= 0.02 && ticks % 5 == 0) {
    draw_bar(0.02 + 0.9 * ((ticks % 150) / 150));
  }
}
Plymouth.SetRefreshFunction(refresh);

fun boot_progress(duration, frac) {
  progress = frac;
  draw_bar(frac);
}
Plymouth.SetBootProgressFunction(boot_progress);

fun message(text) {
  msg = Image.Text(text, 0.7, 0.75, 0.8, 1, "Sans 20");
  msg_sprite = Sprite(msg);
  msg_sprite.SetX(cx - msg.GetWidth() / 2);
  msg_sprite.SetY(bar_y + 40);
}
Plymouth.SetMessageFunction(message);
EOPS
cat > "$R/etc/plymouth/plymouthd.conf" <<'EOPC'
[Daemon]
Theme=oscaro
ShowDelay=0
DeviceTimeout=5
EOPC
cat > "$R/usr/local/sbin/oscaro-plymouth" <<'EOPH'
#!/bin/sh
# M5.80 oscaro-plymouth start|quit|status. Fail-soft:
# plymouth absent/failing never blocks boot or GUI.
exec >>/var/log/oscaro-plymouth.log 2>&1
echo "oscaro-plymouth $1 $(date -u)"
case "$1" in
start)
  command -v plymouthd >/dev/null 2>&1 || { echo "plymouthd missing, plain boot (oscaro-plymouth-install)"; exit 0; }
  [ -f /usr/share/plymouth/themes/oscaro/oscaro.plymouth ] || { echo "oscaro theme missing, plain boot"; exit 0; }
  timeout 5 plymouthd --mode=boot --pid-file=/run/plymouth/pid || { echo "plymouthd start rc=$?, plain boot"; exit 0; }
  timeout 5 plymouth show-splash || echo "show-splash rc=$?"
  echo "splash shown"
  ;;
quit)
  command -v plymouth >/dev/null 2>&1 || exit 0
  timeout 5 plymouth quit || echo "plymouth quit rc=$?"
  echo "splash quit (DRM free for phoc)"
  ;;
status)
  command -v plymouth >/dev/null 2>&1 && timeout 5 plymouth --ping && echo "plymouth running" || echo "plymouth not running"
  ls -l /usr/share/plymouth/themes/oscaro/ 2>&1; cat /etc/plymouth/plymouthd.conf 2>&1
  ;;
*) echo "usage: oscaro-plymouth start|quit|status"; exit 1;;
esac
exit 0
EOPH
cat > "$R/usr/local/sbin/oscaro-plymouth-install" <<'EOPI'
#!/bin/sh
# M5.80 install Plymouth + oscaro theme (optional, fail-soft).
[ "$(id -u)" = 0 ] || { echo "ERROR run as root" >&2; exit 1; }
oscaro-clock 2>/dev/null || /usr/local/sbin/oscaro-clock 2>/dev/null || echo "WARN oscaro-clock failed"
export DEBIAN_FRONTEND=noninteractive
apt-get update || echo "WARN apt update failed, trying install anyway"
for pkg in plymouth plymouth-themes; do
  echo "== install $pkg (optional) =="
  apt-get install -y --no-install-recommends "$pkg" || echo "WARN $pkg install failed"
done
if command -v plymouth-set-default-theme >/dev/null 2>&1; then
  plymouth-set-default-theme oscaro || echo "WARN set-default-theme failed (plymouthd.conf already Theme=oscaro)"
fi
dpkg -l plymouth 2>/dev/null | grep '^ii' || { echo "ERROR plymouth still missing, boot stays plain (GUI unaffected)"; exit 1; }
echo "OK plymouth installed, theme oscaro. Reboot to see Kali boot animation."
EOPI
chmod 755 "$R/usr/local/sbin/oscaro-plymouth" "$R/usr/local/sbin/oscaro-plymouth-install"
cat > "$R/etc/systemd/system/oscaro-plymouth.service" <<'EOPU'
[Unit]
Description=oscaro Kali boot animation (Plymouth)
DefaultDependencies=no
After=systemd-udevd.service
Before=phosh.service graphical.target
[Service]
Type=oneshot
RemainAfterExit=yes
TimeoutStartSec=10
ExecStart=/usr/local/sbin/oscaro-plymouth start
[Install]
WantedBy=graphical.target
EOPU
cat > "$R/etc/systemd/system/oscaro-plymouth-quit.service" <<'EOPQ'
[Unit]
Description=Quit oscaro Plymouth splash before GUI
DefaultDependencies=no
After=oscaro-plymouth.service
Before=phosh.service
[Service]
Type=oneshot
TimeoutStartSec=10
ExecStart=/usr/local/sbin/oscaro-plymouth quit
[Install]
WantedBy=graphical.target
EOPQ
mkdir -p "$R/etc/systemd/system/graphical.target.wants"
ln -sf /etc/systemd/system/oscaro-plymouth.service "$R/etc/systemd/system/graphical.target.wants/oscaro-plymouth.service"
ln -sf /etc/systemd/system/oscaro-plymouth-quit.service "$R/etc/systemd/system/graphical.target.wants/oscaro-plymouth-quit.service"
touch "$R/var/log/oscaro-plymouth.log" 2>/dev/null; chmod 666 "$R/var/log/oscaro-plymouth.log" 2>/dev/null
echo "OSCARO M5.80 plymouth theme oscaro written (plymouthd in rootfs: $([ -x "$R/usr/sbin/plymouthd" ] || [ -x "$R/sbin/plymouthd" ] && echo yes || echo no-fallback-plain-boot))"
