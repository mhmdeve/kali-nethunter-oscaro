#!/usr/bin/env bash
# Setup tools and build the oscaro NetHunter Pro M5.34 images natively.
#
#   bash scripts/setup-and-build.sh              # setup + INCREMENTAL build (default, reuses kernel/busybox/rootfs)
#   bash scripts/setup-and-build.sh --clean      # ONLY way to clean: wipe src/ and out/ first
#   bash scripts/setup-and-build.sh --skip-setup # build only (tools present)
#   bash scripts/setup-and-build.sh --setup-only # install tools only
#   bash scripts/setup-and-build.sh --jobs 8     # parallel jobs (default: nproc)
#
# Output: out/ holds ONLY boot.img + vendor_boot.img +
#         vbmeta-disabled.img + latest README-TEST + flash.sh +
#         pc-usb-internet.sh + sha256sums.txt (M5.68: old
#         Image/initramfs/dtb/README versions pruned every build)
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
KVER="7.2"
VER="${KVER}-oscaro-m5.81"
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
# M5.68 Hamza: too many useless old files in out/ (1.7G of
# versioned Image/initramfs/dtb/README pile-up). Prune every
# generated intermediate/old-version pattern each build; keep
# only boot.img, vendor_boot.img, vbmeta-disabled.img, latest
# README-TEST, flash.sh, pc-usb-internet.sh, sha256sums.txt.
# Unknown/user files (e.g. userdata-*-full.img) are NOT touched.
prune_out() {
  [ -d "$OUT" ] || return 0
  rm -f "$OUT"/Image-* "$OUT"/initramfs-*.cpio.gz \
        "$OUT"/*.dtb "$OUT"/*.dts \
        "$OUT"/oscaro-*.config "$OUT"/oscaro-*.fragment \
        "$OUT"/README-TEST*.md "$OUT"/COLOR-BARS.md \
        "$OUT"/ROOTFS-CHANGES.md "$OUT"/PORTING.md \
        "$OUT"/color-bars.py \
        "$OUT"/boot-oscaro-*.img "$OUT"/vendor_boot-oscaro-*.img
}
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
prune_out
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
# M5.28 hard assert: MULTIPLEX soft-slice must be gone, fail loud.
if grep -q "slice_count > num_dsc" "$K/drivers/gpu/drm/msm/disp/dpu1/dpu_encoder.c"; then
  echo "ERROR DSC MULTIPLEX soft-slice still in dpu_encoder.c" >&2; exit 1
fi
echo "DSC MULTIPLEX assert OK (upstream-only)"
# M5.28: DSI host video enable in bridge .enable, not pre_enable
# (panel prepare completes before HS timing). Kernel patch carries
# it for fresh trees; apply idempotently to incremental trees.
python3 - "$K/drivers/gpu/drm/msm/dsi/dsi_manager.c" <<'PYEOF2'
import sys
p = sys.argv[1]
s = open(p).read()
if "dsi_mgr_bridge_enable" not in s:
    old = ("\tret = dsi_mgr_bridge_power_on(bridge);\n"
           "\tif (ret) {\n"
           "\t\tdev_err(&msm_dsi->pdev->dev, \"Power on failed: %d\\n\", ret);\n"
           "\t\treturn;\n"
           "\t}\n"
           "\n"
           "\tret = msm_dsi_host_enable(host);")
    new = ("\tret = dsi_mgr_bridge_power_on(bridge);\n"
           "\tif (ret) {\n"
           "\t\tdev_err(&msm_dsi->pdev->dev, \"Power on failed: %d\\n\", ret);\n"
           "\t\treturn;\n"
           "\t}\n"
           "\n"
           "\t/* Oscar o M5.28: host enable in bridge .enable. */\n"
           "}\n"
           "\n"
           "static void dsi_mgr_bridge_enable(struct drm_bridge *bridge)\n"
           "{\n"
           "\tint id = dsi_mgr_bridge_get_id(bridge);\n"
           "\tstruct msm_dsi *msm_dsi = dsi_mgr_get_dsi(id);\n"
           "\tstruct msm_dsi *msm_dsi1 = dsi_mgr_get_dsi(DSI_1);\n"
           "\tstruct mipi_dsi_host *host = msm_dsi->host;\n"
           "\tbool is_bonded_dsi = IS_BONDED_DSI();\n"
           "\tint ret;\n"
           "\n"
           "\tif (is_bonded_dsi && !IS_MASTER_DSI_LINK(id))\n"
           "\t\treturn;\n"
           "\n"
           "\tret = msm_dsi_host_enable(host);")
    if old not in s:
        sys.exit("ERROR dsi_manager pre_enable block not recognised")
    s = s.replace(old, new, 1)
    s = s.replace("static void dsi_mgr_bridge_pre_enable(struct drm_bridge *bridge)\n"
                  "{\n"
                  "\tint id = dsi_mgr_bridge_get_id(bridge);\n"
                  "\tstruct msm_dsi *msm_dsi = dsi_mgr_get_dsi(id);\n"
                  "\tstruct msm_dsi *msm_dsi1 = dsi_mgr_get_dsi(DSI_1);\n"
                  "\tstruct mipi_dsi_host *host = msm_dsi->host;\n",
                  "static void dsi_mgr_bridge_pre_enable(struct drm_bridge *bridge)\n"
                  "{\n"
                  "\tint id = dsi_mgr_bridge_get_id(bridge);\n"
                  "\tstruct msm_dsi *msm_dsi = dsi_mgr_get_dsi(id);\n", 1)
    s = s.replace("\t.pre_enable = dsi_mgr_bridge_pre_enable,\n",
                  "\t.pre_enable = dsi_mgr_bridge_pre_enable,\n"
                  "\t.enable = dsi_mgr_bridge_enable,\n", 1)
    open(p, "w").write(s)
    print("dsi_manager host-enable moved to bridge .enable (M5.28)")
else:
    print("dsi_manager host-enable already in bridge .enable")
PYEOF2
grep -q "dsi_mgr_bridge_enable" "$K/drivers/gpu/drm/msm/dsi/dsi_manager.c" || {
  echo "ERROR dsi_manager M5.28 enable missing" >&2; exit 1; }
# M5.30: DSI PLL lock fail on M5.29 black boot (dsi_err status5 =
# TIMEOUT|FIFO). 7nm vco_prepare only reprogrammed the cached VCO
# rate when the decimal divider read back 0; stale nonzero regs
# (GDSC/CX collapse, MX vote race across the long panel prepare
# with real touch FW upload) start an unprogrammed/stale PLL and
# lock fails. Mirror dsi_pll_10nm_vco_prepare, which always calls
# vco_set_rate before starting the PLL. Kernel patch carries it
# for fresh trees; apply idempotently to incremental trees.
python3 - "$K/drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c" <<'PYEOF3'
import sys
p = sys.argv[1]
s = open(p).read()
old = ("\tif (pll_7nm->vco_current_rate &&\n"
       "\t    !(readl(pll_7nm->phy->pll_base +\n"
       "\t\t    REG_DSI_7nm_PHY_PLL_DECIMAL_DIV_START_1) & 0xff)) {\n")
new = "\tif (pll_7nm->vco_current_rate) { /* M5.30 always reprogram */\n"
if old in s:
    open(p, "w").write(s.replace(old, new, 1))
    print("dsi_phy_7nm vco_prepare always reprograms VCO (M5.30)")
elif new in s:
    print("dsi_phy_7nm vco_prepare already always reprograms")
else:
    sys.exit("ERROR dsi_phy_7nm vco_prepare block not recognised")
PYEOF3
grep -q "M5.30 always reprogram" "$K/drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c" || {
  echo "ERROR dsi_phy_7nm M5.30 PLL reprogram missing" >&2; exit 1; }
# M5.33 WAKE: dsi_pll_7nm_vco_prepare enables PLL bias (+slave)
# but its error path (vco_set_rate fail / PLL lock fail after
# CX/MX/GDSC collapse on DPMS-off) returned without disabling
# it. The clk framework never calls unprepare after a failed
# prepare, so pll_enable_cnt leaked +1 per failed wake and the
# bias/PLL state never unwound. Disable bias (slave first,
# reverse of enable) on error only; success keeps the bias
# hold that vco_unprepare drops. Kernel patch carries it for
# fresh trees; apply idempotently to incremental trees.
python3 - "$K/drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c" <<'PYEOF4'
import sys
p = sys.argv[1]
s = open(p).read()
old = ("\twritel(0x1, pll_7nm->phy->base + REG_DSI_7nm_PHY_CMN_RBUF_CTRL);\n"
       "\tif (pll_7nm->slave)\n"
       "\t\twritel(0x1, pll_7nm->slave->phy->base + REG_DSI_7nm_PHY_CMN_RBUF_CTRL);\n"
       "\n"
       "error:\n"
       "\treturn rc;\n"
       "}\n")
new = ("\twritel(0x1, pll_7nm->phy->base + REG_DSI_7nm_PHY_CMN_RBUF_CTRL);\n"
       "\tif (pll_7nm->slave)\n"
       "\t\twritel(0x1, pll_7nm->slave->phy->base + REG_DSI_7nm_PHY_CMN_RBUF_CTRL);\n"
       "\n"
       "error:\n"
       "\tif (rc) {\n"
       "\t\t/* M5.33: unwind PLL bias on prepare failure; the clk\n"
       "\t\t * framework never calls unprepare after a failed\n"
       "\t\t * prepare, so the bias count would leak per wake. */\n"
       "\t\tif (pll_7nm->slave)\n"
       "\t\t\tdsi_pll_disable_pll_bias(pll_7nm->slave);\n"
       "\t\tdsi_pll_disable_pll_bias(pll_7nm);\n"
       "\t}\n"
       "\treturn rc;\n"
       "}\n")
if "M5.33: unwind PLL bias" in s:
    print("dsi_phy_7nm PLL bias unwind already present")
elif old in s:
    open(p, "w").write(s.replace(old, new, 1))
    print("dsi_phy_7nm vco_prepare error path disables PLL bias (M5.33)")
else:
    sys.exit("ERROR dsi_phy_7nm vco_prepare error block not recognised")
PYEOF4
grep -q "M5.33: unwind PLL bias" "$K/drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c" || {
  echo "ERROR dsi_phy_7nm M5.33 PLL bias unwind missing" >&2; exit 1; }
