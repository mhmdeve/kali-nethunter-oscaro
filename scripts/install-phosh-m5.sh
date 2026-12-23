#!/bin/sh
# install-phosh-m5.sh -- Oscar o (OnePlus Nord CE 2 Lite, SM6375) M5 part C
#
# Run INSIDE Kali on the phone, over ssh (USB gadget 172.16.42.1 or Wi-Fi):
#   scp install-phosh-m5.sh root@172.16.42.1:/root/
#   ssh root@172.16.42.1 'sh /root/install-phosh-m5.sh --yes'
# Options:
#   --yes            do not prompt (resize2fs to full userdata is included)
#   --skip-resize    skip resize2fs/tune2fs journal step
#   --start-now      start seatd/NetworkManager/phosh immediately (default:
#                    enable only, reboot to start -- starting NM/phosh over
#                    the ssh session you are using can drop that session)
#   --with-gnome-shell  also install gnome-shell (NOT needed: phosh IS the
#                    shell, phoc is its compositor; gnome-shell only adds
#                    ~hundreds of MB and a competing session. Off by default)
#
# Prerequisites (M4.3 state): Kali booted from userdata, Wi-Fi internet up.
#
# HONEST GPU STATE on the M4 kernel -- read before expecting acceleration:
#   config/oscaro-m4.config:  # CONFIG_DRM_MSM is not set
#                             CONFIG_DRM_SIMPLEDRM=y, SYSFB_SIMPLEFB=y
#   dts/...-m4.1.dts:         gpu@5900000, gmu@596a000, dispcc@5f00000
#                             all status = "disabled"
# So today phoc can only use simpledrm (bootloader splash framebuffer) with
# Mesa llvmpipe software rendering: Phosh should come up, slowly, IF phoc
# accepts the simpledrm KMS device. Freedreno (libgl1-mesa-dri /
# mesa-vulkan-drivers, installed below so the rootfs is ready) only binds
# once an M5 kernel enables DRM_MSM + the GPU/GMU nodes + a619 firmware.
# See docs/GPU-PHOSH-M5.md for the exact DTS/config enable list.
# Touch likewise has no mainline SPI Ilitek driver yet, so first Phosh
# boot may be display-only; ssh + tty2 fallback below stay available.
#
# Idempotent: safe to re-run. Never touches ssh, oscaro-net, or usb0.
set -u
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a

YES=0; SKIP_RESIZE=0; START_NOW=0; WITH_GNOME=0
for a in "$@"; do
  case "$a" in
    --yes) YES=1 ;;
    --skip-resize) SKIP_RESIZE=1 ;;
    --start-now) START_NOW=1 ;;
    --with-gnome-shell) WITH_GNOME=1 ;;
    -h|--help) sed -n '2,40p' "$0"; exit 0 ;;
    *) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
  esac
done

