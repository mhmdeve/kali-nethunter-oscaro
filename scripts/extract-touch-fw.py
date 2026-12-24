#!/usr/bin/env python3
"""Strip the oplus FwUp container from the NT36672C touch firmware.

Stock odm/firmware/tp/21708/FW_NF_NT36672C_TIANMA.img is wrapped:
  0x00  "FwUp" magic
  0x0c  inner firmware size (le32)
  0x14  source path string "tp/20121/FW_NF_NT36672C_TIANMA.img"
  0x50  inner Novatek bin (ILM/DLM header, NVT end flag, bin checksum)
  tail  0x80 signature bytes
Downstream request_firmware_select() strips header+tail before the
touch driver sees the blob; this script does the same at build time.

The blob is proprietary: extracted locally, verified, never committed.

Usage:
  python3 scripts/extract-touch-fw.py <FW_NF_NT36672C_TIANMA.img> [outdir]

Writes <outdir>/novatek/FW_NF_NT36672C_TIANMA.bin.
Default outdir: src/firmware-cache (gitignored via src/).
"""
import hashlib
import pathlib
import struct
import sys

EXPECTED_OUTER = (139472,
                  "e1f3eb9b69acaf22f84e5dd4ee5376b3945bc63a676f76022bb287b4107598b6")
EXPECTED_INNER = (139264,
                  "e44e4ea6d7d1dd23b10ee26a31b50a39cf111f618a75ea5b2335f6e2ca489ada")
FWUP_HEADER = 0x50


def bin_checksum(data):
    length = len(data) - 5
    return (~(sum(data[:length + 1]) + length) + 1) & 0xFFFFFFFF


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = pathlib.Path(sys.argv[1])
    outdir = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else \
        pathlib.Path(__file__).resolve().parent.parent / "src/firmware-cache"
    blob = src.read_bytes()
    size, sha = EXPECTED_OUTER
    if len(blob) != size or hashlib.sha256(blob).hexdigest() != sha:
        sys.exit(f"ERROR outer: size={len(blob)} sha256="
                 f"{hashlib.sha256(blob).hexdigest()} != {size}/{sha}")
    if blob[:4] != b"FwUp":
        sys.exit("ERROR: missing FwUp magic")
    inner_size = struct.unpack_from("<I", blob, 0x0C)[0]
    inner = blob[FWUP_HEADER:FWUP_HEADER + inner_size]
    size, sha = EXPECTED_INNER
    if len(inner) != size or hashlib.sha256(inner).hexdigest() != sha:
        sys.exit(f"ERROR inner: size={len(inner)} sha256="
                 f"{hashlib.sha256(inner).hexdigest()} != {size}/{sha}")
    if bin_checksum(inner) != struct.unpack_from("<I", inner,
                                                  len(inner) - 4)[0]:
        sys.exit("ERROR inner: Novatek bin checksum mismatch")
    need = None
    for i in range(len(inner) // 4096, 0, -1):
        if inner[i * 4096 - 3:i * 4096] in (b"NVT", b"MOD"):
            need = i * 4096
            break
    if not need or inner[need - 4096] + inner[need - 4095] != 0xFF:
        sys.exit("ERROR inner: NVT end flag / fw ver check failed")
    dst = outdir / "novatek/FW_NF_NT36672C_TIANMA.bin"
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_bytes(inner)
    print(f"NT36672C TIANMA: {len(inner)} bytes -> {dst}")


if __name__ == "__main__":
    main()
