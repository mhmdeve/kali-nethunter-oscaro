# Kernel patches + config audit (all NetHunter areas)

Apply on LineageOS/android_kernel_oneplus_sm6375 `lineage-24.0` (5.4).
`scripts/apply-config.sh` merges `config/nethunter.fragment` and applies
these patches idempotently; build-kernel.sh runs it by default
(OSCARO_STOCK=1 skips). Audited 2026-12-25 against the real tree.

Official Kali patch set (gitlab kalilinux/nethunter/build-scripts/
kali-nethunter-kernel, patches/): for 5.4 there is exactly one patch,
`add-qcacld-3.0-injection-5.4.patch` (internal Wi-Fi injection).
HID patches are only for kernels < 4.x (Kali docs: modern kernels have
HID gadget by default, enable via USB Arsenal). Wi-Fi driver patches
(rtl88xxau, rtw88) live in the 4.19 folder and are out-of-tree drivers.

## Audit result per area

| Area | State |
|---|---|
| HID gadget | Stock `CONFIG_USB_CONFIGFS_F_HID=y` + mass-storage + NCM. No patch needed (>4.x). Enable in NetHunter USB Arsenal. |
| USB gadget extras | Added RNDIS + ECM configfs (BadUSB/EvilTwin USB networking). |
| External Wi-Fi | mac80211 injection patch 0001 + ath9k_htc, rt2800usb, rtl8187, zd1211rw, mt76x0u, **mt76x2u, mt7601u, rtl8xxxu** (these DO exist in lineage-24.0 5.4 — earlier "absent" note was wrong, corrected). |
| Internal Wi-Fi | qcacld-3.0 already advertises monitor mode (`NL80211_IFTYPE_MONITOR`, set_monitor_mode in wlan_hdd_cfg80211.c) — test `iw dev wlan0 set type monitor`. Injection needs the official qcacld patch (below), not yet applied. |
| Bluetooth | Stock RFCOMM/HIDP/HCIUART(QCA). Added BTUSB (external dongle), BNEP, HCIVHCI. |
| CAN (CARsenal) | CAN core/raw/BCM/GW + gs_usb, peak_usb, 8dev, kvaser, ems, esd_usb2, mcba, ucan. |
| SDR | MEDIA_SDR_SUPPORT + DVB_USB_RTL28XXU (RTL-SDR), AirSpy, HackRF, MSI2500. Firmware/tools in chroot. |
| USB serial/ethernet | CH341/CP210X/FTDI/PL2303, ACM, RNDIS-host, CDC-ether; RTL8152 stock. |
| Netfilter | Added NF_TABLES, NF_NAT, MACVLAN (EvilTwin/MANA); iptables/conntrack stock. |
| Chroot | Namespaces, SysVIPC, POSIX mqueue, devtmpfs, fhandle. |
| Not included | RTL8812AU/88xxau + rtw88 (out-of-tree, huge; only if Hamza has that adapter), CFG80211_WEXT (CFI_CLANG panic risk). |

## Patches

1. **0001-mac80211-injection.patch** — aircrack wl_frag+ack style:
   injected frames keep userspace sequence/fragment numbers and are
   never fragmented. Test: external adapter, monitor + aireplay-ng --test.
2. **Internal qcacld injection — NOT yet applied.** Official
   `add-qcacld-3.0-injection-5.4.patch` (~13.9k lines, frame-inject
   vendor commands in qcacld-3.0). It must be reviewed/applied against
   this exact qcacld version and boot-tested separately: it touches the
   internal Wi-Fi driver, so a bad apply breaks normal Wi-Fi. Do it as
   its own build after the config batch below is proven booting.

## Vendor module ABI / ADSP audio (2026-12-25)
Log: adsprpcd/audioadsprpcd/sscrpcd loop `apps_dev_init failed errno
No such device`, AudioSystem listAudioPorts failed. Cause: vendor_dlkm
modules (adsp_loader_dlkm, apr_dlkm, q6_dlkm, machine_dlkm, camera,
rmnet -- device modules.load) are built by Lineage against stock
config and NOT rebuilt by build-kernel.sh; stock CONFIG_MODVERSIONS=y
rejects them when NetHunter fragment configs change symbol CRCs, so
ADSP never loads. Fix: fragment drops core ABI configs
(USER_NS/SYSVIPC/POSIX_MQUEUE/PID_NS/DEVTMPFS/FHANDLE/NF_TABLES and
SDR/media block -> config/nethunter-optional.fragment), apply-config
unmerges them from already-merged defconfigs, CONFIG_MODULE_FORCE_LOAD=y
+ patches/0002-module-force-load-vendor-crc.patch loads vendor modules
with taint on CRC mismatch instead of rejecting. build-kernel.sh now
also builds in-tree modules. Verify after flash:
`adb shell su -c 'dmesg | grep -iE "disagrees|adsp|fastrpc"'` and
`adb shell lsmod | grep -E 'adsp|apr|q6|machine'`, then play audio.
