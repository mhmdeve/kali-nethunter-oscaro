#!/bin/bash
# Oscar o: install KDE Plasma Mobile option (run ON PHONE as root).
# Phosh stays default; switch with: oscaro-session plasma|phosh|status
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run as root on the phone" >&2; exit 1; }
# Kali mirror + apt sandbox workaround proven on device (M5).
sed -i 's|http.kali.org|kali.download|g' /etc/apt/sources.list 2>/dev/null || true
apt-get -o APT::Sandbox::User=root update
DEBIAN_FRONTEND=noninteractive apt-get -o APT::Sandbox::User=root \
  install -y --no-install-recommends \
  plasma-mobile plasma-workspace-wayland kwin-wayland \
  plasma-nm plasma-pa xwayland maliit-keyboard \
  qml-module-org-kde-kirigami || {
  echo "plasma-mobile install failed; trying core Plasma Wayland set" >&2
  DEBIAN_FRONTEND=noninteractive apt-get -o APT::Sandbox::User=root \
    install -y --no-install-recommends \
    plasma-workspace-wayland kwin-wayland xwayland
}
command -v startplasmamobile || command -v startplasma-wayland
echo "KDE Plasma installed. Switch: oscaro-session plasma"
echo "Back to Phosh:              oscaro-session phosh"
if [ "${1:-}" = "--select" ]; then oscaro-session plasma; fi
