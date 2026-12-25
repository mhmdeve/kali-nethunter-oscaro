#!/bin/bash
# Build oscaro NetHunter kernel locally (incremental, no clean).
# Needs clang/LLVM + aarch64 toolchain from Lineage tree or distro.
set -euo pipefail
# Resolve script dir BEFORE cd: $0 may be relative to repo root
# (bash lineage-nethunter/scripts/build-kernel.sh), after cd "$KERNEL"
# that relative path no longer points at this repo.
HERE="$(cd "$(dirname "$0")/.." && pwd)"
KERNEL="${1:-$HOME/oscaro-lineage/kernel}"
case "$KERNEL" in /*) ;; *) KERNEL="$PWD/$KERNEL";; esac
cd "$KERNEL"
# OpenSSL 3 hosts without ENGINE (Hamza): 5.4 extract-cert.c links ENGINE_*
# for PKCS#11 only; PEM path is what module signing uses. Guard it out.
# Idempotent: marker check, exact-string replace, fail loud if upstream moved.
python3 - <<'PY'
import pathlib, sys
p = pathlib.Path("scripts/extract-cert.c")
s = p.read_text()
if "oscaro OPENSSL_NO_ENGINE" in s:
    print("extract-cert OpenSSL3 ENGINE guard already present")
else:
    a = "#ifndef OPENSSL_IS_BORINGSSL\nstatic void drain_openssl_errors(void)"
    b = "#ifdef OPENSSL_IS_BORINGSSL\n\t\tERR(1, \"BoringSSL does not support extracting from PKCS#11\");"
    if a not in s or b not in s:
        sys.exit("ERROR extract-cert.c shape changed, patch manually")
    s = s.replace(a, "/* oscaro OPENSSL_NO_ENGINE guard: ENGINE API gone on OpenSSL 3 hosts */\n"
                      "#if !defined(OPENSSL_IS_BORINGSSL) && !defined(OPENSSL_NO_ENGINE) && OPENSSL_VERSION_MAJOR < 3\n"
                      "static void drain_openssl_errors(void)", 1)
    s = s.replace(b, "#if defined(OPENSSL_IS_BORINGSSL) || defined(OPENSSL_NO_ENGINE) || OPENSSL_VERSION_MAJOR >= 3\n"
                     "\t\tERR(1, \"PKCS#11 ENGINE not available (OpenSSL 3 / BoringSSL)\");", 1)
    p.write_text(s)
    print("extract-cert OpenSSL3 ENGINE guard applied")
PY
export ARCH=arm64 SUBARCH=arm64
# Lineage builds this 5.4 kernel with clang/LLVM only. Exported CC=clang is
# NOT enough: kernel Makefile assigns CC itself and overrides the environment,
# so GCC silently built it and died on -Werror=format (cc1 in Hamza's log).
# Force LLVM on the make command line, and fetch Android's pinned clang
# prebuilt if the host has no clang/ld.lld.
TC_DIR="${OSCARO_TC_DIR:-$HOME/oscaro-lineage/toolchain/clang-r487747c}"
if command -v clang >/dev/null && command -v ld.lld >/dev/null; then
  echo "using host clang: $(clang --version | head -1)"
elif [ -x "$TC_DIR/bin/clang" ]; then
  export PATH="$TC_DIR/bin:$PATH"
  echo "using cached Android clang: $(clang --version | head -1)"
else
  echo "no host clang/ld.lld, fetching Android clang-r487747c prebuilt..."
  mkdir -p "$TC_DIR"
  curl -fL "https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/android14-release/clang-r487747c.tar.gz" \
    | tar -xz -C "$TC_DIR"
  export PATH="$TC_DIR/bin:$PATH"
  echo "fetched Android clang: $(clang --version | head -1)"
fi
unset CC LD AR NM OBJCOPY OBJDUMP STRIP
MAKE_LLVM=(LLVM=1 LLVM_IAS=1 CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm
           OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip
           CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}")
if [ "${OSCARO_STOCK:-0}" = 1 ]; then echo "OSCARO_STOCK=1: skipping NetHunter config/patches";
else bash "$HERE/scripts/apply-config.sh" "$KERNEL"; bash "$HERE/scripts/check-config.sh"; fi
make O=out "${MAKE_LLVM[@]}" vendor/holi-qgki_defconfig
make O=out "${MAKE_LLVM[@]}" -j"$(nproc)" Image.gz dtbs modules
echo "in-tree modules built:"; find out -name '*.ko' | sort
ls -lh out/arch/arm64/boot/Image.gz
echo "OK NetHunter kernel built (L2). Next: repack-boot.sh + flash-boot.sh, do not flash vendor_boot."
