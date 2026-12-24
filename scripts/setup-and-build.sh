#!/usr/bin/env bash
# Setup tools and build the oscaro NetHunter Pro M5.26 images natively.
#
#   bash scripts/setup-and-build.sh              # setup + INCREMENTAL build (default, reuses kernel/busybox/rootfs)
#   bash scripts/setup-and-build.sh --clean      # ONLY way to clean: wipe src/ and out/ first
#   bash scripts/setup-and-build.sh --skip-setup # build only (tools present)
#   bash scripts/setup-and-build.sh --setup-only # install tools only
#   bash scripts/setup-and-build.sh --jobs 8     # parallel jobs (default: nproc)
#
# Output: out/boot.img + out/vendor_boot.img (standard names, overwritten
#         every build - one version only, no versioned image pile-up)
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
KVER="7.2"
VER="${KVER}-oscaro-m5.24"
SRC="$REPO/src"
K="$SRC/linux-$KVER"
OUT="$REPO/out"
JOBS="$(nproc 2>/dev/null || echo 4)"
DO_SETUP=1
SETUP_ONLY=0

while [ $# -gt 0 ]; do
  case "$1" in
    --skip-setup) DO_SETUP=0 ;;
    --setup-only) SETUP_ONLY=1 ;;
    --jobs) JOBS="$2"; shift ;;
    --clean) rm -rf "$SRC" "$OUT" ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

log() { printf '\n== %s\n' "$*"; }
# Copy only when content differs, so unchanged DTS/drivers/.config keep
# their mtime and make does not rebuild the kernel from scratch.
copy_if_changed() { cmp -s "$1" "$2" 2>/dev/null || cp "$1" "$2"; }
SUDO=""; [ "$(id -u)" -ne 0 ] && SUDO="sudo"

setup_tools() {
  log "Installing build tools"
  if command -v apt-get >/dev/null; then
    $SUDO apt-get update
    $SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y \
      build-essential bc flex bison libssl-dev libelf-dev cpio \
      device-tree-compiler clang lld llvm gcc-aarch64-linux-gnu \
      curl xz-utils python3 file git
  elif command -v dnf >/dev/null; then
    $SUDO dnf install -y gcc make bc flex bison openssl-devel elfutils-libelf-devel \
      cpio dtc clang lld llvm gcc-aarch64-linux-gnu curl xz python3 file
  elif command -v pacman >/dev/null; then
    $SUDO pacman -Syu --needed --noconfirm base-devel bc flex bison openssl \
      libelf cpio dtc clang lld llvm aarch64-linux-gnu-gcc curl xz python file
  else
    echo "No apt/dnf/pacman found. Install manually: gcc/clang, lld, bc, flex," >&2
    echo "bison, libssl-dev, libelf-dev, cpio, dtc, aarch64 cross gcc, curl, xz, python3" >&2
    exit 1
  fi
}

[ "$DO_SETUP" -eq 1 ] && setup_tools
[ "$SETUP_ONLY" -eq 1 ] && { log "Tools installed. Run without --setup-only to build."; exit 0; }

# Compiler route: LLVM/clang if present, else aarch64 cross gcc.
MAKE_ARGS=(ARCH=arm64)
if command -v clang >/dev/null && command -v ld.lld >/dev/null; then
  MAKE_ARGS+=(LLVM=1)
  log "Compiler: clang/LLVM"
elif [ "$(uname -m)" = "aarch64" ]; then
  log "Compiler: native gcc (arm64 host)"
else
  MAKE_ARGS+=(CROSS_COMPILE=aarch64-linux-gnu-)
  log "Compiler: aarch64-linux-gnu-gcc"
fi

log "Fetching Linux $KVER"
mkdir -p "$SRC" "$OUT"
if [ ! -d "$K" ]; then
  [ -f "$SRC/linux-$KVER.tar.xz" ] || \
    curl -fL "https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-$KVER.tar.xz" \
      -o "$SRC/linux-$KVER.tar.xz"
  tar -C "$SRC" -xf "$SRC/linux-$KVER.tar.xz"
