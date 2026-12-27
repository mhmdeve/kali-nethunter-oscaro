#!/bin/bash
# Fetch LineageOS oscaro sources (kernel is the important one).
set -euo pipefail
DEST="${1:-$HOME/oscaro-lineage}"
BRANCH=lineage-24.0
mkdir -p "$DEST"; cd "$DEST"
clone() { [ -d "$2/.git" ] || git clone -b "$BRANCH" "https://github.com/LineageOS/$1.git" "$2"; }
clone android_kernel_oneplus_sm6375 kernel
clone android_device_oneplus_oscaro device-oscaro
clone android_device_oneplus_sm6375-common device-sm6375-common
head -3 kernel/Makefile
grep TARGET_KERNEL_CONFIG device-sm6375-common/BoardConfigCommon.mk
echo "OK sources in $DEST (branch $BRANCH)"
