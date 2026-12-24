#!/usr/bin/env python3
"""Extract touch firmware-data-0 blobs from OnePlusOSS oscar-21707-tp.dtsi.

The blobs are proprietary: this script extracts them locally and
verifies size/CRC32/SHA-256 against the traced values. Never commit
the extracted .bin files to git (src/ and *.bin outputs stay local).

Usage:
  python3 scripts/extract-touch-fw.py <oscar-21707-tp.dtsi> [outdir]

Writes <outdir>/ilitek/AB258_DS_ILI001.bin and
<outdir>/synaptics/td4377.bin (alternate fitted IC). Default outdir:
src/firmware-cache (gitignored via src/).
"""
import hashlib
import pathlib
import re
import sys
import zlib

# Traced 2026-12-24 from oscar-21707-tp.dtsi firmware-data-0:
#   ilitek@1    139520 bytes, crc32 4151335b
#   synaptics@0 153759 bytes, crc32 3d38a026
EXPECTED = {
    "ilitek@1": ("ilitek/AB258_DS_ILI001.bin", 139520, 0x4151335B,
                 "1c0f9a4ce050bfd016f3998d442917bef42510d0c6143f09b69517be367d6a4b"),
    "synaptics@0": ("synaptics/td4377.bin", 153759, 0x3D38A026,
                    "ea288965a4e75d6c10415e37b11e6d9ebf3094f0a0929e191c03399de2c6551b"),
}


def extract(text, node):
    i = text.index(node)
    j = text.index("firmware-data-0", i)
    k = text.index(">;", j)
    return bytes(int(x, 16) for x in re.findall(r"0x[0-9A-Fa-f]{2}", text[j:k]))


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = pathlib.Path(sys.argv[1])
    outdir = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else \
        pathlib.Path(__file__).resolve().parent.parent / "src/firmware-cache"
    text = src.read_text()
    for node, (rel, size, crc, sha) in EXPECTED.items():
        blob = extract(text, node)
        got_crc = zlib.crc32(blob) & 0xFFFFFFFF
        got_sha = hashlib.sha256(blob).hexdigest()
        if len(blob) != size or got_crc != crc or got_sha != sha:
            sys.exit(f"ERROR {node}: size={len(blob)} crc32={got_crc:08x} "
                     f"sha256={got_sha} != expected {size}/{crc:08x}/{sha}")
        dst = outdir / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(blob)
        print(f"{node}: {len(blob)} bytes crc32={got_crc:08x} -> {dst}")


if __name__ == "__main__":
    main()