fi

log "Applying oscaro kernel patch + panel/touch drivers"
if ! grep -q slice_per_pkt "$K/include/drm/drm_mipi_dsi.h"; then
  (cd "$K" && patch -p1 < "$REPO/patches/oscaro-m5.14-kernel.patch")
fi
# M5.18: drop the invented M5.9 DSC MULTIPLEX soft-slice bit (pink
# next variable). The patch above no longer adds it, but an existing
# incremental tree already has it and the patch is skipped there --
# revert that one hunk in place, idempotently, no clean build.
python3 - "$K/drivers/gpu/drm/msm/disp/dpu1/dpu_encoder.c" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
old = ("\tif (dpu_encoder_use_dsc_merge(enc_master->parent) ||\n"
       "\t    dsc->slice_count > num_dsc)\n"
       "\t\tdsc_common_mode |= DSC_MODE_MULTIPLEX; /* M5.9 soft slices */\n")
new = ("\tif (dpu_encoder_use_dsc_merge(enc_master->parent))\n"
       "\t\tdsc_common_mode |= DSC_MODE_MULTIPLEX;\n")
if old in s:
    open(p, "w").write(s.replace(old, new))
    print("reverted DSC MULTIPLEX soft-slice hunk (M5.18)")
elif new in s:
    print("DSC MULTIPLEX already upstream-only")
else:
    sys.exit("ERROR: dpu_encoder DSC MULTIPLEX block not recognised")
PYEOF
copy_if_changed "$REPO/patches/m5/panel-ilitek-ili7807s.c" "$K/drivers/gpu/drm/panel/"
copy_if_changed "$REPO/patches/m5/synaptics-td4377-spi.c" "$K/drivers/input/touchscreen/"
copy_if_changed "$REPO/patches/m5/synaptics-td4377-protocol.h" "$K/drivers/input/touchscreen/"
# M5.19: touch IC is NT36672C (cmdline tp_nt36672c_tm), Ilitek driver
# replaced. Existing incremental trees already carry the old
# Kconfig/Makefile symbol and the patch above is skipped there --
# rename in place, idempotently, no clean build.
python3 - "$K/drivers/input/touchscreen/Kconfig" "$K/drivers/input/touchscreen/Makefile" <<'PYEOF'
import sys
kc, mk = sys.argv[1], sys.argv[2]
s = open(kc).read()
if "TOUCHSCREEN_SYNAPTICS_TD4377_SPI" not in s:
    s = s.replace("TOUCHSCREEN_ILITEK_ILI7807S_SPI",
                  "TOUCHSCREEN_SYNAPTICS_TD4377_SPI")
    s = s.replace("TOUCHSCREEN_NOVATEK_NT36672C_SPI",
                  "TOUCHSCREEN_SYNAPTICS_TD4377_SPI")
    s = s.replace("Ilitek ILI7807S SPI touchscreen (oscaro bring-up)",
                  "Synaptics TD4377 TouchComm SPI touchscreen (oscaro)")
    s = s.replace("Novatek NT36672C no-flash SPI touchscreen (oscaro)",
                  "Synaptics TD4377 TouchComm SPI touchscreen (oscaro)")
    s = s.replace("Raw-capture bring-up driver; protocol decode TBD.",
                  "TD4377 TDDI touch, host-downloaded firmware (oscaro).")
    s = s.replace("NT36672C TDDI touch, host-downloaded firmware (oscaro).",
                  "TD4377 TDDI touch, host-downloaded firmware (oscaro).")
    if "depends on SPI\n\tselect DRM_PANEL" not in s:
        s = s.replace("depends on SPI\n\thelp\n\t  TD4377",
                      "depends on SPI\n\tselect DRM_PANEL\n\thelp\n\t  TD4377")
    open(kc, "w").write(s)
    print("renamed touch Kconfig symbol to SYNAPTICS_TD4377_SPI")
