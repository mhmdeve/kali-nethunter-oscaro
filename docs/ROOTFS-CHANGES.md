# Kali rootfs — all changes made

Sources: `initramfs/init`, `scripts/apply-rootfs-overlay.sh`,
`scripts/install-phosh-m5.sh`, `scripts/install-kde-plasma.sh`,
`scripts/make-userdata-rootfs-image.sh`.

Two kinds: baked into rootfs image, and rewritten into
rootfs by initramfs every boot (manual edits to those
files are overwritten next boot).

## Base system / packages
- Kali GNU/Linux Rolling arm64 on userdata; user `kali`
  UID 1000, hostname `oscaro`, marker `/etc/oscaro-rootfs`,
  `/sbin/init` -> systemd.
- GUI: phosh, phoc, gnome-session, gnome-settings-daemon,
  squeekboard, seatd, network-manager, dbus-user-session,
  sudo, Mesa (libgl1-mesa-dri, libegl-mesa0, libgles2,
  mesa-vulkan-drivers, libdrm2), e2fsprogs, util-linux.
- KDE Plasma Mobile (installed on device): plasma-mobile,
  plasma-workspace, kwin-wayland, plasma-nm, plasma-pa,
  xwayland, plasma-keyboard (optional; maliit-keyboard has
  no Kali arm64 candidate since Plasma 6.7, M5.58),
  powerdevil, bluez, rfkill, upower,
  qml6-module-org-kde-kirigami.

## Filesystem / userdata
- Image shipped 8G ext4 (metadata_csum, 64bit, no journal —
  fastboot sparse can corrupt shipped journal) on 125G
  userdata; init creates journal (`tune2fs -j`) if missing.
  Note: initramfs lacks e2fsprogs, so init e2fsck/tune2fs
  calls can be no-ops (found M5.51 audit).
- Root mount `rw,noatime,data=ordered,barrier=1,commit=5`;
  `/etc/fstab` rewritten every boot to userdata by-partlabel.
- M5.51 auto-grow: init runs rootfs `resize2fs` in chroot
  (/dev+/proc bound, online grow) every boot, no-op when
  full; fallback `oscaro-grow-rootfs.service` + `oscaro-grow`.
- Perms: `/ /etc /usr /usr/local*` 755 (old 2770 traverse
  bug), setgid stripped, sudo root:root 4755.

## Apt / DNS / clock / network (every boot + overlay)
- `/etc/apt/sources.list`: `deb http://kali.download/kali
  kali-rolling main contrib non-free non-free-firmware`
- `/etc/apt/apt.conf.d/99oscaro`: Sandbox root, ForceIPv4,
  Check-Date/Check-Valid-Until false (RTC behind -> apt
  "Not live until"; signatures still verified).
- systemd-timesyncd enabled; resolv.conf 8.8.8.8/1.1.1.1
  (overlay); proxy line removed from /etc/hosts;
  ld.so.preload + qemu-aarch64-static removed if present.
- NetworkManager enabled; usb0 unmanaged
  (`/etc/NetworkManager/conf.d/oscaro.conf`).
- SSH root+password login allowed (overlay); host keys +
  saved Wi-Fi + shell histories removed from shipped image.

## Firmware into /usr/lib/firmware (every boot)
- GPU: `qcom/a615_zap.{mdt,elf,b00,b01,b02}` (extracted
  read-only from vendor erofs in super, never in git),
  `qcom/a630_sqe.fw` (exact vendor copy).
- Modem/WLAN: `qcom/sm6375/oscaro/modem.*`,
  `wlanmdsp.mbn`, `modem_pr/`.
- Wi-Fi: `ath10k/WCN3990/hw1.0/{board-2,firmware-5}.bin`.
- BT: `qca/crbtfw21.tlv`, `qca/crnv21.bin`.
- `regulatory.db` + `.p7s`.

## Modem / Wi-Fi helpers
- Static `/usr/local/sbin/rmtfs` (`-r -P -s -v`, read-only
  EFS) + `tqftpserv`; `oscaro-modem.service` +
  `oscaro-tqftpserv.service` enabled, auto-restart.
- `oscaro-wifi scan` / `oscaro-wifi "SSID" "PASS"`.

