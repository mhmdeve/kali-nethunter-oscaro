#!/bin/bash
# Merge NetHunter fragment into kernel defconfig (idempotent).
set -euo pipefail
KERNEL="${1:-$HOME/oscaro-lineage/kernel}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DEF="$KERNEL/arch/arm64/configs/vendor/holi-qgki_defconfig"
[ -f "$DEF" ] || { echo "ERROR defconfig not found: $DEF"; exit 1; }
grep -v '^#' "$HERE/config/nethunter.fragment" | grep -E '^CONFIG_' | while IFS='=' read -r k v; do
  if grep -q "^$k=" "$DEF"; then sed -i "s|^$k=.*|$k=$v|" "$DEF";
  elif grep -q "^# $k is not set" "$DEF"; then sed -i "s|^# $k is not set|$k=$v|" "$DEF";
  else echo "$k=$v" >> "$DEF"; fi
done
for p in "$HERE"/patches/*.patch; do
  [ -e "$p" ] || continue
  if git -C "$KERNEL" apply --reverse --check "$p" 2>/dev/null; then echo "already applied $p";
  elif git -C "$KERNEL" apply --check "$p"; then git -C "$KERNEL" apply "$p" && echo "applied $p";
  else echo "ERROR patch does not apply: $p"; exit 1; fi
done
echo "OK NetHunter config merged into $DEF"
