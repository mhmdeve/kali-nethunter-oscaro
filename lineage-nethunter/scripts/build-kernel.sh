#!/bin/bash
# Build oscaro NetHunter kernel locally (incremental, no clean).
# Needs clang/LLVM + aarch64 toolchain from Lineage tree or distro.
set -euo pipefail
KERNEL="${1:-$HOME/oscaro-lineage/kernel}"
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
export CC="${CC:-clang}" LD=ld.lld AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip
export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
make O=out vendor/holi-qgki_defconfig
make O=out -j"$(nproc)" Image.gz dtbs
ls -lh out/arch/arm64/boot/Image.gz
echo "OK kernel built. Next: repack into exact-build boot.img (L1), do not flash vendor_boot."