# M5.33 WAKE instrumentation (log only): bridge pre_enable /
# enable / post_disable ret codes in dmesg, to discriminate
# phoc/key (no pre_enable) vs host power_on (PLL/Lucid) vs
# host enable vs panel prepare on the next failed wake.
# Failures already pr_err; these lines also log ret=0 success.
python3 - "$K/drivers/gpu/drm/msm/dsi/dsi_manager.c" <<'PYEOF5'
import sys
p = sys.argv[1]
s = open(p).read()
if "M5.33 bridge pre_enable" in s:
    print("dsi_manager M5.33 bridge instrumentation already present")
else:
    pairs = [
        ("\tret = dsi_mgr_bridge_power_on(bridge);\n",
         "\tret = dsi_mgr_bridge_power_on(bridge);\n"
         "\tpr_info(\"oscaro M5.33 bridge pre_enable power_on ret=%d\\n\", ret);\n"),
        ("\tret = msm_dsi_host_enable(host);\n",
         "\tret = msm_dsi_host_enable(host);\n"
         "\tpr_info(\"oscaro M5.33 bridge enable host_enable ret=%d\\n\", ret);\n"),
        ("\tret = msm_dsi_host_disable(host);\n",
         "\tret = msm_dsi_host_disable(host);\n"
         "\tpr_info(\"oscaro M5.33 bridge post_disable host_disable ret=%d\\n\", ret);\n"),
        ("\tret = msm_dsi_host_power_off(host);\n",
         "\tret = msm_dsi_host_power_off(host);\n"
         "\tpr_info(\"oscaro M5.33 bridge post_disable power_off ret=%d\\n\", ret);\n"),
    ]
    for old, new in pairs:
        if s.count(old) != 1:
            sys.exit("ERROR dsi_manager block not recognised: %r" % old)
        s = s.replace(old, new, 1)
    open(p, "w").write(s)
    print("dsi_manager bridge ret instrumentation added (M5.33)")
PYEOF5
for pat in "M5.33 bridge pre_enable" "M5.33 bridge enable" \
           "M5.33 bridge post_disable host_disable" \
           "M5.33 bridge post_disable power_off"; do
  grep -q "$pat" "$K/drivers/gpu/drm/msm/dsi/dsi_manager.c" || {
    echo "ERROR dsi_manager instrumentation missing: $pat" >&2; exit 1; }
done
echo "dsi_manager M5.33 bridge instrumentation assert OK"
# M5.33 WAKE: prepare done but black = after prepare. Bridge
# enable ret is always 0 (msm_dsi_host_enable cannot fail), so
# log DSI CTRL (ENABLE|VID_MODE_EN) + STATUS0 (video engine
# busy / error bits) readback right after op_mode_config.
python3 - "$K/drivers/gpu/drm/msm/dsi/dsi_host.c" <<'PYEOF6'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tmsm_host->enabled = true;\n\treturn 0;\n"
new = ("\tmsm_host->enabled = true;\n"
       "\tpr_info(\"oscaro M5.33 host_enable ctrl=%08x status0=%08x\\n\",\n"
       "\t\tdsi_read(msm_host, REG_DSI_CTRL),\n"
       "\t\tdsi_read(msm_host, REG_DSI_STATUS0));\n"
       "\treturn 0;\n")
if "M5.33 host_enable" in s:
    print("dsi_host M5.33 host_enable instrumentation already present")
elif s.count(old) == 1:
    open(p, "w").write(s.replace(old, new, 1))
    print("dsi_host host_enable ctrl/status instrumentation added (M5.33)")
else:
    sys.exit("ERROR dsi_host host_enable block not recognised")
PYEOF6
grep -q "M5.33 host_enable" "$K/drivers/gpu/drm/msm/dsi/dsi_host.c" || {
  echo "ERROR dsi_host M5.33 host_enable instrumentation missing" >&2; exit 1; }
# M5.35 GPU: catalog speed-bin 148 (blair max 700MHz) missing
# upstream; unknown fuse -> supp_hw=BIT(0) -> 900MHz allowed on
# 700MHz silicon. Add {148,3}; DTS OPP masks match (0xf/0x7/0x3).
# Also assert GMU-less wrapper funcs (kernel patch hunk) present.
python3 - "$K/drivers/gpu/drm/msm/adreno/a6xx_catalog.c" <<'PYEOF7'
import sys
p = sys.argv[1]
s = open(p).read()
old = ("\t\t.speedbins = ADRENO_SPEEDBINS(\n"
       "\t\t\t{ 0,   0 },\n"
       "\t\t\t{ 190, 1 },\n"
       "\t\t\t{ 177, 2 },\n"
       "\t\t),\n"
       "\t}, {\n"
       "\t\t.chip_ids = ADRENO_CHIP_IDS(0x06010900),")
new = ("\t\t.speedbins = ADRENO_SPEEDBINS(\n"
       "\t\t\t{ 0,   0 },\n"
       "\t\t\t{ 190, 1 },\n"
       "\t\t\t{ 177, 2 },\n"
       "\t\t\t{ 148, 3 }, /* M5.35 blair bin148 max 700MHz */\n"
       "\t\t),\n"
       "\t}, {\n"
       "\t\t.chip_ids = ADRENO_CHIP_IDS(0x06010900),")
if "M5.35 blair bin148" in s:
    print("a6xx_catalog speed-bin 148 already present")
elif old in s:
    open(p, "w").write(s.replace(old, new, 1))
    print("a6xx_catalog speed-bin 148 added (M5.35)")
else:
    sys.exit("ERROR a6xx_catalog sm6375 speedbins not recognised")
PYEOF7
grep -q "M5.35 blair bin148" "$K/drivers/gpu/drm/msm/adreno/a6xx_catalog.c" || {
  echo "ERROR a6xx_catalog speed-bin 148 missing" >&2; exit 1; }
grep -q "a6xx_gmuwrapper_funcs" "$K/drivers/gpu/drm/msm/adreno/a6xx_catalog.c" || {
  echo "ERROR a6xx_catalog gmuwrapper funcs missing (zap/GPU)" >&2; exit 1; }
echo "a6xx_catalog M5.35 GPU assert OK"
# M5.48: gpucc GX freq table missing 700MHz (blair bin148 max
# OPP); RCG set_rate(700M) would round to a neighbouring rate
# with nom_plus corner. Add exact entry (div2, PLL0 reprogram).
python3 - "$K/drivers/clk/qcom/gpucc-sm6375.c" <<'PYEOF48'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tF(650000000, P_GPU_CC_PLL0_OUT_EVEN, 2, 0, 0),\n"
new = old + "\tF(700000000, P_GPU_CC_PLL0_OUT_EVEN, 2, 0, 0), /* M5.48 blair bin148 */\n"
if "M5.48 blair bin148" in s:
    print("gpucc-sm6375 700MHz already present")
elif s.count(old) == 1:
    open(p, "w").write(s.replace(old, new, 1))
    print("gpucc-sm6375 700MHz added (M5.48)")
else:
    sys.exit("ERROR gpucc-sm6375 GX freq table not recognised")
PYEOF48
grep -q "M5.48 blair bin148" "$K/drivers/clk/qcom/gpucc-sm6375.c" || {
  echo "ERROR gpucc-sm6375 700MHz missing" >&2; exit 1; }
echo "gpucc-sm6375 M5.48 700MHz OK"
# M5.35 WAKE symmetry: host_enable moved to bridge .enable
# (M5.28) but host_disable stayed in post_disable, which runs
# AFTER panel unprepare (prepare_prev_first reversal) - panel
# off-cmds 0x28/0x10 were sent with VID_MODE_EN still set,
# against dsi_host.c "reset to disable video engine so that
# we can send off cmd". Add bridge .disable (runs before
# encoder disable + panel unprepare): VID off + reset first.
# post_disable host_disable kept (idempotent) for now.
python3 - "$K/drivers/gpu/drm/msm/dsi/dsi_manager.c" <<'PYEOF8'
import sys
p = sys.argv[1]
s = open(p).read()
if "dsi_mgr_bridge_disable" in s:
    print("dsi_manager bridge .disable already present")
else:
    fn = ("/* Oscar o M5.35: symmetric host disable in bridge .disable, */\n"
          "/* before panel unprepare sends off-cmds. */\n"
          "static void dsi_mgr_bridge_disable(struct drm_bridge *bridge)\n"
          "{\n"
          "\tint id = dsi_mgr_bridge_get_id(bridge);\n"
          "\tstruct msm_dsi *msm_dsi = dsi_mgr_get_dsi(id);\n"
          "\tstruct msm_dsi *msm_dsi1 = dsi_mgr_get_dsi(DSI_1);\n"
          "\tstruct mipi_dsi_host *host = msm_dsi->host;\n"
          "\tbool is_bonded_dsi = IS_BONDED_DSI();\n"
          "\tint ret;\n"
          "\n"
          "\tif (is_bonded_dsi && !IS_MASTER_DSI_LINK(id))\n"
          "\t\treturn;\n"
          "\n"
          "\tret = msm_dsi_host_disable(host);\n"
          "\tpr_info(\"oscaro M5.35 bridge disable host_disable ret=%d\\n\", ret);\n"
          "\tif (is_bonded_dsi && msm_dsi1) {\n"
          "\t\tret = msm_dsi_host_disable(msm_dsi1->host);\n"
          "\t\tpr_info(\"oscaro M5.35 bridge disable host1_disable ret=%d\\n\", ret);\n"
          "\t}\n"
          "}\n"
          "\n")
    anchor = "static void dsi_mgr_bridge_post_disable(struct drm_bridge *bridge)\n"
    if s.count(anchor) != 1:
        sys.exit("ERROR dsi_manager post_disable not recognised")
    s = s.replace(anchor, fn + anchor, 1)
    old = "\t.enable = dsi_mgr_bridge_enable,\n"
    if s.count(old) != 1:
        sys.exit("ERROR dsi_manager bridge funcs not recognised")
    s = s.replace(old, old + "\t.disable = dsi_mgr_bridge_disable,\n", 1)
    open(p, "w").write(s)
    print("dsi_manager bridge .disable host_disable added (M5.35)")
PYEOF8
grep -q "dsi_mgr_bridge_disable" "$K/drivers/gpu/drm/msm/dsi/dsi_manager.c" || {
  echo "ERROR dsi_manager M5.35 bridge disable missing" >&2; exit 1; }
