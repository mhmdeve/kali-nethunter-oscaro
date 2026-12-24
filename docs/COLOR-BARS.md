# Color bars diagnostic — magenta lockscreen (M5.16 still pink + flicker boxes)

M5.17: PPS (vendor 0x17 + standard 0x0a + selector 1) moved after
display-on, LP — still pink on device. M5.18: invented DSC
MULTIPLEX soft-slice bit dropped (patch + in-place revert for
incremental trees). If still pink/flicker, run bars below.

## First suspect: stale image flashed (fixed in flash.sh)

`scripts/flash.sh` hardcoded `boot-oscaro-m5.14-*.img`. With the
reused `out/` dir (incremental builds, no clean), an M5.15 build
followed by flash re-flashed the **stale M5.14** boot/vendor_boot —
identical pink, touch and power behaviour. flash.sh now picks the
standard names only: build writes `out/boot.img` +
`out/vendor_boot.img`, overwritten every build, old versioned
images deleted — exactly one version in out/.

Retest M5.15 properly first (incremental rebuild, no clean):

```bash
git pull
bash scripts/build-and-flash.sh   # writes out/boot.img + out/vendor_boot.img, flashes them
```

## If still magenta: RGB bars (exact transform)

On the phone as root (ssh/telnet). After a rebuild+flash the tool is
installed by init; on the current image copy it over first:

```bash
scp scripts/color-bars.py root@172.16.42.1:/tmp/   # from PC, USB link
python3 /tmp/color-bars.py                        # on phone
# or, after rebuild:  oscaro-color-bars
```

It stops phosh, draws 8 bands to /dev/fb0 (fbcon plane, XR24, exact
channel offsets from FBIOGET_VSCREENINFO), waits for Enter, restarts
phosh. Bands top -> bottom:

RED, GREEN, BLUE, CYAN, MAGENTA, YELLOW, WHITE, BLACK

Photo the screen. Reading the transform:

| Photo result | Meaning |
|---|---|
| GREEN black, WHITE magenta, CYAN blue, YELLOW red | Green zeroed: CSC/YUV conversion or DSC component drop. Not an R/B swap (green byte is identical in RGBA/BGRA). |
| RED/GREEN bands swapped | R/G channel swap |
| RED/BLUE bands swapped, WHITE white | R/B swap (rgb_swap / plane format) |
| GREEN tinted magenta, all bands off-hue | YCgCo convert_rgb mismatch encoder vs panel decoder |
| All bands correct, phosh still magenta | Compositor/plane-format path only; fbcon+DSC+panel are fine |

## Trace so far (exact, OnePlusOSS panel dtsi)

- Panel `dsi-panel-oplus21707-dsbj-ili7807s-...dtsi`: bpp24,
  `rgb_swap_rgb` (no swap), DSC 540x12, slice-per-pkt 2, 8bpc/8bpp,
  block prediction. Vendor PPS page 0x17 reg 0x20, PPS[4]=0x30
  (convert_rgb + block_pred) — sent since M5.15.
- Mainline msm: `dsi_populate_dsc_params()` forces convert_rgb=1 and
  recomputes RC params before panel prepare packs PPS, so encoder
  and decoder PPS agree. DPU DSC 1.1 block (sm6375 catalog, core
  6.9) programs convert_rgb bit in DSC_ENC.
- Plane XR24; an R/B swap cannot remove green, and white text on
  magenta means R+B pass, G does not — if bars confirm green-zeroed
  on fb0 too, next step is DPU SSPP CSC / DSPP PCC register dump
  vs downstream, not more PPS changes.
- "fbcon green cursor" was an assumption, never a measured band —
  this diagnostic replaces it with evidence.

Unproven until Hamza runs it: whether M5.15 ever actually flashed,
and the bars photo.
