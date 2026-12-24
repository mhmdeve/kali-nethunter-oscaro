#!/bin/bash
# Oscar o: install KDE Plasma Mobile option (run ON PHONE as root).
# Phosh stays default; switch with: oscaro-session plasma|phosh|status
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run as root on the phone" >&2; exit 1; }
# Kali mirror + apt sandbox workaround proven on device (M5).
sed -i 's|http.kali.org|kali.download|g' /etc/apt/sources.list 2>/dev/null || true
# Phone clock can be behind (RTC not set): apt then rejects the
# repo InRelease as "Not live until ..." and silently uses stale
# indexes, so current packages look missing (seen 2026-12-24:
# keyboard / kirigami "Unable to locate"). Sync NTP first.
echo "date before sync: $(date -u)"
timedatectl set-ntp true 2>/dev/null || true
systemctl restart systemd-timesyncd 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" = yes ] && break
  sleep 2
done
echo "date after sync:  $(date -u)"
APT_OPTS=(-o APT::Sandbox::User=root)
if ! apt-get "${APT_OPTS[@]}" update; then
  echo "apt update failed (clock still wrong?); retrying without date checks" >&2
  APT_OPTS+=(-o Acquire::Check-Date=false -o Acquire::Check-Valid-Until=false)
  apt-get "${APT_OPTS[@]}" update
fi
# Plasma 6 / KF6 package names (Kali rolling): plasma-workspace
# replaces obsolete plasma-workspace-wayland, kirigami QML module
# is qml6-module-org-kde-kirigami (not qml-module-*).
# M5.50: powerdevil + bluez are only Recommends, and this script
# installs --no-install-recommends, so they were missing: no
# brightness slider action, no power-button handling, no BT
# applet/service. Name them (and rfkill) explicitly.
# M5.58: maliit-keyboard has NO candidate in Kali rolling
# arm64 (Plasma 6.7 replaced it with plasma-keyboard
# 6.7.4-3); naming it aborted the whole apt install, so
# bluez/rfkill never landed. Keyboard optional + separate.
# upower named: powerdevil Type=dbus start timed out
# without it (--no-install-recommends).
PKGS=(plasma-mobile plasma-workspace kwin-wayland plasma-nm
      plasma-pa xwayland powerdevil bluez rfkill upower polkitd
      qml6-module-org-kde-kirigami)
missing=()
for p in "${PKGS[@]}"; do
  cand=$(apt-cache policy "$p" | awk '/Candidate:/{print $2}')
  [ -n "$cand" ] && [ "$cand" != "(none)" ] || missing+=("$p")
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "no install candidate for: ${missing[*]}" >&2
  echo "check date ($(date -u)), Wi-Fi and apt update output above" >&2
  exit 1
fi
export DEBIAN_FRONTEND=noninteractive
apt-get "${APT_OPTS[@]}" install -y --no-install-recommends "${PKGS[@]}" || {
  echo "plasma-mobile install failed; trying core Plasma Wayland set" >&2
  apt-get "${APT_OPTS[@]}" install -y --no-install-recommends \
    plasma-workspace kwin-wayland xwayland powerdevil bluez rfkill upower polkitd
}
# Optional on-screen keyboard, individually, never fatal.
kb=""
for p in plasma-keyboard maliit-keyboard; do
  cand=$(apt-cache policy "$p" | awk '/Candidate:/{print $2}')
  [ -n "$cand" ] && [ "$cand" != "(none)" ] || { echo "keyboard $p: no candidate, skipping"; continue; }
  apt-get "${APT_OPTS[@]}" install -y --no-install-recommends "$p" && kb="$p" && break
  echo "WARN keyboard $p install failed, trying next" >&2
done
[ -n "$kb" ] && echo "keyboard OK: $kb" || echo "WARN no on-screen keyboard (optional)" >&2
systemctl enable --now bluetooth.service 2>/dev/null || true
mkdir -p /var/lib/upower; systemctl daemon-reload 2>/dev/null; systemctl reset-failed upower.service 2>/dev/null; systemctl enable --now upower.service 2>/dev/null || { echo "WARN upower failed: journalctl -b -u upower.service --no-pager | tail -30"; }
rfkill unblock bluetooth 2>/dev/null || true
command -v startplasmamobile || command -v startplasma-wayland
# M5.53 fail loud: black screen if any of these missing.
for c in kwin_wayland plasmashell; do
  command -v "$c" >/dev/null 2>&1 || { echo "ERROR $c missing after install" >&2; exit 1; }
done
for p in powerdevil bluez rfkill upower; do
  dpkg -s "$p" >/dev/null 2>&1 || { echo "ERROR essential package $p missing after install" >&2; exit 1; }
done
command -v plasma-keyboard >/dev/null 2>&1 || command -v maliit-keyboard >/dev/null 2>&1 || echo "WARN no keyboard binary (optional)" >&2
echo "plasma verify OK: startplasmamobile kwin_wayland plasmashell powerdevil bluez rfkill upower keyboard=${kb:-none}"
ls /sys/class/bluetooth/ 2>/dev/null; bluetoothctl show 2>/dev/null | head -5 || true
echo "KDE Plasma installed. Switch: oscaro-session plasma"
echo "Back to Phosh:              oscaro-session phosh"
if [ "${1:-}" = "--select" ]; then oscaro-session plasma; fi