echo "dsi_manager M5.35 wake symmetry assert OK"
# M5.35 WiFi: wlan0 missing / ath10k no probe. Assert the whole
# chain in incremental trees: pd-mapper sm6375 domains (wlan_pd
# servreg), ath10k_snoc + Q6V5_MSS built-in (initramfs no modules).
grep -q 'qcom,sm6375.*sm6350_domains' "$K/drivers/soc/qcom/qcom_pd_mapper.c" || {
  echo "ERROR qcom_pd_mapper sm6375 domains missing (wlan_pd)" >&2; exit 1; }
echo "qcom_pd_mapper sm6375 assert OK (WiFi wlan_pd)"
# M5.70 RTC: pmk8350 RTC regs TZ read-only. allow-set-time
# path regmap writes return EPERM (Hamza hwclock ioctl
# RTC_SET_TIME Operation not permitted, raw 1971). Fall
# back to in-memory offset (same math as nvmem offset
# path) so hwclock -w/-r work this boot; oscaro-clock
# last-clock file persists approx time across reboots.
python3 - "$K/drivers/rtc/rtc-pm8xxx.c" <<'PYEOFRTC'
import sys
p = sys.argv[1]
s = open(p).read()
if "M5.70 RTC offset fallback" in s:
    print("rtc-pm8xxx M5.70 offset fallback already present")
else:
    old = ("\tif (rtc_dd->allow_set_time)\n"
           "\t\trc = __pm8xxx_rtc_set_time(rtc_dd, secs);\n"
           "\telse\n"
           "\t\trc = pm8xxx_rtc_update_offset(rtc_dd, secs);\n")
    new = ("\tif (rtc_dd->allow_set_time) {\n"
           "\t\trc = __pm8xxx_rtc_set_time(rtc_dd, secs);\n"
           "\t\tif (rc == -EPERM || rc == -EACCES) {\n"
           "\t\t\t/* M5.70 RTC offset fallback: TZ read-only regs */\n"
           "\t\t\tu32 raw_secs;\n"
           "\t\t\tif (!pm8xxx_rtc_read_raw(rtc_dd, &raw_secs)) {\n"
           "\t\t\t\trtc_dd->offset = secs - raw_secs;\n"
           "\t\t\t\tdev_info(dev, \"oscaro M5.70 RTC regs read-only, offset=%u\\n\", rtc_dd->offset);\n"
           "\t\t\t\trc = 0;\n"
           "\t\t\t}\n"
           "\t\t}\n"
           "\t} else\n"
           "\t\trc = pm8xxx_rtc_update_offset(rtc_dd, secs);\n")
    if s.count(old) != 1:
        sys.exit("ERROR rtc-pm8xxx set_time block not recognised")
    open(p, "w").write(s.replace(old, new, 1))
    print("rtc-pm8xxx EPERM offset fallback added (M5.70)")
PYEOFRTC
grep -q "M5.70 RTC offset fallback" "$K/drivers/rtc/rtc-pm8xxx.c" || {
  echo "ERROR rtc-pm8xxx M5.70 fallback missing" >&2; exit 1; }
echo "rtc-pm8xxx M5.70 offset fallback assert OK"
copy_if_changed "$REPO/patches/m5/panel-ilitek-ili7807s.c" "$K/drivers/gpu/drm/panel/"
copy_if_changed "$REPO/patches/m5/ilitek-ili7807s-spi.c" "$K/drivers/input/touchscreen/"
# M5.27: fitted touch is ILI7807S (tp_judge_ic_match substring
# rule + overlay ilitek@1; td4377 never registers on this unit).
# Incremental trees carry the TD4377/NT36672C symbol from
# M5.19-M5.26 -- rename back in place, idempotently, no clean.
python3 - "$K/drivers/input/touchscreen/Kconfig" "$K/drivers/input/touchscreen/Makefile" <<'PYEOF'
import sys
kc, mk = sys.argv[1], sys.argv[2]
s = open(kc).read()
if "TOUCHSCREEN_ILITEK_ILI7807S_SPI" not in s:
    s = s.replace("TOUCHSCREEN_SYNAPTICS_TD4377_SPI",
                  "TOUCHSCREEN_ILITEK_ILI7807S_SPI")
    s = s.replace("TOUCHSCREEN_NOVATEK_NT36672C_SPI",
                  "TOUCHSCREEN_ILITEK_ILI7807S_SPI")
    s = s.replace("Synaptics TD4377 TouchComm SPI touchscreen (oscaro)",
                  "Ilitek ILI7807S SPI touchscreen (oscaro)")
    s = s.replace("Novatek NT36672C no-flash SPI touchscreen (oscaro)",
                  "Ilitek ILI7807S SPI touchscreen (oscaro)")
    s = s.replace("TD4377 TDDI touch, host-downloaded firmware (oscaro).",
                  "ILI7807S TDDI touch, host-downloaded firmware (oscaro).")
    s = s.replace("NT36672C TDDI touch, host-downloaded firmware (oscaro).",
                  "ILI7807S TDDI touch, host-downloaded firmware (oscaro).")
    if "depends on SPI\n\tselect DRM_PANEL" not in s:
        s = s.replace("depends on SPI\n\thelp\n\t  ILI7807S",
                      "depends on SPI\n\tselect DRM_PANEL\n\thelp\n\t  ILI7807S")
    open(kc, "w").write(s)
    print("renamed touch Kconfig symbol to ILITEK_ILI7807S_SPI")
s = open(mk).read()
if "ilitek-ili7807s-spi.o" not in s:
    s = s.replace("obj-$(CONFIG_TOUCHSCREEN_SYNAPTICS_TD4377_SPI) += synaptics-td4377-spi.o",
                  "obj-$(CONFIG_TOUCHSCREEN_ILITEK_ILI7807S_SPI) += ilitek-ili7807s-spi.o")
    s = s.replace("obj-$(CONFIG_TOUCHSCREEN_NOVATEK_NT36672C_SPI) += novatek-nt36672c-spi.o",
                  "obj-$(CONFIG_TOUCHSCREEN_ILITEK_ILI7807S_SPI) += ilitek-ili7807s-spi.o")
    open(mk, "w").write(s)
    print("renamed touch Makefile object to ilitek-ili7807s-spi.o")
PYEOF
# M5.28: fresh/partial trees must not silently drop touch/panel.
python3 - "$K/drivers/input/touchscreen/Kconfig" "$K/drivers/input/touchscreen/Makefile" <<'PYEOF2'
import sys
kc, mk = sys.argv[1], sys.argv[2]
s = open(kc).read()
if "TOUCHSCREEN_ILITEK_ILI7807S_SPI" not in s:
    s += ("\nconfig TOUCHSCREEN_ILITEK_ILI7807S_SPI\n"
          "\ttristate \"Ilitek ILI7807S SPI touchscreen (oscaro)\"\n"
          "\tdepends on SPI\n\tselect DRM_PANEL\n\thelp\n"
          "\t  ILI7807S TDDI touch, host-downloaded firmware (oscaro).\n")
    open(kc, "w").write(s)
    print("inserted touch Kconfig entry (was absent)")
s = open(mk).read()
if "ilitek-ili7807s-spi.o" not in s:
    s += "obj-$(CONFIG_TOUCHSCREEN_ILITEK_ILI7807S_SPI) += ilitek-ili7807s-spi.o\n"
    open(mk, "w").write(s)
    print("inserted touch Makefile object (was absent)")
PYEOF2
grep -q "TOUCHSCREEN_ILITEK_ILI7807S_SPI" "$K/drivers/input/touchscreen/Kconfig" || {
  echo "ERROR touch Kconfig symbol missing" >&2; exit 1; }
grep -q "ilitek-ili7807s-spi.o" "$K/drivers/input/touchscreen/Makefile" || {
  echo "ERROR touch Makefile object missing" >&2; exit 1; }
grep -q "DRM_PANEL_ILITEK_ILI7807S" "$K/drivers/gpu/drm/panel/Kconfig" || {
  echo "ERROR panel Kconfig symbol missing" >&2; exit 1; }
log "Installing oscaro DTS"
copy_if_changed "$REPO/dts/sm6375-oneplus-nord-ce2-lite.dts" \
   "$K/arch/arm64/boot/dts/qcom/sm6375-oneplus-nord-ce2-lite.dts"
# M5.46: GPU DT gate, ON by default. M5.45 (GPU disabled) booted
# clean, no flicker, but pixman software render is slow (Hamza).
# Zap exact path now: M5.44 LP offset fix (target_data absolute,
# synthetic-tested) + init extracts all a615_zap split files from
# vendor erofs + msm rebind + GPU_OK gate before freedreno.
# OSCARO_GPU=0 is the escape: gpu+gmu disabled, no oscaro.gpu=1.
# Normalize every build so a previous gate choice cannot leak.
KDTS="$K/arch/arm64/boot/dts/qcom/sm6375-oneplus-nord-ce2-lite.dts"
if [ "${OSCARO_GPU:-1}" = 0 ]; then GPU_DT=disabled; else GPU_DT=okay; fi
sed -i "s/status = \"\(okay\|disabled\)\"; \/\* M5.46 GPU on/status = \"$GPU_DT\"; \/* M5.46 GPU on/; s/status = \"\(okay\|disabled\)\"; \/\* M5.46 with gpu/status = \"$GPU_DT\"; \/* M5.46 with gpu/" "$KDTS"
grep -q "status = \"$GPU_DT\"; /\* M5.46 GPU on" "$KDTS" || { echo "ERROR M5.46 gpu DT gate" >&2; exit 1; }
grep -q "status = \"$GPU_DT\"; /\* M5.46 with gpu" "$KDTS" || { echo "ERROR M5.46 gmu DT gate" >&2; exit 1; }
echo "M5.46 GPU DT status=$GPU_DT (default on, OSCARO_GPU=0 to disable)"
# M5.47: adreno_smmu must carry qcom,adreno-smmu or per-process
# page tables break (msm_iommu "No per-process page tables").
grep -q '"qcom,adreno-smmu"' "$KDTS" || { echo "ERROR M5.47 adreno-smmu compatible missing in DTS" >&2; exit 1; }
echo "M5.47 adreno-smmu compatible OK"
# M5.49: GPU single VDDGX power-domain (core rail,
# downstream vdd-parent=S8A). M5.48 GX+CX two domains
# rebooted: genpd assigns OPP required-dev only for a
# single domain (pmdomain/core.c __genpd_dev_pm_attach),
# msm never attaches a list, so neither rail was voted.
grep -q "power-domains = <&rpmpd SM6375_VDDGX>;" "$KDTS" || {
  echo "ERROR M5.49 GPU single VDDGX power-domain missing in DTS" >&2; exit 1; }