s = open(mk).read()
if "synaptics-td4377-spi.o" not in s:
    s = s.replace("obj-$(CONFIG_TOUCHSCREEN_ILITEK_ILI7807S_SPI) += ilitek-ili7807s-spi.o",
                  "obj-$(CONFIG_TOUCHSCREEN_SYNAPTICS_TD4377_SPI) += synaptics-td4377-spi.o")
    s = s.replace("obj-$(CONFIG_TOUCHSCREEN_NOVATEK_NT36672C_SPI) += novatek-nt36672c-spi.o",
                  "obj-$(CONFIG_TOUCHSCREEN_SYNAPTICS_TD4377_SPI) += synaptics-td4377-spi.o")
    open(mk, "w").write(s)
    print("renamed touch Makefile object to synaptics-td4377-spi.o")
PYEOF
log "Installing oscaro DTS"
copy_if_changed "$REPO/dts/sm6375-oneplus-nord-ce2-lite.dts" \
   "$K/arch/arm64/boot/dts/qcom/sm6375-oneplus-nord-ce2-lite.dts"
QMK="$K/arch/arm64/boot/dts/qcom/Makefile"
grep -q "sm6375-oneplus-nord-ce2-lite.dtb" "$QMK" || \
  printf 'dtb-$(CONFIG_ARCH_QCOM) += sm6375-oneplus-nord-ce2-lite.dtb\n' >> "$QMK"

log "Configuring kernel (oscaro-m5.24.config)"
copy_if_changed "$REPO/config/oscaro-m5.14.config" "$K/.config"
make -C "$K" "${MAKE_ARGS[@]}" olddefconfig

log "Building kernel Image + DTB (-j$JOBS)"
make -C "$K" "${MAKE_ARGS[@]}" -j"$JOBS" Image \
  qcom/sm6375-oneplus-nord-ce2-lite.dtb

log "Building static arm64 busybox for initramfs"
BB_VER="1.37.0"
BB_DIR="$SRC/busybox-$BB_VER"
# Always target arm64, even on an x86_64 host: pass ARCH/CROSS_COMPILE to
# every busybox make invocation (defconfig included), not just the build.
BB_MAKE=(make -C "$BB_DIR" ARCH=arm64)
[ "$(uname -m)" = "aarch64" ] || BB_MAKE+=(CROSS_COMPILE=aarch64-linux-gnu-)
# Rebuild if missing, or if a previous run left a non-arm64 binary behind.
if [ ! -x "$BB_DIR/busybox" ] || \
   ! file "$BB_DIR/busybox" | grep -q "ARM aarch64"; then
  [ -f "$SRC/busybox-$BB_VER.tar.bz2" ] || \
    curl -fL "https://busybox.net/downloads/busybox-$BB_VER.tar.bz2" \
      -o "$SRC/busybox-$BB_VER.tar.bz2"
  [ -d "$BB_DIR" ] || tar -C "$SRC" -xf "$SRC/busybox-$BB_VER.tar.bz2"
  "${BB_MAKE[@]}" defconfig >/dev/null
  # CONFIG_TC: tc.c needs TCA_CBQ_* from old kernel headers, absent on
  # current hosts. CONFIG_SHA1_HWACCEL/SHA256_HWACCEL: x86 SHA-NI only;
  # busybox 1.37.0 sha1_end references sha1_process_block64_shaNI
  # unguarded, so arm64 builds fail with it enabled.
  for sym in STATIC TC SHA1_HWACCEL SHA256_HWACCEL; do
    case "$sym" in
      STATIC) val="CONFIG_STATIC=y" ;;
      *)      val="# CONFIG_$sym is not set" ;;
    esac
    if grep -qE "^(# )?CONFIG_$sym(=| )" "$BB_DIR/.config"; then
      sed -i -E "s@^(# )?CONFIG_$sym(=.*| is not set)\$@$val@" "$BB_DIR/.config"
    else
      printf '%s\n' "$val" >> "$BB_DIR/.config"
    fi
  done
  # BusyBox has no olddefconfig target; oldconfig with empty answers
  # accepts defaults for any symbols the sed edits exposed.
  yes '' | "${BB_MAKE[@]}" oldconfig >/dev/null
  "${BB_MAKE[@]}" -j"$JOBS"
