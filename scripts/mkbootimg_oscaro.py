#!/usr/bin/env python3
"""Pack/verify Android boot header v3 + vendor_boot v3 images for oscaro M1.
Format per AOSP system/tools/mkbootimg bootimg.h (header v3 / vendor v3).
"""
import argparse, struct, sys

PAGE = 4096

def pad(data, page=PAGE):
    rem = len(data) % page
    return data if rem == 0 else data + b"\x00" * (page - rem)

def os_version(a=14, b=0, c=0, year=2026, month=12):
    return (a << 25) | (b << 18) | (c << 11) | ((year - 2000) << 4) | month

def pack_boot(kernel, ramdisk, cmdline, out):
    header_size = 1580
    hdr = struct.pack(
        "<8sIIII16sI1536s",
        b"ANDROID!", len(kernel), len(ramdisk), os_version(),
        header_size, b"\x00" * 16, 3,
        cmdline.encode()[:1535].ljust(1536, b"\x00"),
    )
    assert len(hdr) == header_size, len(hdr)
    img = pad(hdr) + pad(kernel) + pad(ramdisk)
    open(out, "wb").write(img)
    return len(img)

def pack_vendor_boot(ramdisk, dtb, cmdline, out):
    header_size = 2112
    hdr = struct.pack(
        "<8sIIIII2048sI16sIIQ",
        b"VNDRBOOT", 3, PAGE,
        0x00008000,          # kernel_addr (unused v3, conventional)
        0x01000000,          # ramdisk_addr
        len(ramdisk),
        cmdline.encode()[:2047].ljust(2048, b"\x00"),
        0x00000100,          # tags_addr
        b"oscaro-m1".ljust(16, b"\x00"),
        header_size, len(dtb),
        0x01F00000,          # dtb_addr
    )
    assert len(hdr) == header_size, len(hdr)
    img = pad(hdr) + pad(ramdisk) + pad(dtb)
    open(out, "wb").write(img)
    return len(img)

def verify_boot(path):
    d = open(path, "rb").read()
    magic, ksz, rsz, osv, hsz = struct.unpack_from("<8sIIII", d, 0)
    hver = struct.unpack_from("<I", d, 40)[0]
    cmd = d[44:44+1536].split(b"\x00")[0].decode(errors="replace")
    koff = PAGE
    roff = koff + ((ksz + PAGE - 1) // PAGE) * PAGE
    print(f"{path}: magic={magic} header_version={hver} header_size={hsz} "
          f"kernel_size={ksz}@{koff} ramdisk_size={rsz}@{roff} "
          f"file_size={len(d)} cmdline={cmd!r}")
    assert magic == b"ANDROID!" and hver == 3 and hsz == 1580
    assert roff + rsz <= len(d)
    return ksz, rsz

def verify_vendor(path):
    d = open(path, "rb").read()
    magic, hver, page, kaddr, raddr, rsz = struct.unpack_from("<8sIIIII", d, 0)
    cmd = d[28:28+2048].split(b"\x00")[0].decode(errors="replace")
    tags, = struct.unpack_from("<I", d, 2076)
    name = d[2080:2096].split(b"\x00")[0]
    hsz, dsz, daddr = struct.unpack_from("<IIQ", d, 2096)
    roff = page
    doff = roff + ((rsz + page - 1) // page) * page
    print(f"{path}: magic={magic} header_version={hver} page_size={page} "
          f"header_size={hsz} vendor_ramdisk_size={rsz}@{roff} "
          f"dtb_size={dsz}@{doff} dtb_addr=0x{daddr:x} name={name} "
          f"file_size={len(d)} cmdline={cmd!r}")
    assert magic == b"VNDRBOOT" and hver == 3 and page == PAGE and hsz == 2112
    assert doff + dsz <= len(d)
    # DTB magic check at dtb offset
    dtb_magic = d[doff:doff+4].hex()
    print(f"  dtb magic at offset: {dtb_magic} (expect d00dfeed)")
    assert dtb_magic == "d00dfeed"
    return rsz, dsz

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("boot"); p.add_argument("--kernel"); p.add_argument("--ramdisk")
    p.add_argument("--cmdline", default=""); p.add_argument("-o", "--out")
    p = sub.add_parser("vendor"); p.add_argument("--ramdisk"); p.add_argument("--dtb")
    p.add_argument("--cmdline", default=""); p.add_argument("-o", "--out")
    p = sub.add_parser("verify"); p.add_argument("files", nargs="+")
    a = ap.parse_args()
    if a.cmd == "boot":
        n = pack_boot(open(a.kernel, "rb").read(), open(a.ramdisk, "rb").read(), a.cmdline, a.out)
        print(f"wrote {a.out} {n} bytes"); verify_boot(a.out)
    elif a.cmd == "vendor":
        n = pack_vendor_boot(open(a.ramdisk, "rb").read(), open(a.dtb, "rb").read(), a.cmdline, a.out)
        print(f"wrote {a.out} {n} bytes"); verify_vendor(a.out)
    else:
        for f in a.files:
            d = open(f, "rb").read(8)
            (verify_boot if d == b"ANDROID!" else verify_vendor)(f)
    print("OK")