if grep -q "SM6375_VDDGX>, <&rpmpd SM6375_VDDCX" "$KDTS"; then
  echo "ERROR M5.49 GPU two power-domains present (genpd required-dev never assigned)" >&2; exit 1; fi
if grep -qE "required-opps = <&rpmpd_opp_[a-z_]+>, <&rpmpd_opp_" "$KDTS"; then
  echo "ERROR M5.49 duplicated required-opps present in DTS" >&2; exit 1; fi
echo "M5.49 GPU single VDDGX vote OK"
# M5.50 BT: gpio69 SW_CTRL is chip output/input to SoC
# (downstream btpower.c), never enable-gpios OUT_LOW; S5A
# SMPS 984mV always-on (no mainline consumer).
grep -q "swctrl-gpios = <&tlmm 69" "$KDTS" || {
  echo "ERROR M5.50 BT swctrl-gpios missing in DTS" >&2; exit 1; }
if grep -q "enable-gpios = <&tlmm 69" "$KDTS"; then
  echo "ERROR M5.50 BT gpio69 still enable-gpios (SW_CTRL held low)" >&2; exit 1; fi
# M5.52: old grep -A6 window ended before regulator-always-on
# (5-line comment + min/max in between) -> false ERROR on
# Hamza build, DTS was correct. Parse whole s5 block instead.
S5BLK="$(awk '/pm6125_s5: s5 \{/{f=1} f{print} f&&/^\t\t\};/{exit}' "$KDTS")"
for want in "regulator-min-microvolt = <984000>" \
            "regulator-max-microvolt = <984000>" \
            "regulator-always-on" "regulator-boot-on"; do
  printf '%s\n' "$S5BLK" | grep -qF "$want" || {
    echo "ERROR M5.52 S5A BT SMPS missing '$want' in DTS s5 block" >&2; exit 1; }
done
echo "M5.50 BT swctrl+S5A OK"
echo "M5.52 S5A assert block-parse OK"
grep -q "BACKLIGHT_PLATFORM" "$REPO/patches/m5/panel-ilitek-ili7807s.c" || {
  echo "ERROR M5.50 panel backlight not PLATFORM" >&2; exit 1; }
grep -q "powerdevil bluez rfkill" "$REPO/scripts/install-kde-plasma.sh" || {
  echo "ERROR M5.50 install script missing powerdevil/bluez" >&2; exit 1; }
echo "M5.50 brightness/powerdevil OK"
# M5.51 userdata auto-expand: 8G image on 125G partition,
# resize was manual-only -> apt No space. Init grows online
# every boot + systemd fallback service/helper, overlay parity.
grep -q "OSCARO M5.51 userdata grow check" "$REPO/initramfs/init" || {
  echo "ERROR M5.51 init userdata grow missing" >&2; exit 1; }
grep -q "oscaro-grow-rootfs.service" "$REPO/initramfs/init" || {
  echo "ERROR M5.51 grow service missing in init" >&2; exit 1; }
grep -q "oscaro-grow-rootfs.service" "$REPO/scripts/apply-rootfs-overlay.sh" || {
  echo "ERROR M5.51 grow service missing in overlay" >&2; exit 1; }
echo "M5.51 userdata grow OK"
# M5.53 Plasma black screen: KWin must pin DPU card1 (card0 is
# Adreno GPU-only, no connector -> black panel), session must
# fall back to phosh on exit, installer must name daemons.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "KWIN_DRM_DEVICES=/dev/dri/card1" "$f" || {
    echo "ERROR M5.53 KWIN_DRM_DEVICES missing in $f" >&2; exit 1; }
  grep -q "plasma exited rc=" "$f" || {
    echo "ERROR M5.53 plasma phosh fallback missing in $f" >&2; exit 1; }
done
grep -q "powerdevil bluez rfkill upower" "$REPO/scripts/install-kde-plasma.sh" || {
  echo "ERROR M5.58 install script missing powerdevil/bluez/upower" >&2; exit 1; }
echo "M5.53 plasma KWIN card1+fallback OK"
# M5.54 phone WiFi -> USB -> PC: NAT helper init+overlay, PC script.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "oscaro-usb-internet" "$f" || {
    echo "ERROR M5.54 oscaro-usb-internet missing in $f" >&2; exit 1; }
  grep -q "masquerade" "$f" || {
    echo "ERROR M5.54 NAT masquerade missing in $f" >&2; exit 1; }
done
[ -f "$REPO/scripts/pc-usb-internet.sh" ] || {
  echo "ERROR M5.54 scripts/pc-usb-internet.sh missing" >&2; exit 1; }
bash -n "$REPO/scripts/pc-usb-internet.sh" || {
  echo "ERROR M5.54 pc-usb-internet.sh syntax" >&2; exit 1; }
echo "M5.54 usb-internet phone->PC NAT OK"
# M5.55 BT still dead + brightness slider dead: BT node had no
# 32k sleep clock (hci_qca susclk); panel bl write now re-asserts
# WRCTRLD 0x2c + readback log; helpers verbose + one-command
# daemon install (bluez/powerdevil omitted by manual apt line).
# M5.56: old grep -A3 window ended one line before clocks
# (3-line comment between swctrl-gpios and clocks) -> false
# ERROR on Hamza build, DTS was correct. Parse whole
# bluetooth block instead (same fix as M5.52 S5A).
BTBLK="$(awk '/^\tbluetooth \{/{f=1} f{print} f&&/^\t\};/{exit}' "$KDTS")"
for want in 'compatible = "qcom,wcn3990-bt"' \
            "swctrl-gpios = <&tlmm 69" \
            "clocks = <&sleep_clk>"; do
  printf '%s\n' "$BTBLK" | grep -qF "$want" || {
    echo "ERROR M5.55 BT missing '$want' in DTS bluetooth block" >&2; exit 1; }
done
echo "M5.56 BT sleep_clk assert block-parse OK"
grep -q "MIPI_DCS_GET_DISPLAY_BRIGHTNESS" "$REPO/patches/m5/panel-ilitek-ili7807s.c" || {
  echo "ERROR M5.55 panel bl readback missing" >&2; exit 1; }
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "oscaro-fix-bt-brightness" "$f" || {
    echo "ERROR M5.55 fix helper missing in $f" >&2; exit 1; }
  grep -q "verbose BT verdict" "$f" || {
    echo "ERROR M5.55 verbose oscaro-bt missing in $f" >&2; exit 1; }
done
echo "M5.55 BT sleep-clk + brightness readback OK"
# M5.57 slider chain + bluez install: DCS readback proved panel
# OK; slider dead = private dbus-run-session hid powerdevil
# user service + apt update set -e abort left bluez missing.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "M5.57 slider" "$f" || { echo "ERROR M5.57 slider bus fix missing in $f" >&2; exit 1; }
  grep -q "plasma-powerdevil.service" "$f" || { echo "ERROR M5.57 powerdevil service missing in $f" >&2; exit 1; }
  grep -q "WARN apt update failed" "$f" || { echo "ERROR M5.57 apt no-abort missing in $f" >&2; exit 1; }
done
echo "M5.57 slider powerdevil-bus + bluez install OK"
# M5.58: maliit-keyboard no candidate in Kali rolling arm64
# (plasma-keyboard 6.7.4-3 replaced it); one apt line naming
# it aborted everything, bluez/rfkill missing. Essential
# packages individual, keyboard optional; upower + powerdevil
# TimeoutStartSec=60 drop-in (Type=dbus start timed out).
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "M5.58: ONE apt line with maliit-keyboard" "$f" || { echo "ERROR M5.58 individual install missing in $f" >&2; exit 1; }
  grep -q "for pkg in bluez powerdevil rfkill upower" "$f" || { echo "ERROR M5.58 essential list missing in $f" >&2; exit 1; }
  grep -q "plasma-keyboard maliit-keyboard" "$f" || { echo "ERROR M5.58 keyboard fallback missing in $f" >&2; exit 1; }
  grep -q "TimeoutStartSec=60" "$f" || { echo "ERROR M5.58 powerdevil timeout drop-in missing in $f" >&2; exit 1; }
  grep -q "upower.service" "$f" || { echo "ERROR M5.58 upower enable missing in $f" >&2; exit 1; }
  if grep -q "apt-get install -y --no-install-recommends bluez powerdevil rfkill maliit-keyboard" "$f"; then
    echo "ERROR M5.58 old all-in-one maliit apt line still in $f" >&2; exit 1; fi
done
grep -q "plasma-keyboard maliit-keyboard" "$REPO/scripts/install-kde-plasma.sh" || {
  echo "ERROR M5.58 installer keyboard fallback missing" >&2; exit 1; }
echo "M5.58 essential-individual + plasma-keyboard + upower/powerdevil-timeout OK"
# M5.59 powerdevil xcb crash loop x94: autostart before
# compositor, Qt xcb could not connect to display, ABRT.
# Drop-in offscreen + RestartSec=10 + start limit, plasma
# log pre-created 666 (kali cannot create in /var/log),
# WAYLAND_DISPLAY imported in plasma session.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "Environment=QT_QPA_PLATFORM=offscreen" "$f" || { echo "ERROR M5.59 powerdevil offscreen missing in $f" >&2; exit 1; }
  grep -q "StartLimitBurst=5" "$f" || { echo "ERROR M5.59 powerdevil start limit missing in $f" >&2; exit 1; }
  grep -q "RestartSec=10" "$f" || { echo "ERROR M5.59 powerdevil RestartSec missing in $f" >&2; exit 1; }
  grep -q "WAYLAND_DISPLAY=wayland-0" "$f" || { echo "ERROR M5.59 WAYLAND_DISPLAY missing in $f" >&2; exit 1; }
  grep -q "chmod 666.*oscaro-plasma.log" "$f" || { echo "ERROR M5.59 plasma log pre-create missing in $f" >&2; exit 1; }
