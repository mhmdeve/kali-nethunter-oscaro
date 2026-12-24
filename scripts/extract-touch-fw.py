#!/usr/bin/env python3
"""Extract ILI7807S touch firmware from OnePlusOSS oscar-21707-tp.dtsi.

Identity (official whole): tp_judge_ic_match registers a touch
driver only if its name is a substring of
oplus_bsp_tp_custom.dsi_display0 ("...dsbj_ili7807s...:
tp_nt36672c_tm"): td4377 absent, ili7807s matches + overlay
ilitek@1 node, nt36672c has no oscar DT node. Blob is
firmware-data-0 inside ilitek@1 (AB258_DS_ILI001, 139520
bytes, 256-byte ILI header).
Usage: extract-touch-fw.py <oscar-21707-tp.dtsi> [outdir]
Writes <outdir>/ilitek/AB258_DS_ILI001.bin. Blob never committed.
"""
import hashlib
import pathlib
import re
import sys
import zlib

EXPECTED_SIZE = 139520
EXPECTED_CRC32 = 0x4151335b


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = pathlib.Path(sys.argv[1])
    outdir = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else \
        pathlib.Path(__file__).resolve().parent.parent / "src/firmware-cache"
    text = src.read_text(errors="ignore")
    node = text[text.index("ilitek@1"):]
    m = re.search(r"firmware-data-0\s*=\s*/bits/\s*8\s*<([^>]*)>", node)
    if not m:
        sys.exit("ERROR: ilitek firmware-data-0 not found")
    blob = bytes(int(x, 0) for x in m.group(1).split())
    if len(blob) != EXPECTED_SIZE:
        sys.exit(f"ERROR size {len(blob)} != {EXPECTED_SIZE}")
    crc = zlib.crc32(blob) & 0xffffffff
    if crc != EXPECTED_CRC32:
        sys.exit(f"ERROR crc32 {crc:08x} != {EXPECTED_CRC32:08x}")
    if blob[131] == 0:
        sys.exit("ERROR ILI header block count 0")
    dst = outdir / "ilitek/AB258_DS_ILI001.bin"
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_bytes(blob)
    print(f"ILI7807S AB258_DS_ILI001: {len(blob)} bytes crc32={crc:08x} "
          f"sha256={hashlib.sha256(blob).hexdigest()} -> {dst}")


if __name__ == "__main__":
    main()
