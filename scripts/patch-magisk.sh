#!/bin/bash
# Auto-patch boot image with Magisk on PC, using ONLY official Magisk
# pieces extracted from the pinned official APK: assets/boot_patch.sh
# + assets/util_functions.sh (unmodified), host-arch magiskboot, and
# arm64 magisk/magiskinit/init-ld payload for the phone ramdisk.
# No pre-patched image is bundled anywhere: you patch your own boot.
#
# Usage: patch-magisk.sh [boot.img] [Magisk.apk]
#   boot.img  default $OSCARO_OUT_DIR/boot-nethunter.img
#             (~/oscaro-lineage/out/boot-nethunter.img)
#   Magisk.apk default: cached/downloaded pinned v31.1 in out dir,
#             sha256-verified against the official release digest.
# Output: $OSCARO_OUT_DIR/boot-magisk.img
# Flash:  bash lineage-nethunter/scripts/flash-boot.sh --magisk
# Still install the same Magisk APK on the phone (manager/modules).
# Flags KEEPVERITY/KEEPFORCEENCRYPT/PATCHVBMETAFLAG pass through to
# boot_patch.sh (defaults false, same as app defaults; flash-boot.sh
# disables vbmeta verity/verification separately).
set -euo pipefail
OUT_DIR="${OSCARO_OUT_DIR:-$HOME/oscaro-lineage/out}"
BOOT="${1:-$OUT_DIR/boot-nethunter.img}"
MAGISK_VER="v31.1"
MAGISK_APK_NAME="Magisk-$MAGISK_VER.apk"
MAGISK_URL="https://github.com/topjohnwu/Magisk/releases/download/$MAGISK_VER/$MAGISK_APK_NAME"
MAGISK_SHA256="89cefac0a318afa39fb3880c45c87b036c05bc1ebf02a7a715b7f8d7c26ac6e7"
APK="${2:-$OUT_DIR/$MAGISK_APK_NAME}"
case "$BOOT" in /*) ;; *) BOOT="$PWD/$BOOT";; esac
case "$APK" in /*) ;; *) APK="$PWD/$APK";; esac
[ -f "$BOOT" ] || { echo "ERROR boot image not found: $BOOT (build+repack first)"; exit 1; }
command -v python3 >/dev/null || { echo "ERROR python3 required"; exit 1; }
mkdir -p "$OUT_DIR"
if [ ! -f "$APK" ]; then
  echo "downloading official Magisk $MAGISK_VER APK..."
  curl -fL -o "$APK.tmp" "$MAGISK_URL"
  mv "$APK.tmp" "$APK"
fi
echo "$MAGISK_SHA256  $APK" | sha256sum -c - >/dev/null \
  || { echo "ERROR Magisk APK sha256 mismatch (not official $MAGISK_VER?): $APK"; exit 1; }
echo "Magisk APK sha256 OK: $APK"
# magiskboot must run on this PC; payload binaries go into the phone
# ramdisk and must stay arm64. Mixing these up = unbootable image.
case "$(uname -m)" in
  x86_64)        HOST_LIB="lib/x86_64" ;;
  aarch64|arm64) HOST_LIB="lib/arm64-v8a" ;;
  *) echo "ERROR unsupported PC arch $(uname -m) (need x86_64 or arm64)"; exit 1 ;;
esac
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APK="$APK" HOST_LIB="$HOST_LIB" WORK="$WORK" python3 - <<'PY'
import os, pathlib, zipfile
apk, host, work = os.environ["APK"], os.environ["HOST_LIB"], pathlib.Path(os.environ["WORK"])
# official name in APK -> name boot_patch.sh expects beside it
files = {
    "assets/boot_patch.sh": "boot_patch.sh",
    "assets/util_functions.sh": "util_functions.sh",
    f"{host}/libmagiskboot.so": "magiskboot",
    "lib/arm64-v8a/libmagisk.so": "magisk",
    "lib/arm64-v8a/libmagiskinit.so": "magiskinit",
    "lib/arm64-v8a/libinit-ld.so": "init-ld",
}
with zipfile.ZipFile(apk) as z:
    names = set(z.namelist())
    for src, dst in files.items():
        if src not in names:
            raise SystemExit(f"ERROR {src} missing in APK (Magisk layout changed?)")
        (work / dst).write_bytes(z.read(src))
print("extracted official boot_patch.sh + magiskboot(" + host + ") + arm64 payload")
PY
chmod +x "$WORK/magiskboot" "$WORK/magisk" "$WORK/magiskinit" "$WORK/init-ld"
# boot_patch.sh shebang is /system/bin/sh (Android): run with bash.
# BOOTMODE=true: ui_print echoes to stdout and abort() skips
# recovery_cleanup (which would try umount /system etc. on the PC).
# Its ./magisk --preinit-device probe cannot run (arm64 binary on PC)
# and fails harmlessly: PREINITDEVICE stays unset in ramdisk config,
# unlike app patching. Device-unproven until booted; keep rollback.
echo "patching $BOOT with official boot_patch.sh..."
( cd "$WORK" && BOOTMODE=true bash ./boot_patch.sh "$BOOT" ) \
  || { echo "ERROR boot_patch.sh failed (unpatched stock/NetHunter boot required)"; exit 1; }
[ -f "$WORK/new-boot.img" ] || { echo "ERROR boot_patch.sh produced no new-boot.img"; exit 1; }
cp "$WORK/new-boot.img" "$OUT_DIR/boot-magisk.img"
ls -lh "$OUT_DIR/boot-magisk.img"
sha256sum "$OUT_DIR/boot-magisk.img"
echo "OK Magisk-patched boot: $OUT_DIR/boot-magisk.img"
echo "Flash: bash lineage-nethunter/scripts/flash-boot.sh --magisk"
echo "Install same Magisk APK on phone too (manager/modules)."