done
echo "M5.59 powerdevil offscreen + crash-loop limit + plasma log OK"
# M5.60 upower.service failed to start: Type=dbus +
# ProtectSystem=strict ReadWritePaths=/var/lib/upower,
# missing state dir kills namespace; polkitd missing.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "upower.service.d/oscaro.conf" "$f" || { echo "ERROR M5.60 upower drop-in missing in $f" >&2; exit 1; }
  grep -q "StateDirectory=upower" "$f" || { echo "ERROR M5.60 StateDirectory missing in $f" >&2; exit 1; }
  grep -q "for pkg in bluez powerdevil rfkill upower polkitd" "$f" || { echo "ERROR M5.60 polkitd essential missing in $f" >&2; exit 1; }
  grep -q "journalctl -b -u upower.service" "$f" || { echo "ERROR M5.60 upower journal diag missing in $f" >&2; exit 1; }
  grep -q "/sys/class/power_supply" "$f" || { echo "ERROR M5.60 power_supply diag missing in $f" >&2; exit 1; }
done
echo "M5.60 upower StateDirectory+polkitd+journal-diag OK"
# M5.61 old userdata no-journal: initramfs has no e2fsprogs,
# tune2fs/e2fsck were absent no-ops, mount data=ordered was
# rejected (EXT4-fs can't mount with data=) -> stuck initramfs.
# Journal detect via superblock byte 1116, mount retry plain/ro,
# rootfs tune2fs -j after mount, fstab without journal-only opts.
grep -q "oscaro_has_journal" "$REPO/initramfs/init" || { echo "ERROR M5.61 journal detect missing in init" >&2; exit 1; }
grep -q "skip=1116" "$REPO/initramfs/init" || { echo "ERROR M5.61 superblock journal byte missing in init" >&2; exit 1; }
grep -q 'MOUNT_OPTS="rw,noatime"' "$REPO/initramfs/init" || { echo "ERROR M5.61 no-journal mount opts missing in init" >&2; exit 1; }
grep -q "OSCARO M5.62 mount FAILED" "$REPO/initramfs/init" || { echo "ERROR M5.61 mount retry verdict missing in init" >&2; exit 1; }
grep -q "chroot /mnt/root /usr/sbin/tune2fs -j" "$REPO/initramfs/init" || { echo "ERROR M5.61 rootfs tune2fs journal add missing in init" >&2; exit 1; }
if grep -q "defaults,noatime,data=" "$REPO/initramfs/init" "$REPO/scripts/make-userdata-rootfs-image.sh"; then
  echo "ERROR M5.61 fstab still has journal-only data= opts" >&2; exit 1
fi
echo "M5.61 no-journal userdata mount retry + rootfs tune2fs OK"
# M5.62 Hamza log: mounted journal=0, rootfs tune2fs rc=1,
# resize ok, EXT4 checksum errors "run e2fsck -D" under systemd.
# Real arm64 e2fsprogs in initramfs (Debian bookworm debs,
# sha256-verified below), offline e2fsck -D -y + tune2fs -j +
# resize2fs before mount, df verify fs extends full partition.
grep -q "OSCARO M5.62 offline e2fsck -D -y" "$REPO/initramfs/init" || { echo "ERROR M5.62 offline e2fsck -D missing in init" >&2; exit 1; }
grep -q "/sbin/e2fsck -D -y /dev/disk/by-partlabel/userdata" "$REPO/initramfs/init" || { echo "ERROR M5.62 e2fsck -D -y cmd missing in init" >&2; exit 1; }
grep -q "/sbin/tune2fs -j /dev/disk/by-partlabel/userdata" "$REPO/initramfs/init" || { echo "ERROR M5.62 offline tune2fs -j missing in init" >&2; exit 1; }
grep -q "/sbin/resize2fs /dev/disk/by-partlabel/userdata" "$REPO/initramfs/init" || { echo "ERROR M5.62 offline resize2fs missing in init" >&2; exit 1; }
grep -q "OSCARO M5.62 df verify" "$REPO/initramfs/init" || { echo "ERROR M5.62 df verify missing in init" >&2; exit 1; }
grep -q "OSCARO M5.62 userdata full size OK" "$REPO/initramfs/init" || { echo "ERROR M5.62 full-size verdict missing in init" >&2; exit 1; }
grep -q "e2fsprogs-arm64" "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.62 e2fsprogs fetch missing in setup" >&2; exit 1; }
grep -q "binary-arm64/Packages.gz" "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.62 arm64 Packages fetch missing in setup" >&2; exit 1; }
grep -q "sha256sum -c" "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.62 deb sha256 verify missing in setup" >&2; exit 1; }
echo "M5.62 initramfs e2fsprogs offline fsck/journal/resize + df verify OK"
# M5.63 Hamza photos: phosh slider dead, polkit helper setuid,
# battery 0%, cutout/scale alignment. Setuid repair + polkit
# YES rules kali NM/upower/logind + backlight video 664 +
# oscaro-perms boot service + phosh user bus + phoc scale 2.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "M5.63 setuid" "$f" || { echo "ERROR M5.63 setuid repair missing in $f" >&2; exit 1; }
  grep -q "polkit-agent-helper-1" "$f" || { echo "ERROR M5.63 polkit helper missing in $f" >&2; exit 1; }
  grep -q "49-oscaro-kali.rules" "$f" || { echo "ERROR M5.63 polkit rules missing in $f" >&2; exit 1; }
  grep -q "org.freedesktop.NetworkManager" "$f" || { echo "ERROR M5.63 NM polkit missing in $f" >&2; exit 1; }
  grep -q "oscaro-perms.service" "$f" || { echo "ERROR M5.63 perms service missing in $f" >&2; exit 1; }
  grep -q 'ACTION=="add|change"' "$f" || { echo "ERROR M5.63 backlight udev add|change missing in $f" >&2; exit 1; }
done
echo "M5.63 phosh slider/polkit-setuid/battery OK"
# M5.64 Hamza: scale 2 scaled down everything, revert previous
# DPI (stock phoc.ini 300%, ini removed, cutout kept); slider
# still dead: gsd-power enabled+started, logind active session
# (chvt 7/UtmpIdentifier), backlight uaccess+666, gsd essential.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "rm -f" "$f" && grep -q "oscaro-phoc.ini" "$f" || { echo "ERROR M5.64 phoc ini removal missing in $f" >&2; exit 1; }
  if grep -q "scale = 2" "$f"; then echo "ERROR M5.64 scale=2 still in $f" >&2; exit 1; fi
  grep -q "org.gnome.SettingsDaemon.Power.service" "$f" || { echo "ERROR M5.64 gsd-power missing in $f" >&2; exit 1; }
  grep -q "gnome-settings-daemon" "$f" || { echo "ERROR M5.64 gsd essential missing in $f" >&2; exit 1; }
  grep -q 'TAG+="uaccess"' "$f" || { echo "ERROR M5.64 backlight uaccess missing in $f" >&2; exit 1; }
  grep -q "chmod 666" "$f" || { echo "ERROR M5.64 backlight 666 missing in $f" >&2; exit 1; }
  grep -q "UtmpIdentifier=tty7" "$f" || { echo "ERROR M5.64 UtmpIdentifier missing in $f" >&2; exit 1; }
  grep -q "UtmpIdentifier=tty7" "$f" || { echo "ERROR M5.64 UtmpIdentifier missing in $f" >&2; exit 1; }
  grep -q "gmobile" "$f" || { echo "ERROR M5.64 gmobile cutout lost in $f" >&2; exit 1; }
done
echo "M5.64 scale-revert + gsd-power/logind-session/uaccess slider OK"
# M5.66 RTC: pmk8350_rtc okay, pm6125_rtc disabled (TZ blocks
# 0x6046); clock-first fix helper; dpkg dirs every boot.
grep -A2 "&pmk8350_rtc" "$REPO/dts/sm6375-oneplus-nord-ce2-lite.dts" | grep -q 'status = "okay"' || { echo "ERROR M5.66 pmk8350_rtc not okay" >&2; exit 1; }
grep -A2 "&pm6125_rtc" "$REPO/dts/sm6375-oneplus-nord-ce2-lite.dts" | grep -q 'status = "disabled"' || { echo "ERROR M5.66 pm6125_rtc not disabled" >&2; exit 1; }
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "M5.66 clock first" "$f" || { echo "ERROR M5.66 clock-first missing in $f" >&2; exit 1; }
  grep -q "hwclock --systohc" "$f" || { echo "ERROR M5.66 hwclock missing in $f" >&2; exit 1; }
  grep -q "lock-frontend" "$f" || { echo "ERROR M5.66 dpkg dirs missing in $f" >&2; exit 1; }
done
echo "M5.66 pmk8350 RTC + clock-first bluez install + dpkg dirs OK"
# M5.67 BT UART alias: geni serial Invalid line -19 fix
grep -q "serial1 = &uart1" "$REPO/dts/sm6375-oneplus-nord-ce2-lite.dts" || { echo "ERROR M5.67 serial1 alias missing" >&2; exit 1; }
grep -q "hsuart0 = &uart1" "$REPO/dts/sm6375-oneplus-nord-ce2-lite.dts" || { echo "ERROR M5.67 hsuart0 alias missing" >&2; exit 1; }
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "util-linux-extra" "$f" || { echo "ERROR M5.67 util-linux-extra missing in $f" >&2; exit 1; }
done
echo "M5.67 BT serial1/hsuart0 alias + util-linux-extra hwclock OK"
# M5.68 out/ cleanup: prune old versions, intermediates in src/,
# sha256 only the kept files.
grep -q "prune_out()" "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.68 prune_out missing" >&2; exit 1; }
grep -q 'Image-\*' "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.68 Image prune missing" >&2; exit 1; }
grep -q 'initramfs-\*.cpio.gz' "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.68 initramfs prune missing" >&2; exit 1; }
grep -q 'README-TEST\*.md' "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.68 README prune missing" >&2; exit 1; }
grep -q 'SRC/initramfs.cpio.gz' "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.68 initramfs not in src" >&2; exit 1; }
grep -q "sha256sum boot.img vendor_boot.img vbmeta-disabled.img" "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.68 sha kept-only missing" >&2; exit 1; }
if grep -qE 'sha256sum [*] >' "$REPO/scripts/setup-and-build.sh"; then echo "ERROR M5.68 sha still globs all out files" >&2; exit 1; fi
if grep -q 'OUT/Image[-]' "$REPO/scripts/setup-and-build.sh"; then echo "ERROR M5.68 versioned Image still copied to out" >&2; exit 1; fi
echo "M5.68 out cleanup prune old Image/initramfs/dtb/README + sha kept-only OK"
# M5.69 upower 217/USER namespacing + RTC allow-set-time +
# oscaro-clock HTTP-Date (curl/wget/python3) + boot service.
grep -A8 "&pmk8350_rtc" "$REPO/dts/sm6375-oneplus-nord-ce2-lite.dts" | grep -q "allow-set-time" || { echo "ERROR M5.69 pmk8350 allow-set-time missing" >&2; exit 1; }
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "DynamicUser=no" "$f" || { echo "ERROR M5.69 upower DynamicUser missing in $f" >&2; exit 1; }
  grep -q "PrivateUsers=false" "$f" || { echo "ERROR M5.69 upower PrivateUsers missing in $f" >&2; exit 1; }
  grep -q "ProtectSystem=false" "$f" || { echo "ERROR M5.69 upower ProtectSystem missing in $f" >&2; exit 1; }
  grep -q "oscaro-clock" "$f" || { echo "ERROR M5.69 oscaro-clock missing in $f" >&2; exit 1; }
  grep -q "hwclock --systohc --utc --verbose" "$f" || { echo "ERROR M5.69 hwclock verbose missing in $f" >&2; exit 1; }
  if grep -q "^ProtectSystem=strict" "$f"; then echo "ERROR M5.69 upower ProtectSystem=strict remains in $f" >&2; exit 1; fi
