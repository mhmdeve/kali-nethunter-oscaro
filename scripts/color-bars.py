#!/usr/bin/env python3
"""oscaro RGB color-bars diagnostic (M5.15 magenta / green-missing).

Run ON THE PHONE as root (ssh/telnet), not on the PC:
    python3 color-bars.py            # stop phosh, draw bars, Enter restores
    python3 color-bars.py --dry-run  # print bands/packing only, touch nothing
    python3 color-bars.py --keep     # draw bars, do not restart phosh after

Draws 8 horizontal bands directly to /dev/fb0 (fbdev emulation, same
XR24 plane fbcon uses), packing pixels with the exact red/green/blue
bit offsets reported by FBIOGET_VSCREENINFO. Bands top -> bottom:

    RED  GREEN  BLUE  CYAN  MAGENTA  YELLOW  WHITE  BLACK

Photo the screen and read the transform off the bands:
  GREEN=black, WHITE=magenta, CYAN=blue, YELLOW=red -> green zeroed
      (CSC/YUV conversion or DSC component drop; NOT an R/B swap,
       green sits in the same byte in RGBA and BGRA)
  RED<->GREEN swapped bands                          -> R/G swap
  RED<->BLUE swapped bands, WHITE=white              -> R/B swap
  GREEN=magenta-ish / all bands tinted               -> YCgCo convert
      mismatch between DSC encoder and panel decoder
  All bands correct here but phosh magenta           -> compositor/
      plane format path only (fbcon plane is fine)
"""
import fcntl
import mmap
import os
import struct
import subprocess
import sys
import time

FBIOGET_VSCREENINFO = 0x4600
BANDS = [
    ("RED",     (255, 0, 0)),
    ("GREEN",   (0, 255, 0)),
    ("BLUE",    (0, 0, 255)),
    ("CYAN",    (0, 255, 255)),
    ("MAGENTA", (255, 0, 255)),
    ("YELLOW",  (255, 255, 0)),
    ("WHITE",   (255, 255, 255)),
    ("BLACK",   (0, 0, 0)),
]


def pack(rgb, offsets):
    r, g, b = rgb
    ro, go, bo = offsets
    return (r << ro) | (g << go) | (b << bo) | (0xFF << 24)


def fb_info(fd):
    buf = bytearray(256)
    fcntl.ioctl(fd, FBIOGET_VSCREENINFO, buf, True)
    v = struct.unpack_from("<20I", buf, 0)
    xres, yres, xvirt, yvirt = v[0], v[1], v[2], v[3]
    bpp = v[6]
    # red/green/blue/transp: (offset, length, msb_right) each
    offsets = (v[8], v[11], v[14])
    lengths = (v[9], v[12], v[15])
    stride = None
    try:
        with open("/sys/class/graphics/fb0/stride") as f:
            stride = int(f.read().strip())
    except (OSError, ValueError):
        stride = xvirt * (bpp // 8)
    return xres, yres, xvirt, yvirt, bpp, offsets, lengths, stride


def draw(fd):
    xres, yres, xvirt, yvirt, bpp, offsets, lengths, stride = fb_info(fd)
    print(f"fb0 {xres}x{yres} virt {xvirt}x{yvirt} bpp={bpp} stride={stride}")
    print(f"channel offsets R={offsets[0]} G={offsets[1]} B={offsets[2]} "
          f"lengths R={lengths[0]} G={lengths[1]} B={lengths[2]}")
    if bpp != 32:
        sys.exit(f"ERROR: expected 32bpp fb0, got {bpp}")
    size = stride * yvirt
    mm = mmap.mmap(fd, size, mmap.MAP_SHARED,
                   mmap.PROT_READ | mmap.PROT_WRITE)
    band_h = yres // len(BANDS)
    for i, (name, rgb) in enumerate(BANDS):
        px = struct.pack("<I", pack(rgb, offsets))
        row = px * xres
        y0 = i * band_h
        y1 = yres if i == len(BANDS) - 1 else y0 + band_h
        for y in range(y0, y1):
            mm[y * stride:y * stride + len(row)] = row
        print(f"band {i} {name:8s} rgb={rgb} packed=0x{pack(rgb, offsets):08x}")
    mm.flush()
    return mm


def sh(*cmd):
    print("+", " ".join(cmd))
    subprocess.run(cmd, check=False)


def main():
    if "--dry-run" in sys.argv:
        for i, (name, rgb) in enumerate(BANDS):
            print(f"band {i} {name:8s} rgb={rgb} "
                  f"XR24 packed=0x{pack(rgb, (16, 8, 0)):08x}")
        print("dry-run: nothing drawn")
        return
    if os.geteuid() != 0:
        sys.exit("ERROR: run as root on the phone")
    keep = "--keep" in sys.argv
    print("Bands top->bottom:", " ".join(n for n, _ in BANDS))
    sh("systemctl", "stop", "phosh")
    time.sleep(2)
    sh("chvt", "2")
    try:
        with open("/sys/class/graphics/fbcon/cursor_blink", "w") as f:
            f.write("0")
    except OSError:
        pass
    fd = os.open("/dev/fb0", os.O_RDWR)
    mm = draw(fd)
    print("PHOTO THE SCREEN NOW. Bands: RED GREEN BLUE CYAN "
          "MAGENTA YELLOW WHITE BLACK")
    try:
        input("Press Enter here to restore phosh... ")
    except (EOFError, KeyboardInterrupt):
        pass
    mm.close()
    os.close(fd)
    if not keep:
        sh("chvt", "7")
        sh("systemctl", "start", "phosh")
        print("phosh restarted")


if __name__ == "__main__":
    main()
