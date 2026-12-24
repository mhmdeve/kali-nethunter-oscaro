#!/usr/bin/env python3
"""Extract TD4377 touch firmware from OnePlusOSS oscar-21707-tp.dtsi.

Oscar overlay-common describes synaptics@0 td4377 + ilitek@1 only;
there is no novatek node for oscar (M5.22). Blob is firmware-data-0
inside synaptics@0 (AB258_DS_TD01 TouchComm container, 153759 bytes).
Usage: extract-touch-fw.py <oscar-21707-tp.dtsi> [outdir]
Writes <outdir>/synaptics/AB258_DS_TD01.bin. Blob never committed.
"""
import hashlib
import pathlib
import re
import struct
import sys
import zlib

EXPECTED_SIZE = 153759


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = pathlib.Path(sys.argv[1])
    outdir = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else \
        pathlib.Path(__file__).resolve().parent.parent / "src/firmware-cache"
    text = src.read_text(errors="ignore")
    node = text[text.index("synaptics@0"):]
    m = re.search(r"firmware-data-0\s*=\s*/bits/\s*8\s*<([^>]*)>", node)
    if not m:
        sys.exit("ERROR: synaptics firmware-data-0 not found")
    blob = bytes(int(x, 0) for x in m.group(1).split())
    if len(blob) != EXPECTED_SIZE:
        sys.exit(f"ERROR size {len(blob)} != {EXPECTED_SIZE}")
    if struct.unpack_from("<I", blob, 0)[0] != 0x4818472b:
        sys.exit("ERROR container magic")
    n = struct.unpack_from("<I", blob, 4)[0]
    found = []
    for i in range(n):
        off = struct.unpack_from("<I", blob, 8 + i * 4)[0]
        d = blob[off:off + 36]
        if len(d) < 36 or struct.unpack_from("<I", d, 0)[0] != 0x7c05e516:
            continue
        name = d[4:20].split(b"\0")[0].decode()
        length = struct.unpack_from("<I", d, 28)[0]
        crc = struct.unpack_from("<I", d, 32)[0]
        content = blob[off + 36:off + 36 + length]
        if zlib.crc32(content) & 0xffffffff != crc:
            sys.exit(f"ERROR crc {name}")
        found.append(f"{name}({length})")
    for need in ("ROMBOOT_APP_CODE", "APP_CONFIG", "DISPLAY"):
        if not any(f.startswith(need) for f in found):
            sys.exit(f"ERROR missing area {need}: {found}")
    dst = outdir / "synaptics/AB258_DS_TD01.bin"
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_bytes(blob)
    print(f"TD4377 AB258_DS_TD01: {len(blob)} bytes sha256="
          f"{hashlib.sha256(blob).hexdigest()} areas={found} -> {dst}")


if __name__ == "__main__":
    main()