done
echo "M5.69 upower no-namespace + RTC allow-set-time + oscaro-clock OK"
# M5.70 BT hci0 DOWN RAW (QCA setup done, bluetoothd never
# powered it) + RTC EPERM fallback + last-clock persistence.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "hciconfig hci0 up" "$f" || { echo "ERROR M5.70 hciconfig up missing in $f" >&2; exit 1; }
  grep -q "AutoEnable=true" "$f" || { echo "ERROR M5.70 AutoEnable missing in $f" >&2; exit 1; }
  grep -q "oscaro-bt-up.service" "$f" || { echo "ERROR M5.70 bt-up service missing in $f" >&2; exit 1; }
  grep -q "last-clock" "$f" || { echo "ERROR M5.70 last-clock missing in $f" >&2; exit 1; }
done
grep -q "M5.70 RTC offset fallback" "$REPO/scripts/setup-and-build.sh" || { echo "ERROR M5.70 rtc patch missing" >&2; exit 1; }
echo "M5.70 BT hciconfig-up/AutoEnable + RTC EPERM offset fallback + last-clock OK"
# M5.71 not booting to Phosh/main screen: init lacked
# default.target=graphical + seatd enable (overlay had both),
# StartLimitBurst=3 could kill GUI forever after fast crashes.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "default.target" "$f" || { echo "ERROR M5.71 default.target missing in $f" >&2; exit 1; }
  grep -q "StartLimitIntervalSec=0" "$f" || { echo "ERROR M5.71 no start-limit missing in $f" >&2; exit 1; }
  grep -q "oscaro-gui-log" "$f" || { echo "ERROR M5.71 gui-log missing in $f" >&2; exit 1; }
  grep -q "oscaro-gui backlight" "$f" || { echo "ERROR M5.71 backlight restore missing in $f" >&2; exit 1; }
done
grep -q "seatd.service" "$REPO/initramfs/init" || { echo "ERROR M5.71 seatd enable missing in init" >&2; exit 1; }
echo "M5.71 phosh boot default-target/seatd/no-start-limit/backlight/gui-log OK"
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "ExecStartPre=-/usr/bin/chvt" "$f" && { echo "ERROR M5.72 chvt ExecStartPre still in $f" >&2; exit 1; }
  grep -q "M5.72 chvt ExecStartPre REMOVED" "$f" || { echo "ERROR M5.72 chvt removal missing in $f" >&2; exit 1; }
done
echo "M5.72 chvt ExecStartPre removed, PAM/Utmp session OK"
# M5.73 lockscreen seen then back to login/console: phosh
# exit killed phoc session; debug flood; 1971->2026 clock
# jump mid-session; seatd race; getty on tty7.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "restart in-session" "$f" || { echo "ERROR M5.73 phosh in-session restart missing in $f" >&2; exit 1; }
  grep -q "crash-loop pixman fallback" "$f" || { echo "ERROR M5.73 pixman crash fallback missing in $f" >&2; exit 1; }
  grep -q "waiting seatd.sock" "$f" || { echo "ERROR M5.73 seatd wait missing in $f" >&2; exit 1; }
  grep -q "timeout 2 chvt 7" "$f" || { echo "ERROR M5.73 timeout chvt missing in $f" >&2; exit 1; }
  grep -q "NAutoVTs=0" "$f" || { echo "ERROR M5.73 logind NAutoVTs missing in $f" >&2; exit 1; }
  grep -q "getty@tty7" "$f" || { echo "ERROR M5.73 getty tty7 mask missing in $f" >&2; exit 1; }
  grep -q "coredumpctl list" "$f" || { echo "ERROR M5.73 gui-log coredump missing in $f" >&2; exit 1; }
  if grep -q "WLR_DEBUG=1" "$f"; then echo "ERROR M5.73 WLR_DEBUG flood remains in $f" >&2; exit 1; fi
  if grep -q "G_MESSAGES_DEBUG=all" "$f"; then echo "ERROR M5.73 G_MESSAGES_DEBUG flood remains in $f" >&2; exit 1; fi
done
grep -q "1798156800" "$REPO/initramfs/init" || { echo "ERROR M5.73 clock floor missing in init" >&2; exit 1; }
echo "M5.73 phosh in-session restart + pixman crash fallback + clock floor + seat/VT OK"
# M5.74 BT UNCONFIGURED (BD==NVM generic, no DT property)
# + phosh lock bounce: btmgmt public-addr + auto-unlock.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "btmgmt --index 0 public-addr" "$f" || { echo "ERROR M5.74 btmgmt public-addr missing in $f" >&2; exit 1; }
  grep -q "bt-public-addr" "$f" || { echo "ERROR M5.74 persistent BT addr missing in $f" >&2; exit 1; }
  grep -q "ExecStart=/usr/local/sbin/oscaro-bt-up" "$f" || { echo "ERROR M5.74 bt-up service missing in $f" >&2; exit 1; }
  grep -q "lock-enabled false" "$f" || { echo "ERROR M5.74 phosh lock disable missing in $f" >&2; exit 1; }
  grep -q "loginctl unlock-sessions" "$f" || { echo "ERROR M5.74 phosh auto-unlock missing in $f" >&2; exit 1; }
done
echo "M5.74 BT public-addr UNCONFIGURED fix + phosh auto-unlock OK"
# M5.75 phosh home root cause: starts locked, PAM unlock
# unreachable; phosh(1) --unlocked + require-unlock=false.
# BT public-addr timing: AUTO_OFF grace + bluetoothd race.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "phosh --unlocked" "$f" || { echo "ERROR M5.75 phosh --unlocked missing in $f" >&2; exit 1; }
  grep -q "require-unlock false" "$f" || { echo "ERROR M5.75 require-unlock missing in $f" >&2; exit 1; }
  grep -q "oscaro-phosh-pixman-next" "$f" || { echo "ERROR M5.75 pixman-next missing in $f" >&2; exit 1; }
  grep -q "fallback terminal" "$f" || { echo "ERROR M5.75 fallback terminal missing in $f" >&2; exit 1; }
  grep -q "linger/kali" "$f" || { echo "ERROR M5.75 linger missing in $f" >&2; exit 1; }
  grep -q "systemctl stop bluetooth.service" "$f" || { echo "ERROR M5.75 bt stop-bluetoothd missing in $f" >&2; exit 1; }
  grep -q "oscaro-bt-up verdict" "$f" || { echo "ERROR M5.75 bt verdict missing in $f" >&2; exit 1; }
  if grep -q "^  /usr/libexec/phosh; rc=" "$f"; then echo "ERROR M5.75 bare phosh (locked) remains in $f" >&2; exit 1; fi
done
echo "M5.75 phosh --unlocked home + BT public-addr timing OK"
# M5.76 BT UP RUNNING proven. Phosh session clean-exit ~2s
# restart loop; gsd unit names wrong (Debian namespaced);
# hwclock 1971 until systohc (offset needs a write).
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "org.gnome.SettingsDaemon.Power.service" "$f" || { echo "ERROR M5.76 gsd Power unit missing in $f" >&2; exit 1; }
  grep -q "org.gnome.SettingsDaemon.MediaKeys.service" "$f" || { echo "ERROR M5.76 gsd MediaKeys unit missing in $f" >&2; exit 1; }
  grep -q "waiting wayland socket" "$f" || { echo "ERROR M5.76 wayland wait missing in $f" >&2; exit 1; }
  grep -q "retry forever in-session" "$f" || { echo "ERROR M5.76 session retry-forever missing in $f" >&2; exit 1; }
  grep -q "OSCARO_PIXMAN=1" "$f" || { echo "ERROR M5.76 pixman env missing in $f" >&2; exit 1; }
  if grep -q "start gsd-power" "$f"; then echo "ERROR M5.76 wrong gsd unit remains in $f" >&2; exit 1; fi
done
grep -q "M5.76 RTC systohc" "$REPO/initramfs/init" || { echo "ERROR M5.76 RTC systohc missing in init" >&2; exit 1; }
echo "M5.76 gsd unit names + session retry-forever + RTC systohc OK"
# M5.77 session died in pre-phosh gsettings/gsd path,
# restarted launcher hung 8min no phoc. Phosh first,
# bg timeout helpers, in-debug + external watchdog,
# short gui-log.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "bg helpers start" "$f" || { echo "ERROR M5.77 bg helpers missing in $f" >&2; exit 1; }
  grep -q "schema absent, skip" "$f" || { echo "ERROR M5.77 schema guard missing in $f" >&2; exit 1; }
  grep -q "trap '' HUP" "$f" || { echo "ERROR M5.77 HUP trap missing in $f" >&2; exit 1; }
  grep -q "no phosh proc, killing phoc" "$f" || { echo "ERROR M5.77 in-debug watchdog missing in $f" >&2; exit 1; }
  grep -q "oscaro-gui-watchdog.service" "$f" || { echo "ERROR M5.77 gui watchdog service missing in $f" >&2; exit 1; }
  grep -q "short gui log" "$f" || { echo "ERROR M5.77 short gui-log missing in $f" >&2; exit 1; }