fi
file "$BB_DIR/busybox"
file "$BB_DIR/busybox" | grep -q "ARM aarch64" || {
  echo "busybox is not an arm64 binary; refusing to package it" >&2; exit 1; }

log "Assembling initramfs"
ROOT="$SRC/initramfs-root"  # reused across builds (no clean unless --clean)
mkdir -p "$ROOT"/{bin,sbin,etc,proc,sys,dev,tmp,root} "$ROOT/var/run"
copy_if_changed "$SRC/busybox-$BB_VER/busybox" "$ROOT/bin/busybox"
copy_if_changed "$REPO/initramfs/init" "$ROOT/init"
chmod +x "$ROOT/init" "$ROOT/bin/busybox"
for a in sh ash mount umount cat ls echo dmesg uname ifconfig ip sleep mkdir ln \
         lsmod insmod modprobe mdev setsid cttyhack telnetd udhcpd httpd nc ping \
         ps kill reboot poweroff vi grep sed awk head tail wc df du free top \
         lsusb hexdump dd tar gzip find xargs basename dirname readlink env \
         printenv true false yes seq date hostname id clear stty getty chroot \
         switch_root sync halt unshare blkdiscard blockdev losetup stat tr cut sort uniq wc sha256sum md5sum base64 xxd od strings readlink realpath timeout flock setsid nohup; do
  ln -sf busybox "$ROOT/bin/$a"
done
# linux-firmware (ath10k/qca/qcom) for Wi-Fi/BT. regulatory.db moved out
# of linux-firmware into wireless-regdb (old URL 404s -> native M5.16
# shipped without it, cfg80211 load -2). Fail loud: no silent warn.
mkdir -p "$ROOT/lib/firmware/ath10k/WCN3990/hw1.0" "$ROOT/lib/firmware/qca" "$ROOT/lib/firmware/qcom" "$ROOT/usr/sbin" "$ROOT/sbin"
FW=https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain
REGDB=https://git.kernel.org/pub/scm/linux/kernel/git/sforshee/wireless-regdb.git/plain
FWCACHE="$SRC/firmware-cache"; mkdir -p "$FWCACHE"
fetch_fw() { # $1=url $2=cache-relpath
  mkdir -p "$FWCACHE/$(dirname "$2")"
  if [ ! -s "$FWCACHE/$2" ]; then
    rm -f "$FWCACHE/$2"
    curl -fsL "$1" -o "$FWCACHE/$2" || { echo "ERROR firmware download failed: $1" >&2; exit 1; }
  fi
  [ -s "$FWCACHE/$2" ] || { echo "ERROR firmware empty: $2" >&2; exit 1; }
  mkdir -p "$ROOT/lib/firmware/$(dirname "$2")"
  copy_if_changed "$FWCACHE/$2" "$ROOT/lib/firmware/$2"
}
for f in ath10k/WCN3990/hw1.0/board-2.bin ath10k/WCN3990/hw1.0/firmware-5.bin qca/crbtfw21.tlv qca/crnv21.bin qcom/a630_sqe.fw; do
  fetch_fw "$FW/$f" "$f"
