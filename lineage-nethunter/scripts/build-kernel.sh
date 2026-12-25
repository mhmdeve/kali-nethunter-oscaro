#!/bin/bash
# Build oscaro NetHunter kernel locally (incremental, no clean).
# Needs clang/LLVM + aarch64 toolchain from Lineage tree or distro.
set -euo pipefail
KERNEL="${1:-$HOME/oscaro-lineage/kernel}"
cd "$KERNEL"
export ARCH=arm64 SUBARCH=arm64
export CC="${CC:-clang}" LD=ld.lld AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip
export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
make O=out vendor/holi-qgki_defconfig
make O=out -j"$(nproc)" Image.gz dtbs
ls -lh out/arch/arm64/boot/Image.gz
echo "OK kernel built. Next: repack into exact-build boot.img (L1), do not flash vendor_boot."