## GPU gate
- Zap+GPU OK -> `/etc/oscaro-gpu-ok`, phosh gles2/freedreno.
- Not OK -> marker removed, udev `renderD128 MODE=0000`,
  phosh pixman+llvmpipe (stops adreno fault loops).

## Phosh session (every boot)
- `oscaro-phosh-debug`, `oscaro-phosh-session`,
  `phosh.service.d/oscaro.conf`, log `/var/log/oscaro-phosh.log`.
- Runs as kali after seatd, tty7, TTYReset/VHangup/
  VTDisallocate=no, PAMName=login, Restart=always 5s,
  start limit 3/120s, `GLYCIN_DISABLE_SANDBOX=i-know-the-risks`
  (also `/etc/environment.d/oscaro-glycin.conf`; glycin/
  bubblewrap SVG loader crashed phosh).
- Env: HOME, XDG_RUNTIME_DIR=/run/user/1000, wayland,
  Phosh:GNOME, LIBSEAT_BACKEND=seatd, WLR_BACKENDS=drm,libinput,
  WLR_DRM_DEVICES=/dev/dri/card1, WLR_RENDERER=gles2,
  ALLOW_SOFTWARE=1, NO_HARDWARE_CURSORS=1, DRM_NO_MODIFIERS=1,
  gmobile cutout overlay. Starts squeekboard, exec phosh.
- `PHOC_DEBUG=all` removed — that was pink screen root
  cause (phoc damage-tracking magenta overlay, M5.32).

## KDE Plasma session (every boot)
- `oscaro-plasma-session`, `oscaro-session-launcher`,
  `oscaro-session {plasma|phosh|status}`, choice in
  `/etc/oscaro-session` (created phosh if missing,
  survives reboot), log `/var/log/oscaro-plasma.log`.
- Env: KDE desktop, QT_QPA_PLATFORM=wayland,
  PLASMA_PLATFORM=phone:handset, mobileshell.
  Runs startplasmamobile / startplasma-wayland / phosh fallback.

## Camera cutout / status-bar padding
- Plasma preset `oneplus,nord-ce2-lite.conf`:
  statusBarHeight=123, leftPadding=164, rightPadding=24;
  plasmamobilerc in /etc/xdg + ~/.config (x2).
- Phosh gmobile JSON: 1080x2412, corner 97, cutout
  circle centre 99,68.5 r34 (Lineage overlay exact).

## BT / brightness / power / groups (every boot)
- bluetooth.service enabled; backlight udev rule
  (video group write); kali in video/bluetooth/input/
  render (+ seat/netdev/audio/plugdev/sudo from installer).
- Helpers `oscaro-bt` (unblock+scan), `oscaro-brightness [0-100]`.
- powerdevilrc seeded if absent: power=screen-off (64),
  no auto-suspend. Logind: power/suspend/hibernate/lid/
  idle all ignore (shell handles lock/screen-off).

## systemd defaults
- graphical.target default; phosh, seatd, NetworkManager,
  timesyncd, bluetooth, modem, tqftpserv, grow-rootfs enabled.
- gdm3/gdm masked; display-manager symlink removed.
- Watchdog off (Runtime/RebootWatchdogSec=0); persistent
  journal 200M; getty@tty2 fallback; old display banner off.

## Diagnostic
- `oscaro-color-bars`: RGB bands to /dev/fb0 (pink-era tool).

## Rewritten every boot (edits lost)
fstab, apt sources+99oscaro, glycin env, phosh override,
systemd/logind conf, all oscaro-* helpers + rmtfs/tqftpserv,
firmware tree, gpu-ok marker or no-GPU udev rule, Plasma
preset/plasmamobilerc/gmobile JSON, backlight rule,
service enable symlinks.

## Preserved
`/etc/oscaro-session`, powerdevilrc once created, packages,
home files, Wi-Fi connections, normal rootfs data.

## Not rootfs (kernel/initramfs side)
USB gadget 172.16.42.1, telnet shell, watchdog petting,
zap extraction, modem start pre-systemd, display PM hold,
kernel/DTS display/touch/GPU-voltage/BT-GPIO fixes.