done
fetch_fw "$REGDB/regulatory.db" regulatory.db
fetch_fw "$REGDB/regulatory.db.p7s" regulatory.db.p7s
ls -l "$ROOT/lib/firmware/regulatory.db" "$ROOT/lib/firmware/qcom/a630_sqe.fw"
# Touch firmware (proprietary, extracted locally, never in git).
# M5.22: fitted IC is Synaptics TD4377 (oscar overlay synaptics@0;
# no novatek node for oscar). Blob = firmware-data-0 in
# oscar-21707-tp.dtsi. Fetch dtsi once, extract+verify every build.
TP_DTSI="$FWCACHE/oscar-21707-tp.dtsi"
TP_BIN="$FWCACHE/synaptics/AB258_DS_TD01.bin"
if [ ! -s "$TP_DTSI" ]; then
  log "Fetching touch firmware dtsi (OnePlusOSS oscar-21707-tp.dtsi)"
  curl -fsL "https://raw.githubusercontent.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm6375/oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g/vendor/qcom/proprietary/devicetree/oscar/oscar-21707-tp.dtsi" \
    -o "$TP_DTSI.tmp" || { echo "ERROR touch fw dtsi download failed" >&2; exit 1; }
  mv "$TP_DTSI.tmp" "$TP_DTSI"
fi
python3 "$REPO/scripts/extract-touch-fw.py" "$TP_DTSI" "$FWCACHE" || {
  echo "ERROR touch fw extract/verify failed" >&2; exit 1; }
[ "$(stat -c%s "$TP_BIN")" = "153759" ] || {
  echo "ERROR touch fw size != 153759" >&2; exit 1; }
mkdir -p "$ROOT/lib/firmware/synaptics"
copy_if_changed "$TP_BIN" "$ROOT/lib/firmware/synaptics/AB258_DS_TD01.bin"
echo "touch fw: AB258_DS_TD01.bin (153759 bytes) in initramfs"
# Modem daemons rmtfs+tqftpserv (linux-msm) + oscaro-lp-vendor: build
# static arm64 from source, cached in src/. Previously only copied from
# PATH with a warn -> native build had none, modem never started in
# initramfs and remoteproc autostart under systemd failed modem.mdt -2.
# rmtfs libudev use is sysattr-only: patches/udev-stub reads /sys directly.
CC64="${CROSS_COMPILE:-aarch64-linux-gnu-}gcc"
[ "$(uname -m)" = "aarch64" ] && CC64="gcc"
command -v "$CC64" >/dev/null || { echo "ERROR $CC64 not found (install gcc-aarch64-linux-gnu)" >&2; exit 1; }
for r in qrtr rmtfs tqftpserv; do
  [ -d "$SRC/$r/.git" ] || git clone --depth 1 "https://github.com/linux-msm/$r.git" "$SRC/$r"
done
if [ ! -x "$ROOT/usr/sbin/rmtfs" ] || [ "$SRC/rmtfs/rmtfs.c" -nt "$ROOT/usr/sbin/rmtfs" ]; then
  "$CC64" -O2 -static -I"$SRC/qrtr/include" -I"$REPO/patches/udev-stub" \
    -o "$ROOT/usr/sbin/rmtfs" \
    "$SRC/rmtfs/qmi_rmtfs.c" "$SRC/rmtfs/rmtfs.c" "$SRC/rmtfs/rproc.c" \
    "$SRC/rmtfs/sharedmem.c" "$SRC/rmtfs/storage.c" "$SRC/rmtfs/util.c" \
    "$SRC/qrtr/lib/qrtr.c" "$SRC/qrtr/lib/qmi.c" "$SRC/qrtr/lib/logging.c" \
    "$REPO/patches/udev-stub/udev-stub.c" -lpthread
fi
if [ ! -x "$ROOT/usr/sbin/tqftpserv" ] || [ "$SRC/tqftpserv/tqftpserv.c" -nt "$ROOT/usr/sbin/tqftpserv" ]; then
  "$CC64" -O2 -static -I"$SRC/qrtr/include" \
    -o "$ROOT/usr/sbin/tqftpserv" \
    "$SRC/tqftpserv/tqftpserv.c" "$SRC/tqftpserv/translate.c" \
    "$SRC/qrtr/lib/qrtr.c" "$SRC/qrtr/lib/qmi.c" "$SRC/qrtr/lib/logging.c" \
    -lpthread
