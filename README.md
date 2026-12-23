# Kali NetHunter Pro for OnePlus Nord CE 2 Lite (oscaro)

Full-Linux Kali NetHunter Pro port for the OnePlus Nord CE 2 Lite 5G
(codename **oscaro**, models CPH2381 / CPH2409, Qualcomm SM6375 /
Snapdragon 695). This is bare-metal Kali Linux on a **mainline kernel**
replacing Android — not NetHunter inside Android.

Maintainer: Muhammad Hamza Mushtaq ([@mhmdeve](https://github.com/mhmdeve))

## Status

- **M5.10 (built 2026-12-23, test pending):** phoc direct,
  no gnome-session (boot only, no Kali tar). M5.9 device:
  full-width pink flash, phosh wrapper exits SUCCESS 5.5s,
  renderD128 present. Root cause: gnome-session missing in
  rootfs, phosh-session -E fails, phoc exits clean. GPU
  verified disabled in shipped DTB; renderD128 is msm DRM
  render node from DPU-only device. Fix: dbus-run-session
  phoc -E /usr/libexec/phosh foreground, WLR_DRM_DEVICES=
  card1 only, exit rc logged, Restart=always. Rollback M5.9.
  See `docs/README-TEST-M5.10.md`.
- **M5.9 (built 2026-12-23, test pending):** DSC soft-slice +
  phosh override verify (boot only, no Kali tar). M5.8 device:
  GPU off no reboot, squeezed narrow, plane 1080x2412 XR24
  atomic ok, pclk 184.5M byte 138M PLL 1.107G (DSC-adjusted
  correct), phoc exits, no phosh log. Fix: downstream exact DSC
  slice 540x12 count 2 chunk 540 slice-per-pkt 2 (was 1080x1),
  DPU MULTIPLEX when slice_count > num_dsc (soft slices, 1 DSC
  block), init override-verify cat + graphical.target.wants
  symlink + log marker. Rollback M5.8.
  See `docs/README-TEST-M5.9.md`.
- **M5.8 (built 2026-12-23, test pending):** Phosh-reboot
  bisect (boot only, no Kali tar, userdata untouched).
  M5.7 device: fix-gui then phosh start reboots, battery
  16-20%, no panic log, zap missing / gpu hw init fail,
  fbcon full-width OK, Kali graphical target. M5.8: gpu+gmu
  DTS disabled (no renderD128/zap probe; phoc pixman
  KMS-only), init alive-loop killed before systemd (was
  writing tty0 every 5s fighting phoc VT),
  RuntimeWatchdogSec=0, phosh debug wrapper logging
  `/var/log/oscaro-phosh.log`, WLR_DRM_NO_MODIFIERS,
  PHOC_DEBUG, drm.debug=0x1e. No fix-gui run needed.
  See `docs/README-TEST-M5.8.md`.
- **M5.7 (built 2026-12-23, device-tested):** ext4 userdata
  corruption prevention. Cause: no-journal image (fastboot sparse
  don't-care) + noload mount + unclean resets tore metadata.
  Init now e2fsck + creates journal on-device + ordered/barrier
  mount; builder enforces root/fakeroot ownership. M5.6 device:
  full-width display, Kali graphical target, ext4 corruption.
  See `docs/README-TEST-M5.7.md`.
- **M5.5 (built 2026-12-23, test pending):** M5.4 display visible on
  real panel but squeezed into narrow left strip. Root cause:
  OnePlusOSS panel `qcom,mdss-dsc-slice-per-pkt=<2>` vs mainline msm
  DSI hard-coded slice_per_pkt=1. M5.5 implements slice_per_pkt
  (1080-byte packet, 1 pkt/line). See `docs/README-TEST-M5.5.md`.

Work in progress. Milestones:

- **M1 (BOOTED, device-proven 2026-12-23):** mainline 7.2 kernel +
  oscaro board DTS + minimal initramfs with USB gadget console,
  packaged as header-v3 boot/vendor_boot images, tested on the
  inactive A/B slot so Android stays untouched on the other slot.
  - M1.1: ABL accepts images after adding DTB selection IDs
    (`qcom,msm-id` 507, `qcom,board-id` 0x1000B); bootlooped.
  - M1.3 tested on device: USB gadget never enumerated; pstore after
    rollback contained only `devinfo-ramoops-0` (bootloader), no kernel
    console/dmesg/pmsg — kernel dies very early or never starts.
  - M1.4 **BOOTED on device**: forensic diff against stock
    14.0.0.3000 DTB fixed PMK8350 SID (0 → 6, stock/pdx225), added the
    missing watchdog node (`qcom,wdt@f410000`; upstream sm6375.dtsi has
    none, so the bootloader watchdog was never petted), stock-exact
    ramoops split incl. devinfo-size, cmdline in both boot images +
    chosen/bootargs, earlycon UART corrected to 0x04c8c000,
    reserved-memory aligned to stock, and triple logging (simplefb
    screen console, pstore/ramoops, USB gadget). Proven variant:
    `dtbo_a` **erased** + vbmeta-disabled on `vbmeta_a` (the neutral
    dtbo image made ABL go straight to fastboot — never flash it).
    Result: BusyBox shell over USB gadget, ping/telnet 172.16.42.1
    working, simplefb console with 8 Tux logos visible, then console
    blanked (backlight stayed on). dmesg captured (2729 lines).
    See `docs/README-TEST-M1.4.md`.
- **M2 (flashed, device results 2026-12-23):** UFS+PHY, SD, BQ27541
  battery gauge, GPU/GMU nodes, dispcc, touch/charger nodes,
  `consoleblank=0`. Results: SD card works (`mmcblk0` 7.38 GiB),
  battery gauge works (`bq27541-0`, read 12% / 3.75 V — Linux does
  not control charging yet), GPU probe returned 0, simpledrm fb0
  registered; UFS controller enable failed (-EIO, PHY fallback
  config + missing supply warnings); screen white → black with LCD
  on (console not persistent). M2.1 (white-screen bisect: GPU/GMU/dispcc
  nodes disabled + DRM_MSM off, restore M1.4 simplefb +
  consoleblank=0; UFS PHY sc7280 qmp-v4 cfg matching stock yupik
  v4, exact stock vcc/vccq2 voltage+current, opp table)
  **device-tested 2026-12-23: UFS PROVEN** — Samsung
  KM2L9001CM-B518 125 GB, all LUNs/partitions `sda`–`sdf` visible,
  SD `mmcblk0` and `bq27541-0` kept; screen boot logs/Tux visible
  then text goes away (dark, backlight on, tty0 echo invisible,
  `consoleblank=0` confirmed) = scanout/clock gating after splash.
  See `docs/README-TEST-M2.1.md`.
- **M3 (flashed, device results 2026-12-23):** ath10k_snoc driver
  loaded but **no wlan0** (only lo/usb0 — WLFW QMI service from modem
  firmware never came up: modem remoteproc node disabled +
  `CONFIG_QCOM_Q6V5_MSS=m`, initramfs has no modules), Bluetooth
  stack up but **no HCI device**, regulatory.db missing, backlight
  dir empty, battery 9%, screen text then black.
  M3.1 (flashed, device results 2026-12-23): modem remoteproc node
  okay + `CONFIG_QCOM_Q6V5_MSS=y`, BT enable gpio69
  (`bt-sw-ctrl-gpio`, from downstream) + vddch1, Wi-Fi/BT firmware
  embedded in initramfs (linux-firmware/wireless-regdb,
  redistributable — **not in this repo**; stock modem.mbn copied
  read-only from the phone's own modem partition at boot, never
  committed), dispcc enabled alone as display test. Results:
  **white screen, no boot logs, then black** — deferred probe
  `85200000.framebuffer` supplier `5f00000.clock-controller`
  (dispcc) not ready, so simplefb never bound; modem remoteproc0
  powered up but `modem.mbn` load failed **-2** (init scan missed,
  errors suppressed); **input proven**: `pm8941_pwrkey`, resin,
  `gpio-keys` (event0–2). See `docs/README-TEST-M3.1.md`.
  M3.2 (flashed, device results 2026-12-23): simplefb clocks
  reverted to exact M3 set (logs visible), dispcc node disabled
  again (downstream `blair.dtsi:1230-1242` shows our node had
  wrong clock parents + no vdd supply; staged until DSI PHY
  clocks + vdd adaptation); verbose modem scan found the stock
  modem firmware is split `modem.mdt` + `modem.bXX` on the vfat
  firmware partition (`image/`, 287 files incl. `wlanmdsp.mbn`),
  not `modem.mbn`. **MODEM UP, device-proven**: manual copy to
  `/lib/firmware/qcom/sm6375/oscaro/`, firmware path set to
  `qcom/sm6375/oscaro/modem.mdt`, remoteproc start →
  `remote processor modem is now up`, state `running`,
  glink/IPCRTR probed. Still **no wlan0** after 10 s (only
  lo/usb0), no hci0: `PDM: no support for the platform,
  userspace daemon might be required`, pd-mapper probe 19 —
  mainline `qcom_pd_mapper` had no `qcom,sm6375` entry, so the
  WLAN protection domain / WLFW QMI service never came up.
  See `docs/README-TEST-M3.2.md`.
  M3.3 (flashed, **wlan0 PROVEN 2026-12-23**): downstream-traced fix, no
  trial-and-error daemons — OnePlusOSS exact branch
  (`oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g`): pil_modem
  `qcom,firmware-name="modem"` pas-id 4 (`blair.dtsi:2952-2975`),
  peripheral-loader loads `<name>.mdt` + split `.bXX`, so DTS
  firmware-name is now `modem.mdt`; icnss supplies
  L2E/L16A/L2A/L21A/L23A+S5A (`blair.dtsi:3766-3805`, ours
  matched), WLAN PD started by modem root PD via servreg —
  Android provider is pd-mapper, mainline equivalent is
  in-kernel `qcom_pd_mapper`, patched with an sm6375 entry
  reusing sm6350 domains incl. `msm/modem/wlan_pd`
  (`patches/0001-qcom-pd-mapper-sm6375.patch`, text patch in
  repo); modem EFS via `qcom,rmtfs_sharedmem` client-id 1
  (`blair.dtsi:2444-2450`) served by linux-msm `rmtfs`
  (read-only EFS first test, no modemst writes) + `tqftpserv`
  (mainline equivalent of Android `tftp_server`), both static
  aarch64 in initramfs `/usr/sbin` (binaries **not in repo**).
  Init order follows Android: copy `modem.*` + `wlanmdsp.mbn`
  from the phone's own modem vfat (found by `image/modem.mdt`,
  read-only, never committed), by-partlabel symlinks,
  tqftpserv + rmtfs, rmtfs starts modem. **Device result:**
  modem auto-found on `modem_a`, copied + started automatically
  (`remote processor modem is now up`, state `running`);
  **ath10k WCN3990 up** (`ath10k_snoc c800000.wifi`, qmi
  chip_id 0x150, firmware WLAN.HL.3.3.2, api 5) and **`wlan0`
  present** in `/sys/class/net` + `ip link` (lo/usb0/wlan0).
  Known issues: invalid MAC → random MAC chosen, EEPROM
  regdomain 0x406c / country alpha2 `00` (fix from original
  kernel cal/board data, no experimenting); Bluetooth still
  **no hci0** (`/sys/class/bluetooth` empty); display logs
  visible, fb0 1080x2412, backlight dir empty; battery read
  **4%** during test (charge first). Unproven: Wi-Fi scan/
  connect, monitor/injection, BT hci0, display persistence,
  charging. See `docs/README-TEST-M3.3.md`.
  M3.4 (flashed, **Wi-Fi scan PROVEN 2026-12-23**): downstream-traced from OnePlusOSS
  exact branch, no experimenting — `iw` 6.9 + libnl static in
  initramfs, init auto `wlan0` up + `iw` scan dump (M3.3 scan
  was empty only because iwlist applet was absent); ath10k DMS
  MAC client (`patches/0002-ath10k-dms-mac.patch`, downstream
  icnss2 DMS QMI modem-NV MAC, non-fatal, MAC never
  logged/committed) + `bdwlan.*` copied read-only from the
  phone's modem partition at boot (count only, never
  committed); Bluetooth `qcom,wcn3990-pmu` pwrseq
  `swctrl-gpios=69` (gpio69 is downstream bt-sw-ctrl input, not
  enable — M3.1-M3.3 drove it wrong), exact supplies, no
  enable-gpios. **Device result:** `iw dev wlan0 scan` returned
  5 networks with signal levels (SSIDs not recorded here);
  Bluetooth still **no hci0** (`/sys/class/bluetooth` empty);
  DMS MAC unavailable (ret=17) so invalid MAC -> random MAC
  remains. Unproven: BT hci0, connect, monitor/injection,
  charging, display persistence. No stock blobs/cal/MAC/SSIDs
  in repo. See `docs/README-TEST-M3.4.md`.
- **M3 (as built):** display persistence attempt
  (`clk_ignore_unused pd_ignore_unused fbcon=map:0`, init unblanks
  fb0, max backlight, runtime-PM autosuspend off, redraws banner
  to tty0 every 15 s; GPU/GMU/dispcc stay off), Wi-Fi WCN3990
  `ath10k_snoc` + Bluetooth `hci_qca` nodes/drivers built-in
  (**firmware not included** — see `docs/FIRMWARE-M3.md`; without
  it probe fails firmware-load and boot continues, expected),
  Kali rootfs on SD first (userdata untouched; init switch_roots
  to `mmcblk0p1` only with ext4 + marker + `/sbin/init`;
  `scripts/write-kali-sd-rootfs.sh` writes the card on a PC).
  Charging control still none — charge in Android.
  See `docs/README-TEST-M3.md`.
- **M4 (flashed, device result 2026-12-23):** Kali NetHunter
  minimal arm64 rootfs on SD (userdata untouched, SD erase
  authorized; `scripts/write-kali-sd-rootfs.sh`,
  removable-device check), systemd + ssh over USB gadget +
  iw/aircrack, init USB+modem first then switch_root to SD.
  Display keepalive traced from OnePlusOSS: panel ULPS/DCS
  backlight (no WLED), `mdss_dsi0 refgen-supply=<&refgen>` —
  mainline has no mdss/dsi consumer, so refgen was disabled
  ~45 s and scanout died black; M4 sets
  `&refgen regulator-always-on` + rootfs display service.
  No Phosh yet (no DPU/panel/touch driver; fbcon Kali
  banner+login is the M4 milestone). **Device result:
  KERNEL PANIC `Attempted to kill init!
  exitcode=0x00000007`** after SD switch_root — systemd died
  as PID 1 (SIGBUS/exit 7) with no validation or fallback;
  card `/`, `/etc`, `/usr` 2770 modes were fixed to 755 and
  the same panic repeated. See `docs/README-TEST-M4.md`.
  M4.1 (built, test pending): supervised fallback so rootfs
  init death can never panic again — validate rootfs before
  switch (marker, systemd+linker executable, chmod 755+g-s,
  fstab `/dev/mmcblk0p1`, full-read I/O check, chroot
  test-exec), telnet up before the rootfs attempt, systemd
  runs as PID 1 of a child PID namespace
  (`unshare -p -m -f`) while initramfs init stays PID 1;
  systemd exit/signal returns to init for error dump +
  telnet shell. Kernel Image/DTB unchanged from M4.
  **No Kali rootfs in the M4.1 zip** (already on the card),
  no card rewrite; optional `scripts/patch-card-m4.1.sh`.
  Unproven: systemd boot in PID namespace on device,
  display persistence, ssh, GUI.
  See `docs/README-TEST-M4.1.md`.
  **M4.1 device result (2026-12-23): fallback PROVEN** —
  no panic, telnet shell alive, display staying, alive
  lines printing, battery 1% (charge first). Rootfs
  validation caught the SD card: `Bus error` reading
  systemd + `chroot: can't execute '/bin/sh': Exec format
  error` — bad/corrupt card, not a kernel fault.
  M4.2 (built, test pending): Kali rootfs on internal
  UFS `userdata` instead of SD. **DATA LOSS APPROVED:**
  `fastboot flash userdata` erases all Android user data
  on both slots (userdata is shared, not A/B); Android
  _b system stays but returns factory-fresh and needs
  format-data (metadata/encryption mismatch) — see
  rollback in `docs/README-TEST-M4.2.md`.
  `scripts/make-userdata-rootfs-image.sh` builds the ext4
  image from the rootfs tar already on hand (fixes 2770
  modes, fstab userdata); **no Kali rootfs in the M4.2
  zip**. Init root device
  `/dev/disk/by-partlabel/userdata`, same M4.1 validation
  + supervised systemd + telnet fallback; super/persist/
  modem untouched. Unproven: systemd boot from userdata,
  display persistence, ssh under Kali.
  **M4.2 device result (2026-12-23): journal fail** —
  `EXT4-fs (sda15): JBD2: no valid journal superblock /
  Could not load journal inode`, fallback telnet, no
  panic, battery 9%. Image was valid locally; likely
  fastboot sparse don't-care chunks left old userdata
  bytes where the journal superblock should land.
  M4.3 (flashed, **KALI BOOTED 2026-12-23**): no-journal
  ext4 fix — builder makes 4G ext4, 4K blocks, `mke2fs -O
  ^has_journal`, fsck-gated; init mounts
  `rw,noatime,noload`. Add journal later in Kali with
  `resize2fs` + `tune2fs -j`. **No Kali rootfs in the
  M4.3 zip**; userdata already erased in M4.2. **Device
  result:** Kali NetHunter banner on screen, display
  staying, charging at 9%, `wlan0` present, Wi-Fi scan
  working inside Kali and **Wi-Fi connected** via
  `wpa_supplicant` (no NetworkManager/`nmcli` in the
  minimal rootfs; SSID/password not recorded here).
  See `docs/README-TEST-M4.3.md`. Unproven: GUI/touch,
  BT hci0, monitor/injection, audio, modem data.
- **M5.4 (built, test pending):** M5.3 device: card1-DSI-1,
  DSI PLL lock status=0, Lucid latch failed, panel DCS
  ff780706 -22, a630_sqe loaded, a615_zap.mdt -2. Fixes
  (trace in `docs/README-TEST-M5.4.md`): panel
  prepare_prev_first=true (DCS ran before DSI host
  power_on; `patches/0003-panel-prepare-prev-first.patch`),
  7nm PHY vco_prepare reprograms PLL when dec==0
  (`patches/0004-dsi-pll-7nm-reprogram.patch`), a615_zap
  copied at boot from vendor erofs in super via LP
  metadata helper (`initramfs/oscaro-lp-vendor.c`, ro).
  120Hz DSC kept (only panel timing). Userdata not
  reflashed, no Kali rootfs in zip. Unproven: PLL lock,
  DCS ack, panel/bias, PPS/DSC, zap mount, Phosh, touch
  protocol. Rollback M4.3. See `docs/README-TEST-M5.4.md`.
- **M5.3 (device-tested 2026-12-23):** M5.2 device: card1-DSI-1
  renderD128, msm fb0, GPU/DSI bound. Fail: DSI PLL lock
  status=0, Lucid PLL latch failed, panel DCS ff780706 -22,
  a630_sqe.fw -2, adreno vdd/vddcx dummy, dsi_err 5.
  OnePlusOSS-traced (file:line in `docs/README-TEST-M5.3.md`):
  DCS format correct, -22 = host !power_on after PLL fail;
  PHY power-domains rpmpd VDDMX required-opps svs_plus
  (blair-sde.dtsi:22,29-32), dispcc VDDCX low_svs
  (blair.dtsi:1242), a630_sqe.fw in initramfs, a615_zap
  copied from phone modem partition at boot. Userdata not
  reflashed, no Kali rootfs in zip. Unproven: PLL lock,
  panel/bias, PPS/DSC, zap copy, Phosh. Rollback M4.3.
  See `docs/README-TEST-M5.3.md`.
- **M5.2 (device-tested 2026-12-23):** M5.1 device: card0=simpledrm
  only, white then black, DSI PLL lock failed status=0,
  msm_dsi vdda dummy regulator, adreno no OPP table, adev
  bind -19, no card0-DSI-1. OnePlusOSS-traced fixes
  (file:line in `docs/README-TEST-M5.2.md`): GPU OPP table
  + clocks + qfprom speed_bin (blair.dtsi:3441-3520,
  holi-gpu.dtsi:12-39), A619_holi GMU-less wrapper
  (`patches/0002-a6xx-sm6375-gmu-wrapper.patch`, note only),
  DSI vdda-supply=pm6125_l4 (blair-sde.dtsi:4), dispcc
  parent GCC_DISP_GPLL0_DIV (blair.dtsi:1238-1245).
  Userdata not reflashed, no Kali rootfs in zip.
  Unproven: PLL lock, panel variant, bias, PPS/DSC,
  GPU fw, touch protocol, Phosh. Rollback M4.3.
  See `docs/README-TEST-M5.2.md`.
- **M5.1 (device-tested 2026-12-23):** M5 device white screen:
  disp_cc_sleep_clk EBUSY probe -16, mdss deferred -110,
  no /dev/dri, touch probe ok irq149. Root cause:
  mainline dispcc-sm6375 sleep/xo branch clocks missing
  `.halt_reg` (0x5004/0x5008) — halt check read offset 0,
  status stuck, critical-clk enable -EBUSY, dispcc probe
  died. Fix in `patches/0001-dispcc-sm6375-halt-reg.patch`;
  simplefb re-enabled as fallback if mdss fails (msm
  removes on takeover). Userdata not reflashed, no Kali
  rootfs in zip. Unproven: panel variant, mdss irq, bias,
  PPS/DSC, GPU fw, touch protocol, Phosh. Rollback M4.3.
  See `docs/README-TEST-M5.1.md`.
- **M5 (built, partial, device white screen):** GUI/panel/touch/GPU
  attempt, honest partial — DRM_MSM DPU/DSI + new
  panel-ilitek-ili7807s driver (OnePlusOSS panel dtsi
  verbatim DCS/DSC, `patches/m5/`), mdss/dsi/phy/dispcc
  nodes, simplefb disabled (msm takeover), GPU/GMU
  enabled (firmware in rootfs, not in repo), touch SPI
  bring-up only: protocol unknown (downstream tp absent),
  raw capture debugfs, **NO touch events yet**. Phosh via
  `scripts/install-phosh-m5.sh` over ssh; userdata not
  reflashed, no Kali rootfs in zip. Unproven: panel
  variant, mdss irq, bias rails, PPS/DSC, GPU firmware,
  touch protocol, Phosh. Rollback M4.3 boot/vendor_boot
  if black. See `docs/README-TEST-M5.md`.
- **Later:** audio and modem last. Camera/fingerprint may never work.

Nothing here is device-proven until a test result says so. See
`docs/PORTING.md` for the hardware inventory and blockers, and
`docs/README-TEST.md` for the slot-safe test procedure and rollback.

## Contents

- `dts/` — oscaro board device tree for mainline SM6375
- `config/` — kernel config fragment for the M1 build
- `initramfs/` — current init (USB gadget network + serial console,
  SD-rootfs switch_root)
- `scripts/` — `setup-and-build.sh` (tools + full native build),
  initramfs and boot-image packaging, `write-kali-sd-rootfs.sh`
  (run via `bash scripts/write-kali-sd-rootfs.sh`)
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
