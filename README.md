# Kali NetHunter Pro for OnePlus Nord CE 2 Lite (oscaro)

Full-Linux Kali NetHunter Pro port for the OnePlus Nord CE 2 Lite 5G
(codename **oscaro**, models CPH2381 / CPH2409, Qualcomm SM6375 /
Snapdragon 695). This is bare-metal Kali Linux on a **mainline kernel**
replacing Android — not NetHunter inside Android.

Maintainer: Muhammad Hamza Mushtaq ([@mhmdeve](https://github.com/mhmdeve))

## Status

Work in progress. Milestones:

- **M1 (built, device test pending):** mainline 7.2 kernel + oscaro board
  DTS + minimal initramfs with USB gadget console, packaged as header-v3
  boot/vendor_boot images (0 build warnings, checksums verified locally).
  Tested on the inactive A/B slot so Android stays untouched on the other
  slot. Boot on real hardware is not yet proven.
- **M2:** display, touch, GPU acceleration.
- **M3:** Wi-Fi/Bluetooth, battery, safe charging.
- **M4:** Kali rootfs, Phosh, NetHunter tools, injection testing.
- **M5:** audio and modem last. Camera/fingerprint may never work.

Nothing here is device-proven until a test result says so. See
`docs/PORTING.md` for the hardware inventory and blockers, and
`docs/README-TEST.md` for the slot-safe test procedure and rollback.

## Contents

- `dts/` — oscaro board device tree for mainline SM6375
- `config/` — kernel config fragment for the M1 build
- `initramfs/` — M1 init (USB gadget network + serial console)
- `scripts/` — `setup-and-build.sh` (tools + full native build),
  initramfs and boot-image packaging
- `docs/` — porting notes and test guide

The full mainline kernel tree is not vendored here; this repo tracks the
oscaro-specific DTS, config, packaging and notes on top of upstream
Linux and the same-SoC rhodep NetHunter Pro reference work.

## Build it yourself (native Linux)

```bash
git clone https://github.com/mhmdeve/kali-nethunter-oscaro.git
cd kali-nethunter-oscaro
bash scripts/setup-and-build.sh
```

That installs the build tools (apt/dnf/pacman), downloads Linux 7.2,
applies the oscaro DTS + config fragment, builds the kernel, a static
arm64 busybox initramfs, and packages verified header-v3
`boot`/`vendor_boot` images into `out/` with sha256sums.
Options: `--skip-setup`, `--setup-only`, `--jobs N`, `--clean`.

## Warning

Flashing custom boot images can brick your phone. Keep a full backup and
the stock firmware package for your exact build. Test on the inactive
slot only; never erase `persist`, `modemst*`, `fsg` or `fsc`.

## License

Kernel DTS/config work is GPL-2.0, matching the Linux kernel.