log()  { printf '\n== %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

[ "$(id -u)" = 0 ] || die "run as root inside Kali (ssh root@172.16.42.1)"
[ "$(uname -m)" = aarch64 ] || warn "uname -m is $(uname -m), expected aarch64"
grep -qiE 'kali|debian' /etc/os-release 2>/dev/null \
  || warn "/etc/os-release does not look like Kali/Debian"
have apt-get || die "apt-get not found -- is this the Kali rootfs?"
have systemctl || die "systemctl not found -- systemd rootfs expected"

# ---------------------------------------------------------------- preflight
log "Preflight: display / GPU / input as the kernel sees them now"
ls -l /dev/dri/ /dev/fb0 2>/dev/null || warn "no /dev/dri or /dev/fb0"
for c in /sys/class/drm/card[0-9]; do
  [ -e "$c" ] || continue
  printf '%s driver=%s status=%s\n' "$c" \
    "$(basename "$(readlink "$c/device/driver" 2>/dev/null)" 2>/dev/null)" \
    "$(cat "$c"/card*-*/status 2>/dev/null | tr '\n' ' ')"
done
ls /dev/input/event* 2>/dev/null || warn "no /dev/input/event* (touch not bound yet?)"
dmesg 2>/dev/null | grep -iE 'msm|adreno|gmu|simpledrm|firmware.*(a619|a615|a630)' \
  | tail -n 20 || true
df -h / | tail -n 1

# ------------------------------------------------- resize userdata + journal
# M4.3 image: 4G ext4, no journal, on the much larger userdata partition.
# Online resize2fs grows it to the partition; tune2fs -j then adds the
# journal (order per out-m4.3/README-TEST-M4.3.md). Grow-only, but it does
# claim the whole userdata partition for Kali -- hence the prompt.
if [ "$SKIP_RESIZE" = 0 ]; then
  ROOTDEV=$(findmnt -no SOURCE / 2>/dev/null || echo /dev/disk/by-partlabel/userdata)
  log "Root filesystem: $ROOTDEV"
  if [ "$YES" = 0 ]; then
    printf 'resize2fs %s to full partition + add journal if missing? [y/N] ' "$ROOTDEV"
    read -r ans || ans=n
    case "$ans" in y|Y|yes) ;; *) echo "skipping resize (use --skip-resize to silence)"; SKIP_RESIZE=1 ;; esac
  fi
  if [ "$SKIP_RESIZE" = 0 ]; then
    have resize2fs || apt-get install -y e2fsprogs || die "e2fsprogs install failed"
    resize2fs "$ROOTDEV" || warn "resize2fs failed (already full size? see output above)"
    if dumpe2fs -h "$ROOTDEV" 2>/dev/null | grep -q 'has_journal'; then
      echo "journal: already present"
    else
      echo "journal: absent, adding with tune2fs -j"
      tune2fs -j "$ROOTDEV" \
        || warn "tune2fs -j failed on mounted fs; retry offline from initramfs/fastboot userdata image"
    fi
    df -h / | tail -n 1
  fi
fi

# ---------------------------------------------------------------- apt install
log "apt-get update (needs the M4.3 Wi-Fi internet)"
apt-get update || die "apt-get update failed -- check wlan0 route/DNS first"

# Minimal Phosh stack. phosh pulls phoc + feedbackd + gnome-settings-daemon
# bits via Depends/Recommends; squeekboard is the on-screen keyboard.
# Mesa: libgl1-mesa-dri = freedreno Gallium (Adreno 619) + llvmpipe fallback,
# mesa-vulkan-drivers = Turnip (freedreno Vulkan) + lavapipe fallback.
CORE="phosh phoc squeekboard seatd network-manager dbus-user-session \
libgl1-mesa-dri libegl-mesa0 libgles2 mesa-vulkan-drivers libdrm2 \
e2fsprogs util-linux sudo"
log "Installing: $CORE"
# shellcheck disable=SC2086
apt-get install -y $CORE || die "core install failed -- see apt output above"

if [ "$WITH_GNOME" = 1 ]; then
  log "Installing gnome-shell (explicit --with-gnome-shell only)"
  apt-get install -y gnome-shell || warn "gnome-shell install failed (Phosh does not need it)"
fi

# ------------------------------------------------------- a619 GPU firmware
# Mainline a6xx catalog, qcom,sm6375 / chip 0x06010901 (a619):
#   SQE a630_sqe.fw, GMU a619_gmu.bin, zap a615_zap.mdt (+ .b00.. segments)
# a630_sqe.fw ships in linux-firmware qcom/ -> Kali/Debian
# firmware-qcom-soc. a619_gmu.bin/a615_zap.* are in upstream
# linux-firmware but may be absent from Debian's package (zap is
# device-signed); script checks and warns -- fallback is copying those
# two from linux-firmware / the phone's own vendor firmware, local use.
# They are only consumed once DRM_MSM + gpu/gmu nodes
# are enabled in an M5 kernel, but install+verify now so the rootfs is ready.
log "GPU firmware check (Adreno 619: a619_gmu.bin, a630_sqe.fw, a615_zap.mdt)"
fw_missing=0
for f in a619_gmu.bin a630_sqe.fw a615_zap.mdt; do
  if [ -e "/lib/firmware/qcom/$f" ] || [ -e "/usr/lib/firmware/qcom/$f" ]; then
    echo "  ok      qcom/$f"
  else
    echo "  MISSING qcom/$f"; fw_missing=1
  fi