fi
"$CC64" -O2 -static -o "$ROOT/usr/sbin/oscaro-lp-vendor" "$REPO/initramfs/oscaro-lp-vendor.c"
for b in rmtfs tqftpserv oscaro-lp-vendor; do
  file "$ROOT/usr/sbin/$b" | grep -q "ARM aarch64" || {
    echo "ERROR $b is not arm64; refusing to package" >&2; exit 1; }
done
ls -l "$ROOT/usr/sbin/rmtfs" "$ROOT/usr/sbin/tqftpserv" "$ROOT/usr/sbin/oscaro-lp-vendor"
printf 'root::0:0:root:/root:/bin/sh\n' > "$ROOT/etc/passwd"
printf 'root:x:0:\n' > "$ROOT/etc/group"
(cd "$ROOT" && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 \
  > "$OUT/initramfs-$VER.cpio.gz")

log "Packaging boot images (header v3)"
VROOT="$SRC/vendor-ramdisk"; mkdir -p "$VROOT"  # reused, no clean
printf 'oscaro m1 vendor ramdisk placeholder\n' > "$VROOT/README"
(cd "$VROOT" && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 \
  > "$SRC/vendor-ramdisk.cpio.gz")

cp "$K/arch/arm64/boot/Image" "$OUT/Image-$VER"
cp "$K/arch/arm64/boot/dts/qcom/sm6375-oneplus-nord-ce2-lite.dtb" \
   "$OUT/sm6375-oneplus-nord-ce2-lite-$VER.dtb"
cp "$REPO/dts/sm6375-oneplus-nord-ce2-lite.dts" "$OUT/"
cp "$REPO/config/oscaro-m5.14.config" "$OUT/"
cp "$REPO/docs/README-TEST-M5.26.md" "$REPO/docs/COLOR-BARS.md" "$REPO/scripts/flash.sh" "$REPO/scripts/color-bars.py" "$OUT/" 2>/dev/null || true

CMDLINE="console=tty0 consoleblank=0 fbcon=map:0 clk_ignore_unused pd_ignore_unused console=ttyMSM0,115200n8 earlycon=qcom_geni,0x04c8c000 loglevel=8 ignore_loglevel printk.devkmsg=on panic=0 oops=panic rdinit=/init log_buf_len=1M"
# Standard names only, overwritten each build. Remove old versioned
# images so out/ holds exactly one boot/vendor_boot (stale m5.14 pick bug).
rm -f "$OUT"/boot-oscaro-*.img "$OUT"/vendor_boot-oscaro-*.img
python3 "$REPO/scripts/mkbootimg_oscaro.py" boot \
  --kernel "$OUT/Image-$VER" --ramdisk "$OUT/initramfs-$VER.cpio.gz" \
  --cmdline "$CMDLINE" -o "$OUT/boot.img"
python3 "$REPO/scripts/mkbootimg_oscaro.py" vendor \
  --ramdisk "$SRC/vendor-ramdisk.cpio.gz" \
  --dtb "$OUT/sm6375-oneplus-nord-ce2-lite-$VER.dtb" \
  --cmdline "$CMDLINE" -o "$OUT/vendor_boot.img"
python3 "$REPO/scripts/mkbootimg_oscaro.py" verify \
  "$OUT/boot.img" "$OUT/vendor_boot.img"
dtc -I dtb -O dts -o /dev/null "$OUT/sm6375-oneplus-nord-ce2-lite-$VER.dtb" \
  && echo "dtc round-trip OK"

python3 -c "import struct,sys; b=bytearray(4096); b[0:4]=b'AVB0'; struct.pack_into('>I',b,4,1); struct.pack_into('>I',b,0x78,3); b[0x80:0x80+13]=b'avbtool 1.3.0'; open(sys.argv[1],'wb').write(b)" "$OUT/vbmeta-disabled.img"
(cd "$OUT" && sha256sum * > sha256sums.txt && ls -lh && cat sha256sums.txt)
log "Done. Test on the INACTIVE slot only — see docs/README-TEST.md"
