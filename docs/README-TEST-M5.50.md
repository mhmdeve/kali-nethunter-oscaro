# M5.50 test — BT, power button, brightness, status-bar padding

Hamza M5.49 + Plasma Mobile proven: booted, smooth, FD619,
rare flicker, Plasma installed. Issues: no BT, power button
not turning screen on, brightness slider does nothing,
status-bar padding (punch-hole camera overlaps icons).

## Root causes
- BT: DTS wired gpio69 as `enable-gpios`, so hci_qca drove
  it OUT_LOW at probe. Downstream gpio69 is `bt-sw-ctrl`, a
  chip OUTPUT the SoC only reads (btpower.c
  gpio_direction_input, checks asserted after power-on).
  WCN3990 has no BT_EN gpio; power is regulators only.
  Also S5A SMPS (downstream bt-vdd-smps, 984 mV exact) had
  no mainline consumer, so unused-regulator cleanup could
  turn BT core power off. No hci0 in any log so far.
- Power/brightness/BT applet: `powerdevil` and `bluez` are
  only Recommends and the install used
  `--no-install-recommends`, so they were never installed:
  no power-button handling, brightness slider with no
  daemon behind it, no bluetooth.service/applet.
- Padding: no Plasma Mobile device preset and no phosh
  gmobile cutout data for this device. Cutout exact from
  Lineage overlay: circle centre 99,68.5 r34, bounding
  rect 164x123 @left, status bar 123px portrait, corner
  mask 97px.

## Fix
- DTS: `swctrl-gpios = <&tlmm 69>` (input), S5A
  min=max=984000 always-on/boot-on. Setup asserts
  `M5.50 BT swctrl+S5A OK`, fail-loud.
- Panel: backlight type PLATFORM (was RAW; powerdevil/
  logind prefers platform), get_brightness, explicit DCS
  brightness write in panel .enable (wake black guard).
- Install script: `powerdevil bluez rfkill` named
  explicitly; enables bluetooth.service, rfkill unblock.
- Init + overlay parity every boot: bluetooth.service
  enabled, kali in video/bluetooth/input/render, backlight
  udev group-write rule, Plasma preset
  `oneplus,nord-ce2-lite.conf` + plasmamobilerc
  (height 123, left 164, right 24), phosh gmobile JSON +
  G_RESOURCE_OVERLAYS, powerdevilrc seeded if absent
  (power button = turn screen off 64, no auto-suspend),
  helpers `oscaro-bt`, `oscaro-brightness`.

## Build (PC)
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `M5.50 BT swctrl+S5A OK`,
`M5.50 brightness/powerdevil OK`, `firmware check OK`,
`LP synthetic test OK`.

## Phone, once (install missing daemons)
```bash
apt update
apt install -y --no-install-recommends powerdevil bluez rfkill
oscaro-session plasma
```
(or rerun updated `install-kde-plasma.sh`)

## Test
```bash
ls /sys/class/bluetooth/; oscaro-bt
oscaro-brightness; oscaro-brightness 30; oscaro-brightness 80
dmesg | grep -iE "hci|bluetooth|qca|ili7807s: bl|ili7807s: enable|prepare"
```
- BT: hci0 present, scan finds devices?
- Brightness: sysfs 30/80 visibly changes? Plasma slider?
- Power: lock/blank, wait 10s, power button wakes visible
  screen x3? Also test touch wake separately.
- Padding: status icons clear of camera hole (photo)?
  If padding is on wrong side, say so (left/right swap).
Escape unchanged: `OSCARO_GPU=0 bash scripts/build-and-flash.sh`