done
if [ "$fw_missing" = 1 ]; then
  apt-get install -y firmware-qcom-soc \
    || warn "firmware-qcom-soc install failed; a619 firmware still missing"
  for f in a619_gmu.bin a630_sqe.fw a615_zap.mdt; do
    ls -l "/lib/firmware/qcom/$f" "/usr/lib/firmware/qcom/$f" 2>/dev/null \
      || warn "still missing qcom/$f -- copy from linux-firmware qcom/ or vendor firmware (zap is device-signed)"
  done
fi
ls /lib/firmware/qcom/a615_zap.* /usr/lib/firmware/qcom/a615_zap.* 2>/dev/null | head

# ---------------------------------------------------------------- kali user
log "User 'kali' (Phosh autologin target)"
if id kali >/dev/null 2>&1; then
  echo "kali exists (uid $(id -u kali)); password left untouched"
else
  useradd -m -u 1000 -s /bin/bash kali || die "useradd kali failed"
  # default password redacted in repo; set interactively: passwd kali
  warn "set kali password: passwd kali"
fi
for g in video render input seat netdev audio plugdev sudo; do
  getent group "$g" >/dev/null 2>&1 && usermod -aG "$g" kali
done
id kali
loginctl enable-linger kali 2>/dev/null || true

# ------------------------------------------- NetworkManager, keep usb0 ours
# NM must not take over the USB gadget link (172.16.42.1 ssh fallback).
mkdir -p /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/oscaro.conf <<'EOF'
[keyfile]
unmanaged-devices=interface-name:usb0
EOF
systemctl enable NetworkManager.service seatd.service \
  || warn "enabling NetworkManager/seatd failed"
# Do not start NM now by default: it may reconfigure wlan0 and drop this
# ssh session mid-install. It starts on reboot; saved Wi-Fi should be
# re-joined via: nmcli dev wifi connect <SSID> password <pass>

# ------------------------------------------------------ Phosh autologin unit
# Debian/Kali phosh ships phosh.service (runs phosh-session as uid 1000).
# Prefer it, with an override pinning User=kali + seatd + software-render
# allowance for simpledrm. Only if the packaged unit is absent, write our
# own equivalent. Either way: tty1 = Phosh, tty2 = plain getty fallback.
mkdir -p /etc/systemd/system/phosh.service.d
cat > /etc/systemd/system/phosh.service.d/oscaro.conf <<'EOF'
[Unit]
After=seatd.service systemd-user-sessions.service
Wants=seatd.service
StartLimitIntervalSec=120
StartLimitBurst=3

[Service]
User=kali
# Packaged unit: capsh wrapper + ExecStartPost chvt 7 + TTYVHangup=yes
# -> phosh-session killed by SIGHUP instantly on device (M5.4 full).
# Direct start, no chvt, no vhangup.
ExecStart=
ExecStart=/usr/bin/phosh-session
ExecStartPost=
TTYPath=/dev/tty7
TTYReset=no
TTYVHangup=no
TTYVTDisallocate=no
StandardInput=tty
StandardOutput=journal
StandardError=journal
PAMName=login
Environment=LIBSEAT_BACKEND=seatd
Environment=WLR_RENDERER=pixman
Environment=WLR_RENDERER_ALLOW_SOFTWARE=1
Environment=WLR_NO_HARDWARE_CURSORS=1
Environment=LIBGL_ALWAYS_SOFTWARE=1
Environment=GALLIUM_DRIVER=llvmpipe
Environment=MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
Environment=__GLX_VENDOR_LIBRARY_NAME=mesa
Environment=XDG_SESSION_TYPE=wayland
Environment=XDG_CURRENT_DESKTOP=Phosh:GNOME
Restart=on-failure
RestartSec=5
EOF
if ! systemctl cat phosh.service >/dev/null 2>&1; then
  warn "no packaged phosh.service; writing /etc/systemd/system/phosh.service"
  cat > /etc/systemd/system/phosh.service <<'EOF'