done
echo "M5.77 phosh-first session + bg helpers + gui watchdog + short gui-log OK"
# M5.78 build fail: M5.77 short gui-log dropped the
# coredumpctl line the M5.73 assert checks. Restored
# guarded (absent binary = silent, present = tail 5).
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "command -v coredumpctl" "$f" || { echo "ERROR M5.78 gui-log coredump guard missing in $f" >&2; exit 1; }
done
echo "M5.78 gui-log coredump restored + stale-assert audit OK"
# M5.79 Gtk cannot open display :0: DISPLAY inherited +
# stale wayland socket. Wayland-only env, newest-socket
# discovery, no DISPLAY import, short fallback, watchdog
# restart timeout.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "discover_wayland" "$f" || { echo "ERROR M5.79 discover_wayland missing in $f" >&2; exit 1; }
  grep -q "GDK_BACKEND=wayland" "$f" || { echo "ERROR M5.79 GDK wayland missing in $f" >&2; exit 1; }
  grep -q "unset DISPLAY" "$f" || { echo "ERROR M5.79 unset DISPLAY missing in $f" >&2; exit 1; }
  grep -q "stale wayland sockets cleaned" "$f" || { echo "ERROR M5.79 stale socket clean missing in $f" >&2; exit 1; }
  grep -q "timeout 20 systemctl restart phosh.service" "$f" || { echo "ERROR M5.79 watchdog restart timeout missing in $f" >&2; exit 1; }
  if grep -q "sleep 20" "$f"; then echo "ERROR M5.79 fallback sleep 20 remains in $f" >&2; exit 1; fi
done
echo "M5.79 wayland-only env + newest socket + watchdog timeout OK"
# M5.80 Kali boot animation: Plymouth theme oscaro in
# rootfs (busybox initramfs has no plymouth), fail-soft
# start/quit, quit Before phosh (DRM master for phoc).
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "themes/oscaro/oscaro.plymouth" "$f" || { echo "ERROR M5.80 plymouth theme missing in $f" >&2; exit 1; }
  grep -q "ModuleName=script" "$f" || { echo "ERROR M5.80 plymouth script module missing in $f" >&2; exit 1; }
  grep -q "oscaro-plymouth-install" "$f" || { echo "ERROR M5.80 plymouth install helper missing in $f" >&2; exit 1; }
  grep -q "plymouthd missing, plain boot" "$f" || { echo "ERROR M5.80 plymouth fallback missing in $f" >&2; exit 1; }
  grep -q "Before=phosh.service" "$f" || { echo "ERROR M5.80 plymouth quit order missing in $f" >&2; exit 1; }
  grep -q "timeout 5 plymouth quit" "$f" || { echo "ERROR M5.80 plymouth quit timeout missing in $f" >&2; exit 1; }
done
echo "M5.80 plymouth oscaro theme + fail-soft start/quit + install helper OK"
# M5.81 Gtk "cannot open display: " (empty) with
# wayland=wayland-0: relative name + foreign/empty
# XDG_RUNTIME_DIR from PAM user-switch resolves nowhere.
# Force /run/user/1000, WAYLAND_DISPLAY=full socket path.
for f in "$REPO/initramfs/init" "$REPO/scripts/apply-rootfs-overlay.sh"; do
  grep -q "export XDG_RUNTIME_DIR=/run/user/1000 HOME=/home/kali" "$f" || { echo "ERROR M5.81 forced runtime dir missing in $f" >&2; exit 1; }
  grep -q "WAYLAND_DISPLAY as FULL socket path" "$f" || { echo "ERROR M5.81 full socket path missing in $f" >&2; exit 1; }
  grep -q "wayland connect OK" "$f" || { echo "ERROR M5.81 connect probe missing in $f" >&2; exit 1; }
  grep -q "Environment=XDG_RUNTIME_DIR=/run/user/1000" "$f" || { echo "ERROR M5.81 drop-in runtime env missing in $f" >&2; exit 1; }
done
echo "M5.81 forced XDG_RUNTIME_DIR + full wayland socket path OK"
QMK="$K/arch/arm64/boot/dts/qcom/Makefile"
grep -q "sm6375-oneplus-nord-ce2-lite.dtb" "$QMK" || \
  printf 'dtb-$(CONFIG_ARCH_QCOM) += sm6375-oneplus-nord-ce2-lite.dtb\n' >> "$QMK"

log "Configuring kernel (oscaro-m5.51.config)"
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
  for sym in STATIC TC SHA1_HWACCEL SHA256_HWACCEL CP TEE TOUCH CHMOD CHOWN RM MV RMDIR INSTALL; do
    case "$sym" in
      STATIC|CP|TEE|TOUCH|CHMOD|CHOWN|RM|MV|RMDIR|INSTALL) val="CONFIG_$sym=y" ;;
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
         switch_root sync halt unshare blkdiscard blockdev losetup stat tr cut sort uniq wc sha256sum md5sum base64 xxd od strings readlink realpath timeout flock setsid nohup \
         cp mv rm rmdir chmod chown tee touch install mktemp mknod mkfifo test expr pwd whoami uptime watch less diff cmp gunzip zcat cksum comm tac rev arch nproc hwclock sysctl modinfo rmmod depmod logger nice renice unzip route arp netstat blkid findfs fdisk lsblk mke2fs fsck killall pidof pgrep fuser devmem i2cget i2cset i2cdetect; do
  ln -sf busybox "$ROOT/bin/$a"
done
# M5.38: fail loud if a required applet symlink is missing (cp/tee/touch
# missing broke modem/zap firmware copy in M5.37). init also runs
# busybox --install -s /bin as belt-and-braces for any future omission.
for a in cp tee touch chmod rm mv sh mount switch_root; do
  [ -L "$ROOT/bin/$a" ] || { echo "ERROR initramfs applet symlink missing: $a" >&2; exit 1; }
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
# M5.27: fitted IC is ILI7807S (tp_judge_ic_match + ilitek@1).
# Blob = firmware-data-0 in ilitek@1, oscar-21707-tp.dtsi.
# Fetch dtsi once, extract+verify every build.
TP_DTSI="$FWCACHE/oscar-21707-tp.dtsi"
TP_BIN="$FWCACHE/ilitek/AB258_DS_ILI001.bin"
if [ ! -s "$TP_DTSI" ]; then
  log "Fetching touch firmware dtsi (OnePlusOSS oscar-21707-tp.dtsi)"
  curl -fsL "https://raw.githubusercontent.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm6375/oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g/vendor/qcom/proprietary/devicetree/oscar/oscar-21707-tp.dtsi" \
    -o "$TP_DTSI.tmp" || { echo "ERROR touch fw dtsi download failed" >&2; exit 1; }
  mv "$TP_DTSI.tmp" "$TP_DTSI"
fi
python3 "$REPO/scripts/extract-touch-fw.py" "$TP_DTSI" "$FWCACHE" || {
  echo "ERROR touch fw extract/verify failed" >&2; exit 1; }
[ "$(stat -c%s "$TP_BIN")" = "139520" ] || {
  echo "ERROR touch fw size != 139520" >&2; exit 1; }
mkdir -p "$ROOT/lib/firmware/ilitek"
copy_if_changed "$TP_BIN" "$ROOT/lib/firmware/ilitek/AB258_DS_ILI001.bin"
echo "touch fw: AB258_DS_ILI001.bin (139520 bytes) in initramfs"
# M5.62 e2fsprogs arm64 for initramfs: e2fsck/tune2fs/resize2fs
# + libs + loader, fetched like firmware (never in git).
# Debian bookworm arm64 debs, sha256 from Packages.gz verified,
# fail loud on any missing/empty/non-arm64 file. Hamza M5.61
# log: no-journal mount, tune2fs rc=1, ext4 checksum errors
# "run e2fsck -D" -- impossible without these in initramfs.
E2CACHE="$FWCACHE/e2fsprogs-arm64"
E2STAGE="$E2CACHE/stage"
if [ ! -x "$E2STAGE/sbin/e2fsck" ] || [ ! -x "$E2STAGE/sbin/tune2fs" ] || \
   [ ! -x "$E2STAGE/sbin/resize2fs" ]; then
  command -v dpkg-deb >/dev/null || { echo "ERROR dpkg-deb not found (install dpkg)" >&2; exit 1; }
  log "Fetching arm64 e2fsprogs debs (Debian bookworm)"
  rm -rf "$E2STAGE"; mkdir -p "$E2CACHE/debs" "$E2STAGE"
  curl -fsL "https://deb.debian.org/debian/dists/bookworm/main/binary-arm64/Packages.gz" \
    -o "$E2CACHE/Packages.gz" || { echo "ERROR e2fsprogs Packages.gz download failed" >&2; exit 1; }
  python3 - "$E2CACHE/Packages.gz" > "$E2CACHE/manifest.tsv" <<'PYEOF'
import gzip, sys
want = {"e2fsprogs", "libext2fs2", "libcom-err2", "libss2",
        "libblkid1", "libuuid1", "libc6", "libgcc-s1"}
found, cur = {}, {}
for line in gzip.open(sys.argv[1], "rt", errors="replace"):
    if line.strip() == "":
        if cur.get("Package") in want:
            found[cur["Package"]] = cur
        cur = {}
    elif ": " in line and not line[0].isspace():
        k, v = line.rstrip("\n").split(": ", 1)
        cur[k] = v
missing = want - set(found)
if missing:
    sys.exit("ERROR e2fsprogs packages not in Packages.gz: %s" % sorted(missing))
for name in sorted(found):
    p = found[name]
    print("%s\t%s\t%s" % (name, p["Filename"], p["SHA256"]))
PYEOF
  while IFS="$(printf '\t')" read -r pkg filename sha; do
    deb="$E2CACHE/debs/$(basename "$filename")"
    if [ ! -s "$deb" ]; then
      curl -fsL "https://deb.debian.org/debian/$filename" -o "$deb.tmp" || {
        echo "ERROR e2fsprogs deb download failed: $pkg $filename" >&2; exit 1; }
      mv "$deb.tmp" "$deb"
    fi
    echo "$sha  $deb" | sha256sum -c - >/dev/null || {
      echo "ERROR e2fsprogs deb sha256 mismatch: $pkg" >&2; exit 1; }
    dpkg-deb -x "$deb" "$E2STAGE" || {
      echo "ERROR e2fsprogs deb extract failed: $pkg" >&2; exit 1; }
  done < "$E2CACHE/manifest.tsv"
