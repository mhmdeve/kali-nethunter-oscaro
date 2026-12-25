#!/bin/bash
# Assemble easy-install release zip for other oscaro users.
# Run on PC where kernel was built. Bundles ONLY our work: unpatched
# boot-nethunter.img (our GPL kernel in exact-build Lineage ramdisk),
# scripts, guide, checksums. Does NOT bundle LineageOS ROM, Magisk APK,
# NetHunter zip/rootfs, or any Magisk-patched image — users download
# those from official sources and patch boot themselves (see
# docs/EASY-INSTALL.md "Why not bundled").
set -euo pipefail
OUT_DIR="${OSCARO_OUT_DIR:-$HOME/oscaro-lineage/out}"
BOOT="${1:-$OUT_DIR/boot-nethunter.img}"
VERSION="${OSCARO_VERSION:-v1.0-lineage24-20261221}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
REL="$OUT_DIR/oscaro-nethunter-$VERSION"
[ -f "$BOOT" ] || { echo "ERROR boot image not found: $BOOT (build+repack first)"; exit 1; }
case "$(basename "$BOOT")" in
  *magisk_patched*) echo "ERROR refusing Magisk-patched image: users must patch their own"; exit 1;;
esac
rm -rf "$REL"; mkdir -p "$REL/scripts" "$REL/docs"
cp "$BOOT" "$REL/boot-nethunter.img"
for s in flash-boot.sh patch-magisk.sh prepare-nethunter.sh fix-chroot-space-check.sh install-chroot.sh; do
  cp "$ROOT/lineage-nethunter/scripts/$s" "$REL/scripts/"
done
cp "$ROOT/lineage-nethunter/docs/EASY-INSTALL.md" "$REL/README.md"
cp "$ROOT/lineage-nethunter/docs/MAGISK-NETHUNTER.md" "$REL/docs/"
cp "$ROOT/lineage-nethunter/docs/REPACK-FLASH.md" "$REL/docs/"
cat > "$REL/DOWNLOADS.txt" <<'EOF'
Download these yourself from official sources only (not bundled):
1. LineageOS 24.0-20261221 oscaro (exact build):
   https://download.lineageos.org/devices/oscaro/builds
   Install guide: https://wiki.lineageos.org/devices/oscaro/install/
2. Magisk APK v31.1 (pinned; scripts/patch-magisk.sh downloads +
   sha256-verifies it for PC patching, install same APK on phone):
   https://github.com/topjohnwu/Magisk/releases/download/v31.1/Magisk-v31.1.apk
   sha256 89cefac0a318afa39fb3880c45c87b036c05bc1ebf02a7a715b7f8d7c26ac6e7
3. NetHunter generic arm64 (minimal zip + full rootfs, or full zip):
   https://old.kali.org/nethunter-images/kali-2026.1/
   kali-nethunter-2026.1-generic-arm64-minimal.zip
   sha256 ab38edc4d97acc63b4cd701028b6ee265db2094d76a0e628f985dbedc38547fe
   kali-nethunter-rootfs-full-arm64.tar.xz
   sha256 b8098fc90ed74a553592f7019a1d88dfe3c65b16c60af487b0658860554dc5aa
EOF
( cd "$REL" && sha256sum boot-nethunter.img scripts/* docs/* README.md DOWNLOADS.txt > SHA256SUMS.txt )
( cd "$OUT_DIR" && zip -r "oscaro-nethunter-$VERSION.zip" "oscaro-nethunter-$VERSION" >/dev/null )
sha256sum "$OUT_DIR/oscaro-nethunter-$VERSION.zip"
echo "OK release zip: $OUT_DIR/oscaro-nethunter-$VERSION.zip"
echo "Upload to GitHub Release of kali-nethunter-oscaro (branch main source = GPL kernel source offer)."