[Unit]
Description=Phosh mobile shell (oscaro M5)
Conflicts=getty@tty1.service
After=seatd.service systemd-user-sessions.service
Wants=seatd.service

[Service]
User=kali
TTYPath=/dev/tty1
StandardInput=tty
StandardOutput=journal
StandardError=journal
PAMName=login
Environment=LIBSEAT_BACKEND=seatd
Environment=WLR_RENDERER_ALLOW_SOFTWARE=1
Environment=XDG_SESSION_TYPE=wayland
Environment=XDG_CURRENT_DESKTOP=Phosh:GNOME
ExecStart=/usr/bin/phosh-session
Restart=on-failure
RestartSec=3

[Install]
WantedBy=graphical.target
EOF
fi
# systemd RuntimeWatchdogSec owns /dev/watchdog; the old petter
# service loops 'Device or resource busy' -- disable it.
mkdir -p /etc/systemd/system.conf.d
printf '[Manager]\nRuntimeWatchdogSec=15\nRebootWatchdogSec=2min\n' > /etc/systemd/system.conf.d/oscaro.conf
systemctl disable --now oscaro-watchdog.service 2>/dev/null || true
systemctl daemon-reload
systemctl enable phosh.service || die "enabling phosh.service failed"
systemctl set-default graphical.target || warn "set-default graphical.target failed"

# Fallback tty: oscaro-display owns tty2 with its banner loop and would
# fight both Phosh (chvt) and a getty, so disable it and put a real login
# getty on tty2. ssh (usb0 + wlan0) is untouched and remains the main
# recovery path:  systemctl disable phosh && reboot
systemctl disable oscaro-display.service 2>/dev/null || true
systemctl enable getty@tty2.service || warn "enabling getty@tty2 failed"

# On-screen keyboard: prefer squeekboard if alternatives exist, and turn
# the GNOME a11y OSK flag on for the kali user (best effort, no session yet).
if have update-alternatives; then
  update-alternatives --set Phosh-OSK /usr/bin/squeekboard 2>/dev/null \
    || echo "Phosh-OSK alternative not settable (single OSK installed is fine)"
fi
su - kali -c 'dbus-run-session gsettings set \
  org.gnome.desktop.a11y.applications screen-keyboard-enabled true' \
  2>/dev/null || echo "gsettings OSK flag deferred to first Phosh session"

# ------------------------------------------------------------------- report
log "Result"
systemctl is-enabled phosh.service seatd.service NetworkManager.service \
  getty@tty2.service 2>/dev/null || true
ls -l /dev/dri/ 2>/dev/null || true
if ls /dev/dri/renderD* >/dev/null 2>&1; then
  echo "GPU: render node present -- freedreno/Turnip can bind (M5 kernel path)"
else
  echo "GPU: NO render node -- M4 kernel has DRM_MSM off + gpu/gmu disabled,"
  echo "     Phosh will use simpledrm + llvmpipe software rendering."
  echo "     Enable list: docs/GPU-PHOSH-M5.md (kernel/DTS work, not this script)"
fi
cat <<'EOF'

Next:
  reboot
  # expect: Phosh on screen (software-rendered on M4 kernel), tty2 login,
  # ssh root@172.16.42.1 still up. Join Wi-Fi under NM if needed:
  nmcli dev wifi list
  nmcli dev wifi connect <SSID> password <pass>
Debug:   journalctl -b -u phosh -u seatd --no-pager | tail -n 100
Undo:    systemctl disable phosh; systemctl set-default multi-user.target; reboot
EOF

if [ "$START_NOW" = 1 ]; then
  log "Starting seatd, NetworkManager, phosh now (--start-now; ssh may drop)"
  systemctl start seatd.service || warn "seatd start failed"
  systemctl start NetworkManager.service || warn "NetworkManager start failed"
  systemctl start phosh.service || warn "phosh start failed -- journalctl -u phosh"
fi
echo "install-phosh-m5: done"
