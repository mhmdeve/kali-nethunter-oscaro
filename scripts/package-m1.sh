#!/bin/sh
set -e
BASE="$HOME/workspace/nethunter-pro-oscaro"
K="$BASE/src/linux-7.2"
VER="7.2-oscaro-m1"
OUT="$BASE/out"
mkdir -p "$OUT"
# minimal vendor ramdisk (placeholder; real first-stage init not needed for M1)
mkdir -p /tmp/vendor-ramdisk
printf 'oscaro m1 vendor ramdisk placeholder\n' > /tmp/vendor-ramdisk/README
(cd /tmp/vendor-ramdisk && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 > "$BASE/initramfs/vendor-ramdisk.cpio.gz")

cp "$K/arch/arm64/boot/Image" "$OUT/Image-$VER"
cp "$K/arch/arm64/boot/dts/qcom/sm6375-oneplus-nord-ce2-lite.dtb" "$OUT/sm6375-oneplus-nord-ce2-lite-$VER.dtb"
cp "$BASE/initramfs/initramfs.cpio.gz" "$OUT/initramfs-$VER.cpio.gz"
cp "$BASE/dts/sm6375-oneplus-nord-ce2-lite.dts" "$OUT/"
cp "$BASE/config/oscaro-m1.config" "$OUT/"
cp "$BASE/config/oscaro-m1.fragment" "$OUT/"
cp "$BASE/README-TEST.md" "$OUT/"
cp "$BASE/PORTING.md" "$OUT/"

CMDLINE="console=tty0 console=ttyMSM0,115200n8 earlycon=qcom_geni,0x4a84000 loglevel=8 ignore_loglevel printk.devkmsg=on rdinit=/init androidboot.hardware=qcom androidboot.usbcontroller=4e00000.dwc3"
python3 "$BASE/scripts/mkbootimg_oscaro.py" boot \
  --kernel "$OUT/Image-$VER" --ramdisk "$OUT/initramfs-$VER.cpio.gz" \
  --cmdline "$CMDLINE" -o "$OUT/boot-oscaro-m1-$VER.img"
python3 "$BASE/scripts/mkbootimg_oscaro.py" vendor \
  --ramdisk "$BASE/initramfs/vendor-ramdisk.cpio.gz" \
  --dtb "$OUT/sm6375-oneplus-nord-ce2-lite-$VER.dtb" \
  --cmdline "" -o "$OUT/vendor_boot-oscaro-m1-$VER.img"

python3 "$BASE/scripts/mkbootimg_oscaro.py" verify \
  "$OUT/boot-oscaro-m1-$VER.img" "$OUT/vendor_boot-oscaro-m1-$VER.img"
dtc -I dtb -O dts -o /dev/null "$OUT/sm6375-oneplus-nord-ce2-lite-$VER.dtb" && echo "dtc round-trip OK"
file "$OUT/Image-$VER"
cd "$OUT" && sha256sum * > sha256sums.txt && ls -lh && cat sha256sums.txt
