# Kali NetHunter Pro (full mainline Linux) — OnePlus Nord CE 2 Lite 5G (oscaro)

Status 2026-12-23: M1 build in progress (mainline 7.2 + oscaro DTS +
initramfs USB gadget). Nothing flashed by agent. Hamza's device:
CPH2409 / OP535DL1, Android 14 `CPH2409_14.0.0.3000(EX01)`, kernel
5.4.254-qgki, Android slot **_b**, test slot **_a**, bootloader unlocked
by Hamza 2026-12-23 08:40 PKT. He has a backup and will test.

Official Kali NetHunter Pro does not support oscaro
(https://www.kali.org/docs/nethunter-pro/). This is a board bring-up on
SM6375 mainline, using Sony pdx225 (upstream) and Moto G82 rhodep
(community, github.com/d4rks1d33/kali-nethunter-rhodep) as references.

## 1. Hardware inventory — sourced vs unknown

Sourced from LineageOS device/common trees + downstream kernel DT
(LineageOS/android_kernel_oneplus_sm6375, sparse checkout of
arch/arm64/boot/dts/vendor/{oscar,qcom}) + OnePlus/LineageOS specs.
URLs: https://wiki.lineageos.org/devices/oscaro/install/ ,
https://github.com/LineageOS/android_device_oneplus_oscaro ,
https://github.com/LineageOS/android_device_oneplus_sm6375-common ,
https://github.com/LineageOS/android_kernel_oneplus_sm6375

| Part | Sourced fact | Source |
|---|---|---|
| SoC/CPU/GPU | SM6375 Snapdragon 695 (holi/blair, msm-id 507), Kryo 660, Adreno 619 | LineageOS wiki, downstream holi-oscar-21707-overlay.dts |
| RAM/storage | 6/8 GB, 128 GB UFS 2.2, microSD hybrid | LineageOS wiki |
| Display | 1080×2412, 120 Hz, IPS LCD; panel variants ILI7807S (DSBJ/JDI) and TD4377 (JDI), both video mode, bl max 4095 | dsi-panel-oplus21707-dsbj-ili7807s-*.dtsi, dsi-panel-oplus21707-jdi-td4377-*.dtsi |
| Touch | Ilitek ILI7807S, SPI qupv3_se2, CS gpio57, reset gpio21, IRQ gpio22, coords 1080×2412, project 21707 | holi-oscar-overlay-common.dtsi |
| PMIC | PM6125 + PMR735A + PMK8350 (PMK8350 SID 0) | holi-pmic-overlay-pm6125.dtsi, pmk8350.dtsi@0 |
| Charger/PD/gauge | SY6974B charger, SC8547 charge pump, RT1711H USB-PD, BQ27541 fuel gauge | charge/oplus_charge_holi.dtsi |
| Audio | WCD937x/WCD938x family modules (exact fitted codec unproven), SIA81xx/SIA8109 smart PA (TFA not used per audio_platform_info.xml) | sm6375-common modules.load, oscaro audio XML |
| Wi-Fi/BT | Downstream qcacld-3.0 wlan.ko; upstream sm6375.dtsi has qcom,wcn3990-wifi node — WCN3990 highly likely, not directly proven on oscaro | BoardConfig qcwcn, upstream sm6375.dtsi |
| NFC | NXP PN557, only 21708 overlay / sku_6; Hamza's CPH2409 presence unproven | nfc/oscar-21708-nfc-pn557.dtsi, device.mk sku_6 |
| Fingerprint | Side-mounted; downstream JIIOV_0301 (irq gpio17, rst gpio18, ldo pm6125_l21); proprietary Goodix libs also present — exact fitted part unproven | holi-oscar-overlay-common.dtsi, proprietary-files.txt |
| Cameras | OV64B main, IMX471 front, GC02M 2MP modules (config names) | proprietary-files.txt camera config |
| Sensors | Config names only: AK991x, LSM6DST, TMD2725, BU52053NVX, ICP101xx (common tree, fitted parts unproven) | sm6375-common proprietary list |
| USB | Type-C 2.0 OTG, DWC3 @4e00000, hsphy @162b000, PHY supplies L7A/L10A/L7E | BoardConfig, blair-usb.dtsi, upstream sm6375.dtsi |
| UFS/SD | UFS @4804000 downstream; SD sdhc_2 @4784000, vmmc L22A, vqmmc L5A, cd gpio94 active-high | init scripts, blair-qrd.dtsi |
| Buttons | Vol-down pmr735a gpio1 active-low; vol-up = PM6125 PON resin; power = PON pwrkey | holi-oscar-overlay-common.dtsi |
| Memory | cont_splash 0x85200000/0xc00000; ramoops 0xE9700000/0x600000; removed_mem 0xc0000000/0x8800000 | blair.dtsi, oscar overlay common |
| LED | AW2023 RGB @i2c10 0x45; FAN53870 @0x35 | holi-oscar-overlay-common.dtsi |

Unknown / not sourced (do not invent): which panel variant Hamza's unit
has, panel init sequence conversion to mainline panel driver, exact audio
codec variant, NFC presence on his unit, exact fingerprint part, sensor
fitted parts/buses, battery profile/JEITA limits, simplefb pixel format
(a8r8g8b8/stride assumed), bootloader acceptance of header-v3 mainline
images + vbmeta behaviour, fastboot boot support.
Note: touch firmware paths tp/22035 (FT3681/S3910) in proprietary list
conflict with downstream DT Ilitek node — DT is treated as authoritative;
22035 panels (NT37705/ILI7838A DSC) are a different project, not oscaro.

## 2. Rhodep reference (Moto G82 5G, same SM6375)

Community NetHunter Pro/postmarketOS port, mainline 7.2-rc5 base,
~106 patches at last indexed snapshot (count evolved; clone was stopped
for bandwidth before inventory — verify from repo before citing).
Working reported: boot/display/touch/GPU/Wi-Fi+BT/battery/USB host,
internal WCN3990 monitor/injection (ath10k hidden-STA-vdev port).
Modem registers LTE, ~24 Mbit/s seen, shipped off (resets); no in-call
audio (no mainline q6voice).
Reusable SoC-common: sm6375.dtsi usage, DPU/DSI SoC fixes, Adreno 619
enablement, ath10k injection patch, NetHunter config fragment approach
(pmOS config + nethunter fragment), firmware-from-own-device handling,
userdata GPT rootfs scheme, dtbo erase, flat Image.
Must rewrite for oscaro: board DTS (done for M1 minimal), panel/touch,
charger/gauge, audio, NFC, fingerprint, sensors, cameras, thermal,
firmware blob list, boot packaging details.
M1 uses **no rhodep patches** — vanilla mainline 7.2 + oscaro DTS —
to establish a clean baseline. Injection/display patches come in M2/M4.

## 3. Mainline SM6375 status (7.2 tree, checked locally)

- sm6375.dtsi upstream: CPUs, clocks (gcc/dispcc/gpucc), reserved-memory
  matching downstream, DWC3 usb@4e00000 + hsphy, sdhc_2, wcn3990 wifi
  node, Adreno GPU node, tsens, SPMI, QUPv3.
- pdx225 board DTS upstream: PM6125/PMK8350(SID6 Sony)/PMR735A,
  simplefb @85200000, USB peripheral, SD, wifi supplies.
- No UFS node in sm6375.dtsi (grep: 0 hits) — UFS is a gap to fill.
- DPU/DSI SoC support present; oscaro panel drivers (ILI7807S/TD4377)
  do not exist upstream.
- ath10k_snoc WCN3990 upstream (monitor/injection needs rhodep patch).
- IPA/modem: known problem area (rhodep resets); q6voice missing.

## 4. Boot chain (oscaro)

Header v3, flat Image, page 4096, base 0x0, DTB in bootimg downstream,
separated DTBO, recovery in vendor_boot, A/B.
boot/vendor_boot 167772160 B each, dtbo 25165824 B, super 11190403072 B.
LineageOS flow needs Android 14 base, unlock wipes, copy-partitions to
populate inactive slot. M1: flash boot_a + vendor_boot_a only, erase
dtbo_a (Android overlay breaks mainline DTB; Kali Pro QCOM notes +
rhodep/pdx225 practice), set-active a, rollback set-active b.
No userdata flash, no persist/modemst erase. vbmeta untouched (unproven).
Back up before experiments: boot/dtbo/vendor_boot/vbmeta both slots,
persist, modemst1/2, fsg, fsc (root/unlock needed for most).

## 5. Milestones + acceptance tests

- M0 dumps/backup: props, slot, partitions, panel/touch identification.
  Commands (non-destructive; root noted):
  ```
  adb shell getprop ro.product.device ro.build.fingerprint ro.boot.slot_suffix ro.boot.flash.locked
  adb shell uname -a; adb shell cat /proc/cmdline
  adb shell ls /dev/block/by-name/   # names only without root
  adb shell dumpsys display | head -50
  adb shell cat /proc/bus/input/devices  # may need root
  fastboot getvar current-slot; fastboot getvar unlocked; fastboot getvar all
  # root only: dd backup persist/modemst1/modemst2/fsg/fsc/boot_*/dtbo_*/vendor_boot_*/vbmeta_*
  ```
- M1 (this build): mainline initramfs, USB gadget RNDIS+ACM 172.16.42.1,
  telnet shell, OSCARO M1 markers, simplefb attempt. Accept: USB
  enumerates, ping/telnet works, dmesg captured. See README-TEST.md.
- M2 display/touch/GPU: ILI7807S/TD4377 panel driver from downstream
  timings/init, Ilitek SPI touch, Adreno 619 firmware. Accept: fbcon/
  weston on panel, touch events, glmark2-es2.
- M3 Wi-Fi/BT/battery: WCN3990 firmware from own device, BT, SY6974B/
  BQ27541 charging safety (no fast charge until JEITA proven).
  Accept: wlan0 scan/connect, charging current sane, thermal OK.
- M4 Kali rootfs + Phosh + NetHunter tools/injection: userdata GPT or
  SD rootfs, ath10k injection patch, external adapter drivers.
  Accept: Phosh login, airmon-ng/aireplay test on own AP.
- M5 audio/modem: ADSP, WCD codec, SIA amp; modem/IPA best-effort,
  calls limited by missing q6voice. Accept: speaker/mic test, LTE data.

## 6. Risks/blockers ranked

1. Bootloader/vbmeta acceptance of mainline header-v3 images — unproven.
2. Panel variant + driver (M2 blocker, not M1).
3. Charging safety — never enable fast charging blind.
4. UFS missing upstream — rootfs on SD/userdata-via-USB until filled.
5. Wi-Fi firmware/modem PIL + injection patch rebase.
6. Audio/modem mainline gaps (ADSP/WCD/SIA, IPA resets, q6voice).
7. Slot firmware consistency on _a (copy-partitions warning).
8. Firmware blobs must come from Hamza's own device, not redistributed.
