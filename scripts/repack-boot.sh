#!/bin/bash
# Repack built Image.gz into exact LineageOS 24.0-20261221 oscaro boot.img.
# Downloads stock boot.img (+vbmeta.img) from Lineage mirror, verifies
# SHA256 pinned from download.lineageos.org API 2026-12-25, keeps stock
# copy for rollback, replaces only kernel (header v3/v4), preserves
# ramdisk/cmdline/os_version. Drops v4 boot signature + AVB footer
# (invalid after kernel change; flash vbmeta with disable flags, see
# docs/REPACK-FLASH.md). Never touches vendor_boot (Lineage Recovery).
set -euo pipefail
BUILD_DATE="${OSCARO_BUILD_DATE:-20261221}"
KERNEL="${1:-$HOME/oscaro-lineage/kernel/out/arch/arm64/boot/Image.gz}"
OUT_DIR="${OSCARO_OUT_DIR:-$HOME/oscaro-lineage/out}"
BASE="https://mirrorbits.lineageos.org/full/oscaro/$BUILD_DATE"
# Pinned exact-build hashes (Lineage API, build 20261221). If you change
# BUILD_DATE you MUST update these from the API, never reuse.
BOOT_SHA256="8144008791ad0e8e1a3ce58c81ab4e04d62cb6a2e0ff938d19c08cc78c67afe4"
VBMETA_SHA256="36f8f5196b48b9751581bceccf28f7de106c6227156ba3a9cae4a7c53a483cc5"
[ -f "$KERNEL" ] || { echo "ERROR kernel not found: $KERNEL (run build-kernel.sh first)"; exit 1; }
mkdir -p "$OUT_DIR"
fetch() { # name sha256
  local f="$OUT_DIR/stock-$1"
  if [ -f "$f" ] && echo "$2  $f" | sha256sum -c - >/dev/null 2>&1; then
    echo "stock $1 already present, sha256 OK"
  else
    echo "downloading $BASE/$1"
    curl -fL "$BASE/$1" -o "$f.tmp"
    echo "$2  $f.tmp" | sha256sum -c - || { echo "ERROR sha256 mismatch $1, refusing"; rm -f "$f.tmp"; exit 1; }
    mv "$f.tmp" "$f"
    echo "stock $1 sha256 OK"
  fi
}
fetch boot.img "$BOOT_SHA256"
fetch vbmeta.img "$VBMETA_SHA256"
python3 - "$OUT_DIR/stock-boot.img" "$KERNEL" "$OUT_DIR/boot-nethunter.img" <<'PY'
import struct, sys, pathlib
stock, kernel, out = map(pathlib.Path, sys.argv[1:4])
img = stock.read_bytes(); kern = kernel.read_bytes()
assert img[:8] == b"ANDROID!", "not a boot image"
ksize, rsize, osver, hsize = struct.unpack_from("<IIII", img, 8)
hver, = struct.unpack_from("<I", img, 40)
print(f"stock header v{hver} kernel={ksize} ramdisk={rsize} os_version={osver:#x} header_size={hsize}")
assert hver in (3, 4), f"unsupported header v{hver}, use mkbootimg manually"
page = 4096
def pad(n): return (n + page - 1) // page * page
ramdisk = img[page + pad(ksize): page + pad(ksize) + rsize]
assert len(ramdisk) == rsize, "ramdisk truncated"
hdr = bytearray(img[:hsize])
struct.pack_into("<I", hdr, 8, len(kern))          # kernel_size
if hver == 4:
    struct.pack_into("<I", hdr, 1580, 0)          # signature_size dropped
new = bytes(hdr).ljust(page, b"\0") + kern.ljust(pad(len(kern)), b"\0") \
    + ramdisk.ljust(pad(rsize), b"\0")
assert len(new) <= len(img), "repacked larger than stock partition image"
new = new.ljust(len(img), b"\0")                  # pad to stock size, no AVB footer
out.write_bytes(new)
print(f"OK {out} kernel={len(kern)} ramdisk={rsize} total={len(new)}")
PY
sha256sum "$OUT_DIR/boot-nethunter.img" "$OUT_DIR/stock-boot.img" "$OUT_DIR/stock-vbmeta.img"
echo "Next: charge 50%+, then bash lineage-nethunter/scripts/flash-boot.sh"
echo "Rollback files kept: $OUT_DIR/stock-boot.img $OUT_DIR/stock-vbmeta.img"