fi
mkdir -p "$ROOT/sbin" "$ROOT/lib/aarch64-linux-gnu" "$ROOT/etc"
for b in e2fsck tune2fs resize2fs; do
  src=""
  for cand in "$E2STAGE/sbin/$b" "$E2STAGE/usr/sbin/$b"; do
    [ -x "$cand" ] && src="$cand" && break
  done
  [ -n "$src" ] || { echo "ERROR e2fsprogs binary missing after extract: $b" >&2; exit 1; }
  copy_if_changed "$src" "$ROOT/sbin/$b"
  chmod 755 "$ROOT/sbin/$b"
  file "$ROOT/sbin/$b" | grep -q "ARM aarch64" || {
    echo "ERROR $b is not arm64; refusing to package" >&2; exit 1; }
done
for lib in ld-linux-aarch64.so.1 libc.so.6 libm.so.6 libgcc_s.so.1 \
           libext2fs.so.2 libcom_err.so.2 libe2p.so.2 libss.so.2 \
           libblkid.so.1 libuuid.so.1; do
  found=0
  for dir in "$E2STAGE/lib/aarch64-linux-gnu" "$E2STAGE/usr/lib/aarch64-linux-gnu"; do
    for f in "$dir/$lib" "$dir/$lib".*; do
      if [ -e "$f" ] || [ -L "$f" ]; then
        cp -a "$f" "$ROOT/lib/aarch64-linux-gnu/"
        found=1
      fi
    done
  done
  [ "$found" = 1 ] || { echo "ERROR e2fsprogs lib missing after extract: $lib" >&2; exit 1; }
done
ln -sf aarch64-linux-gnu/ld-linux-aarch64.so.1 "$ROOT/lib/ld-linux-aarch64.so.1"
[ -f "$E2STAGE/etc/mke2fs.conf" ] && cp "$E2STAGE/etc/mke2fs.conf" "$ROOT/etc/mke2fs.conf"
ls -l "$ROOT/sbin/e2fsck" "$ROOT/sbin/tune2fs" "$ROOT/sbin/resize2fs" "$ROOT/lib/ld-linux-aarch64.so.1"
echo "e2fsprogs arm64 in initramfs: e2fsck tune2fs resize2fs + libs"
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
# M5.41 firmware check FAIL LOUD: every firmware file the initramfs
# must carry, present + non-empty, before packaging. Zap is the one
# exception: device-signed, extracted at runtime from vendor in
# super (never in git/initramfs), so instead prove the extractor
# here: host-compile oscaro-lp-vendor and run it on a synthetic
# super with exact AOSP layout (geometry@4096, backup geo@8192,
# metadata@12288). M5.40 probed 8192/end-of-super -> vendor never
# found -> zap -2 on device. This test would have caught it.
for f in lib/firmware/qcom/a630_sqe.fw \
         lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin \
         lib/firmware/ath10k/WCN3990/hw1.0/firmware-5.bin \
         lib/firmware/qca/crbtfw21.tlv lib/firmware/qca/crnv21.bin \
         lib/firmware/regulatory.db lib/firmware/regulatory.db.p7s \
         lib/firmware/ilitek/AB258_DS_ILI001.bin \
         sbin/e2fsck sbin/tune2fs sbin/resize2fs lib/aarch64-linux-gnu/libext2fs.so.2 lib/aarch64-linux-gnu/libc.so.6 lib/aarch64-linux-gnu/ld-linux-aarch64.so.1 usr/sbin/rmtfs usr/sbin/tqftpserv usr/sbin/oscaro-lp-vendor; do
  [ -s "$ROOT/$f" ] || { echo "ERROR firmware/initramfs file missing or empty: $f" >&2; exit 1; }
done
echo "firmware check OK: sqe ath10k qca regdb touch e2fsprogs rmtfs tqftpserv lp-vendor present"
HOSTCC="$(command -v cc || command -v gcc || true)"
[ -n "$HOSTCC" ] || { echo "ERROR no host cc/gcc for LP synthetic test" >&2; exit 1; }
"$HOSTCC" -O2 -Wall -Wextra -o "$SRC/oscaro-lp-vendor.host" "$REPO/initramfs/oscaro-lp-vendor.c" || {
  echo "ERROR oscaro-lp-vendor host compile failed" >&2; exit 1; }
python3 - "$SRC/super-synth.img" <<'PYEOF'
import struct, sys
img = bytearray(12288 + 65536 * 6 + 1048576)
def w32(off, v): struct.pack_into("<I", img, off, v)
def w64(off, v): struct.pack_into("<Q", img, off, v)
for goff in (4096, 8192):  # primary + backup geometry
    w32(goff, 0x616c4467); w32(goff + 40, 65536); w32(goff + 44, 3)
hdr = 12288  # primary metadata slot 0, exact AOSP offset
w32(hdr, 0x414c5030); w32(hdr + 8, 256)
# tables: partitions@0 (1x52), extents@52 (1x24), groups@76, blockdevs@76 (1x64)
tables = bytearray(140)
tables[0:8] = b"vendor_b"
struct.pack_into("<III", tables, 40, 0, 1, 0)      # first, num, group
struct.pack_into("<QII", tables, 52, 2048, 0, 0)   # sectors, type, pad
struct.pack_into("<Q", tables, 52 + 12, 4096)      # target_data sector
struct.pack_into("<I", tables, 52 + 20, 0)         # target_source
struct.pack_into("<Q", tables, 76, 2048)           # first_logical_sector (must NOT be added to target_data, M5.44)
for doff, vals in ((80, (0, 1, 52)), (92, (52, 1, 24)),
                   (104, (76, 0, 0)), (116, (76, 1, 64))):
    struct.pack_into("<III", img, hdr + doff, *vals)
w32(hdr + 44, len(tables))
img[hdr + 256:hdr + 256 + len(tables)] = tables
open(sys.argv[1], "wb").write(img)
PYEOF
LP_OUT="$("$SRC/oscaro-lp-vendor.host" "$SRC/super-synth.img" 2>"$SRC/lp-synth.log")" || {
  echo "ERROR LP synthetic test failed (vendor extent not found):" >&2
  cat "$SRC/lp-synth.log" >&2; exit 1; }
[ "$LP_OUT" = "2097152 1048576" ] || {
  echo "ERROR LP synthetic extent wrong: got '$LP_OUT' want '2097152 1048576'" >&2
  cat "$SRC/lp-synth.log" >&2; exit 1; }
echo "LP synthetic test OK: vendor_b extent $LP_OUT (metadata@12288 exact)"
printf 'root::0:0:root:/root:/bin/sh\n' > "$ROOT/etc/passwd"
printf 'root:x:0:\n' > "$ROOT/etc/group"
(cd "$ROOT" && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 \
  > "$SRC/initramfs.cpio.gz")

log "Packaging boot images (header v3)"
VROOT="$SRC/vendor-ramdisk"; mkdir -p "$VROOT"  # reused, no clean
printf 'oscaro m1 vendor ramdisk placeholder\n' > "$VROOT/README"
(cd "$VROOT" && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 \
  > "$SRC/vendor-ramdisk.cpio.gz")

# M5.68: intermediates stay in src/ + kernel tree, never out/.
# Prune again, then copy only latest README + needed scripts.
prune_out
cp "$REPO/docs/README-TEST-M5.81.md" "$REPO/scripts/flash.sh" \
   "$REPO/scripts/pc-usb-internet.sh" "$OUT/"
chmod +x "$OUT/flash.sh" "$OUT/pc-usb-internet.sh" 2>/dev/null || true

# M5.43: loglevel=7, no ignore_loglevel/initcall_debug (printk flood).
# M5.46: GPU on by default; cmdline oscaro.gpu=1 makes init extract
# zap + rebind. OSCARO_GPU=0 omits it (DT disabled above, pixman).
CMDLINE="console=tty0 consoleblank=0 fbcon=map:0 clk_ignore_unused pd_ignore_unused console=ttyMSM0,115200n8 earlycon=qcom_geni,0x04c8c000 loglevel=7 printk.devkmsg=on panic=0 oops=panic rdinit=/init log_buf_len=1M"
[ "${OSCARO_GPU:-1}" = 0 ] || CMDLINE="$CMDLINE oscaro.gpu=1"
# Standard names only, overwritten each build (prune_out above
# already removed old versioned images/intermediates).
python3 "$REPO/scripts/mkbootimg_oscaro.py" boot \
  --kernel "$K/arch/arm64/boot/Image" --ramdisk "$SRC/initramfs.cpio.gz" \
  --cmdline "$CMDLINE" -o "$OUT/boot.img"
python3 "$REPO/scripts/mkbootimg_oscaro.py" vendor \
  --ramdisk "$SRC/vendor-ramdisk.cpio.gz" \
  --dtb "$K/arch/arm64/boot/dts/qcom/sm6375-oneplus-nord-ce2-lite.dtb" \
  --cmdline "" -o "$OUT/vendor_boot.img"
python3 "$REPO/scripts/mkbootimg_oscaro.py" verify \
  "$OUT/boot.img" "$OUT/vendor_boot.img"
dtc -I dtb -O dts -o /dev/null "$K/arch/arm64/boot/dts/qcom/sm6375-oneplus-nord-ce2-lite.dtb" \
  && echo "dtc round-trip OK"

python3 -c "import struct,sys; b=bytearray(4096); b[0:4]=b'AVB0'; struct.pack_into('>I',b,4,1); struct.pack_into('>I',b,0x78,3); b[0x80:0x80+13]=b'avbtool 1.3.0'; open(sys.argv[1],'wb').write(b)" "$OUT/vbmeta-disabled.img"
(cd "$OUT" && sha256sum boot.img vendor_boot.img vbmeta-disabled.img README-TEST-M5.81.md flash.sh pc-usb-internet.sh > sha256sums.txt && ls -lh && cat sha256sums.txt)
log "Done. out/ = boot/vendor_boot/vbmeta + README-TEST-M5.81 + flash/pc-usb scripts only"
