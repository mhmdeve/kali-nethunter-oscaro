#!/bin/bash
# Write a Kali (or any arm64 systemd) rootfs to the oscaro SD card.
# SAFE ROUTE: phone userdata/super/UFS are never touched; rootfs lives
# on microSD mmcblk0p1 (ext4, label OSCARO_ROOT). M3 init switch_roots
# only if /etc/oscaro-rootfs marker + /sbin/init exist on that partition.
# Bypass on phone with cmdline oscaro.nosdroot -> initramfs telnet shell.
#
# Usage (on PC, SD card in reader):
#   sudo bash write-kali-sd-rootfs.sh --check /dev/sdX
#   sudo bash write-kali-sd-rootfs.sh /dev/sdX kali-rootfs.tar.xz
#   sudo bash write-kali-sd-rootfs.sh /dev/sdX /path/to/rootfs-dir
# Rootfs source: Kali ARM64 rootfs tarball (kali.org/get-kali/#kali-arm)
# or debootstrap --arch=arm64 kali-rolling. Must contain /sbin/init
# (systemd) and /lib/firmware (install firmware-atheros + firmware-qcom
# equivalents / linux-firmware ath10k+qca files, see FIRMWARE-M3.md).
set -euo pipefail

usage() { sed -n '2,20p' "$0"; exit "${1:-0}"; }
[ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ] && usage 0
CHECK=0
[ "${1:-}" = "--check" ] && { CHECK=1; shift; }
DEV="${1:-}"; SRC="${2:-}"
[ -n "$DEV" ] || usage 1
[ -b "$DEV" ] || { echo "ERROR: $DEV is not a block device"; exit 1; }
# Refuse whole-disk-looking system devices: must be removable or mmc
BASE=$(basename "$DEV")
if [ -e "/sys/block/$BASE/removable" ]; then
  REM=$(cat "/sys/block/$BASE/removable")
else
  REM=0
fi
case "$BASE" in mmcblk*) REM=1;; esac
SIZE=$(lsblk -bdno SIZE "$DEV" 2>/dev/null || echo 0)
MODEL=$(lsblk -dno MODEL "$DEV" 2>/dev/null || true)
echo "Device: $DEV  size=$SIZE bytes  removable=$REM  model=$MODEL"
lsblk "$DEV" || true
if [ "$REM" != "1" ]; then
  echo "ERROR: $DEV is not removable - refusing (protects PC disk)."
  echo "If this really is the SD reader, re-check device name with lsblk."
  exit 1
fi
# Refuse if any partition of DEV is mounted as / or /home
if mount | grep -E "^${DEV}p?[0-9]* on /(|home|boot) " >/dev/null; then
  echo "ERROR: $DEV hosts a system mount - refusing."; exit 1
fi
[ "$CHECK" = "1" ] && { echo "CHECK OK: $DEV looks like a removable SD target (nothing written)."; exit 0; }
[ -n "$SRC" ] || { echo "ERROR: give rootfs tarball or directory"; usage 1; }
[ -e "$SRC" ] || { echo "ERROR: source $SRC not found"; exit 1; }
[ "$(id -u)" = "0" ] || { echo "ERROR: run with sudo"; exit 1; }
for t in sfdisk mkfs.ext4 tar; do command -v $t >/dev/null || { echo "missing tool: $t"; exit 1; }; done

echo
echo "!!! ALL DATA ON $DEV WILL BE ERASED !!!"
read -r -p "Type ERASE to continue: " ANS
[ "$ANS" = "ERASE" ] || { echo "Aborted."; exit 1; }

umount "${DEV}"* 2>/dev/null || true
# Single partition, whole card (phone SD was 7.38GiB; bigger is fine)
printf 'label: dos\n, , L, *\n' | sfdisk "$DEV"
sleep 1; partprobe "$DEV" 2>/dev/null || true; sleep 1
case "$DEV" in *mmcblk*|*nvme*) PART="${DEV}p1";; *) PART="${DEV}1";; esac
[ -b "$PART" ] || { echo "ERROR: partition $PART did not appear"; exit 1; }
mkfs.ext4 -F -L OSCARO_ROOT "$PART"

MNT=$(mktemp -d)
mount "$PART" "$MNT"
trap 'umount "$MNT" 2>/dev/null || true; rmdir "$MNT" 2>/dev/null || true' EXIT
echo "Extracting rootfs from $SRC ..."
if [ -d "$SRC" ]; then
  cp -a "$SRC"/. "$MNT"/
else
  tar -xpf "$SRC" -C "$MNT"
fi
# Some Kali tarballs nest rootfs/ - flatten if needed
if [ ! -x "$MNT/sbin/init" ] && [ -x "$MNT/rootfs/sbin/init" ]; then
  echo "Flattening nested rootfs/ ..."
  cp -a "$MNT/rootfs"/. "$MNT"/ && rm -rf "$MNT/rootfs"
