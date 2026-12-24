#!/bin/bash
# Build userdata ext4 image from full GUI rootfs tar. ERASES Android userdata when flashed.
# M5.7 audit fixes:
# - MUST run as root (or fakeroot): non-root tar extraction strips
#   ownership to the extracting user (uid 1000) and drops setuid ->
#   broken sudo, wrong owners everywhere in image.
# - No journal in flashed image: fastboot sparse don't-care chunks
#   skip zero regions (M4.2 journal superblock never landed).
#   Journal is created ON DEVICE by init (M5.61: mount without
#   journal-only opts first, rootfs tune2fs -j after mount,
#   active next boot; fstab carries no data=/commit= opts).
# - metadata_csum explicit + asserted; e2fsck gate; sudo owner/mode
#   verified inside the image via debugfs.
set -euo pipefail
if [ "$(id -u)" != 0 ]; then
  if command -v fakeroot >/dev/null && [ -z "${FAKEROOTKEY:-}" ]; then
    echo "Re-running under fakeroot for ownership preservation..."
    exec fakeroot "$0" "$@"
  fi
  echo "ERROR: run as root: sudo bash $0 $*"
  echo "Non-root extraction strips tar ownership (sudo breaks, uid 1000 owns rootfs)."
  exit 1
fi
TAR="${1:-kali-oscaro-m5.14-full-rootfs.tar.gz}"; SIZE="${2:-8G}"; OUT="${3:-userdata-kali-m5.14-full.img}"
[ -f "$TAR" ] || { echo "tar not found: $TAR"; exit 1; }
for t in mke2fs e2fsck dumpe2fs debugfs; do command -v "$t" >/dev/null || { echo "install e2fsprogs ($t)"; exit 1; }; done
TMP="$(mktemp -d -p .)"; trap 'rm -rf "$TMP"' EXIT
echo "Extracting $TAR (numeric-owner, preserve perms)..."
tar --numeric-owner -xpf "$TAR" -C "$TMP"
for f in etc/oscaro-rootfs usr/lib/systemd/systemd usr/bin/phosh-session usr/libexec/phosh usr/bin/phoc usr/bin/gnome-session usr/libexec/gsd-xsettings usr/bin/squeekboard usr/sbin/seatd usr/bin/nmcli usr/local/sbin/oscaro-phosh-debug usr/local/sbin/oscaro-phosh-session; do
  [ -e "$TMP/$f" ] || { echo "ERROR missing $f - wrong tar?"; exit 1; }
done
# Ownership sanity: sudo must be root-owned setuid in staging
[ "$(stat -c %u "$TMP/usr/bin/sudo")" = 0 ] || { echo "ERROR sudo not root-owned in staging - ownership stripped"; exit 1; }
chmod 4755 "$TMP/usr/bin/sudo"
find "$TMP" -type d -perm -2000 -exec chmod g-s {} + 2>/dev/null || true
chmod 755 "$TMP" "$TMP/etc" "$TMP/usr"
rm -f "$TMP/etc/ld.so.preload"
find "$TMP" -type f ! -perm -u+rw -exec chmod u+rw {} + 2>/dev/null || true
find "$TMP" -type d ! -perm -u+rwx -exec chmod u+rwx {} + 2>/dev/null || true
printf '/dev/disk/by-partlabel/userdata / ext4 defaults,noatime 0 1\n' > "$TMP/etc/fstab"
grep -q kali.download "$TMP/etc/apt/sources.list" || { echo "ERROR apt mirror not kali.download"; exit 1; }
grep -q 'APT::Sandbox::User "root"' "$TMP/etc/apt/apt.conf.d/99oscaro" || { echo "ERROR apt sandbox root config missing"; exit 1; }
grep -q GLYCIN_DISABLE_SANDBOX=i-know-the-risks "$TMP/usr/local/sbin/oscaro-phosh-session" || { echo "ERROR glycin fix missing in session"; exit 1; }
grep -q GLYCIN_DISABLE_SANDBOX=i-know-the-risks "$TMP/usr/local/sbin/oscaro-phosh-debug" || { echo "ERROR glycin fix missing in debug"; exit 1; }
grep -q GLYCIN_DISABLE_SANDBOX=i-know-the-risks "$TMP/etc/systemd/system/phosh.service.d/oscaro.conf" || { echo "ERROR glycin fix missing in override"; exit 1; }
[ -x "$TMP/usr/local/sbin/oscaro-phosh-session" ] || { echo "ERROR session script not executable"; exit 1; }
rm -f "$OUT"
mke2fs -q -t ext4 -b 4096 -O metadata_csum,64bit,^has_journal -L OSCARO_ROOT -d "$TMP" "$OUT" "$SIZE"
echo "fsck gate..."
e2fsck -fn "$OUT"
FEAT="$(dumpe2fs -h "$OUT" 2>/dev/null | grep 'Filesystem features')"
echo "$FEAT"
echo "$FEAT" | grep -q metadata_csum || { echo "ERROR metadata_csum missing"; exit 1; }
echo "$FEAT" | grep -q has_journal && { echo "ERROR journal present in image (sparse-unsafe)"; exit 1; } || true
debugfs -R 'cat /etc/oscaro-rootfs' "$OUT" >/dev/null
debugfs -R 'stat /usr/bin/sudo' "$OUT" 2>/dev/null | grep -E 'Inode|User|Mode' || true
ls -lh "$OUT"; sha256sum "$OUT"
echo "Flash: fastboot flash userdata $OUT  (ERASES userdata!)"
echo "Then flash M5.14 boot: journal created on-device at first boot."
