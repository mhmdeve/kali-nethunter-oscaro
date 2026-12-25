# M5.68 out/ cleanup

Hamza: too many useless old files in `out/` (1.7G versioned
Image/initramfs/dtb/README pile-up). Setup now prunes old
`Image-*`, `initramfs-*.cpio.gz`, `*.dtb`, `*.dts`,
`oscaro-*.config/fragment`, `README-TEST*.md` and other
generated docs every build. Intermediates stay in `src/`.

`out/` keeps only: `boot.img`, `vendor_boot.img`,
`vbmeta-disabled.img`, this README, `flash.sh`,
`pc-usb-internet.sh`, `sha256sums.txt` (kept files only).
User files such as `userdata-*-full.img` are not touched.

Clean current pile-up now (PC, before/after flash prompt —
boot/vendor_boot are kept):

```bash
rm -f out/Image-* out/initramfs-*.cpio.gz out/*.dtb out/*.dts \
  out/oscaro-*.config out/oscaro-*.fragment out/README-TEST*.md \
  out/COLOR-BARS.md out/ROOTFS-CHANGES.md out/PORTING.md \
  out/color-bars.py
ls -lh out/
```

Next build does it automatically:

```bash
git pull
bash scripts/build-and-flash.sh
ls -lh out/
```

Expect build log `M5.68 out cleanup ... OK` and `out/` with
only the kept files above. No kernel/device change.