fi
[ -x "$MNT/sbin/init" ] || [ -x "$MNT/lib/systemd/systemd" ] || {
  echo "ERROR: no /sbin/init or systemd in rootfs - not writing marker."; exit 1; }
[ -e "$MNT/sbin/init" ] || ln -sf /lib/systemd/systemd "$MNT/sbin/init"

# Oscar o marker + config (init switch_root gate)
mkdir -p "$MNT/etc"
echo "oscaro kali sd rootfs $(date -u +%FT%TZ)" > "$MNT/etc/oscaro-rootfs"
echo "oscaro" > "$MNT/etc/hostname"
cat > "$MNT/etc/fstab" <<'EOF'
/dev/mmcblk0p1  /  ext4  defaults,noatime  0 1
proc  /proc  proc  defaults  0 0
sysfs /sys   sysfs defaults  0 0
EOF
# Watchdog: qcom kpss-wdt must be petted after switch_root
mkdir -p "$MNT/etc/systemd/system.conf.d"
cat > "$MNT/etc/systemd/system.conf.d/oscaro-watchdog.conf" <<'EOF'
[Manager]
RuntimeWatchdogSec=10
ShutdownWatchdogSec=30
EOF
# USB gadget + static IP service (same 172.16.42.1 as initramfs)
mkdir -p "$MNT/usr/local/sbin" "$MNT/etc/systemd/system/multi-user.target.wants"
cat > "$MNT/usr/local/sbin/oscaro-usb-gadget.sh" <<'EOF'
#!/bin/sh
mount -t configfs configfs /sys/kernel/config 2>/dev/null
G=/sys/kernel/config/usb_gadget/g1
mkdir -p $G/strings/0x409 $G/configs/c.1/strings/0x409
echo 0x18d1 > $G/idVendor; echo 0x4ee7 > $G/idProduct
echo oscaro > $G/strings/0x409/serialnumber
echo OnePlus > $G/strings/0x409/manufacturer
echo OSCARO > $G/strings/0x409/product
echo RNDIS+ACM > $G/configs/c.1/strings/0x409/configuration
echo 500 > $G/configs/c.1/MaxPower
mkdir -p $G/functions/rndis.usb0 $G/functions/acm.usb0
echo 02:00:00:00:42:01 > $G/functions/rndis.usb0/dev_addr 2>/dev/null
echo 02:00:00:00:42:02 > $G/functions/rndis.usb0/host_addr 2>/dev/null
ln -sf $G/functions/rndis.usb0 $G/configs/c.1/ 2>/dev/null
ln -sf $G/functions/acm.usb0 $G/configs/c.1/ 2>/dev/null
UDC=$(ls /sys/class/udc | head -n1); [ -n "$UDC" ] && echo "$UDC" > $G/UDC
for i in 1 2 3 4 5 6 7 8 9 10; do [ -e /sys/class/net/usb0 ] && break; sleep 1; done
ip addr add 172.16.42.1/24 dev usb0 2>/dev/null; ip link set usb0 up 2>/dev/null
# Wi-Fi/BT firmware is in rootfs /lib/firmware now: reprobe built-in drivers
for d in /sys/bus/platform/drivers/ath10k_snoc; do
  for dev in $d/*.wifi $d/*c800000*; do
    [ -e "$dev" ] || continue
    echo "$(basename "$dev")" > $d/unbind 2>/dev/null; sleep 1
    echo "$(basename "$dev")" > $d/bind 2>/dev/null
  done
done
EOF
chmod +x "$MNT/usr/local/sbin/oscaro-usb-gadget.sh"
cat > "$MNT/etc/systemd/system/oscaro-usb-gadget.service" <<'EOF'
[Unit]
Description=Oscar o USB gadget 172.16.42.1 + wifi reprobe
After=local-fs.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/oscaro-usb-gadget.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
ln -sf ../oscaro-usb-gadget.service \
  "$MNT/etc/systemd/system/multi-user.target.wants/oscaro-usb-gadget.service"
mkdir -p "$MNT/lib/firmware/ath10k/WCN3990/hw1.0" "$MNT/lib/firmware/qca"
echo "Firmware check (see FIRMWARE-M3.md):"
ls "$MNT/lib/firmware/ath10k/WCN3990/hw1.0/" "$MNT/lib/firmware/qca/" 2>&1 || true
echo "NOTE: change default Kali password on first login. Enable ssh if wanted:"
echo "  systemctl enable ssh   (inside rootfs / first boot)"
sync
umount "$MNT"; trap - EXIT; rmdir "$MNT"
echo "DONE. SD ready: insert in phone, boot M3 slot _a."
echo "Expect: switch_root to Kali, usb0 172.16.42.1, console on screen."
echo "Recovery: cmdline oscaro.nosdroot or remove SD -> initramfs shell."
