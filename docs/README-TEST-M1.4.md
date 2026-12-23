# OSCARO M1.4 test — OnePlus Nord CE 2 Lite (oscaro)

M1.3 result: USB gadget never enumerated; pstore after rollback contained
ONLY devinfo-ramoops-0 (bootloader), no console/dmesg/pmsg.

## Forensic findings vs stock 3000 (exact images, manifest-verified)

Stock vendor_boot DTB blob = 14 base DTBs (board-id 0) + tail; board
identity is in dtbo overlays (21707 = dtbo entry 29, 21708 = entry 39,
board-id 0x1000b, msm-id 507). Merged stock base+21707 overlay compared
against our M1.3 DTB:

1. **PMK8350 SID wrong (headline):** stock `qcom,pmk8350@0 reg=<6 0>`
   (SID 6, same as pdx225). Ours used SID 0, which also collided/merged
   with pm6125@0 node. Stock SIDs: pm6125 @0 and @1, pmr735a @4,
   pmk8350 @6. Ours now: pm6125 @0/@1, pmr735a @4, pmk8350 @6.
2. **No watchdog node:** upstream sm6375.dtsi has no watchdog node at
   all, so CONFIG_QCOM_WDT=y never probed; bootloader watchdog unpetted.
   Stock: qcom,wdt@f410000, interrupts SPI 0/1, bark ~11s.
3. **Ramoops region MATCHES stock exactly:** 0xe9700000 size 0x600000,
   record 0x40000, console 0x40000, ftrace 0x100000, pmsg 0x100000.
   Only missing piece was devinfo-size 0x8000 (now added). So empty
   pstore was NOT a region mismatch.
4. **Cmdline placement:** stock boot cmdline EMPTY, full cmdline in
   vendor_boot. Ours was the reverse. M1.4 puts cmdline in BOTH images
   plus chosen/bootargs fallback in DTS.
5. **Earlycon UART:** stock console earlycon=0x04c8c000 (serial0);
   ours was 0x4a84000 (hsuart, disabled node). Now 0x04c8c000.
6. **Reserved-memory deltas:** stock cdsp reg 0x9b800000/0x1e00000
   (upstream 0x88700000), cdsp_secure_heap 0xa00000 (upstream
   0x1e00000), adsp 0x2800000 (upstream 0x2000000). Aligned to stock.
   hyp/smem/xbl/splash 0x85200000/removed 0xc0000000 already matched.
7. **USB supplies match stock:** hsphy vdd=pm6125_l7, vdda18=pm6125_l10,
   vdda33=pmr735a_l7. DWC3 0x4e00000, HS max speed. No change.
8. **Packaging:** header v3 fields/addresses match stock
   (kernel_addr 0x8000, ramdisk 0x1000000, tags 0x100, dtb 0x1f00000).
   Stock os_version 12.0.0/2026-08, ours 14.0.0/2026-12 (vbmeta_a
   verification disabled, so not expected to matter). Stock kernel
   text_offset 0x80000, mainline Image text_offset 0 (normal mainline).
   Vendor ramdisk: stock 720255B real, ours 149B placeholder cpio.gz;
   ABL concatenates vendor+generic ramdisk, kernel unpacks both.
9. **dtbo:** dtbo_a was erased. ABL merges dtbo overlay onto vendor_boot
   DTB; erased = no overlay (proceeded, per M1.1 loop) but a stock
   overlay merged onto mainline DTB would corrupt it. Neutral dtbo
   image included — flash it to dtbo_a, NEVER stock dtbo to slot _a.

## M1.4 changes vs M1.3 (evidence-only)

- DTS: #define PMK8350_SID 6 before pmk8350.dtsi (stock + pdx225).
- DTS: watchdog@f410000 qcom,kpss-wdt, sleep_clk, GIC_SPI 0 edge.
- DTS: ramoops devinfo-size = 0x8000 (exact stock split).
- DTS: chosen/bootargs fallback with full debug cmdline.
- DTS: reserved-memory cdsp/adsp/secure-heap reg aligned to stock.
- Cmdline in BOTH boot and vendor_boot:
  console=tty0 console=ttyMSM0,115200n8 earlycon=qcom_geni,0x04c8c000
  loglevel=8 ignore_loglevel printk.devkmsg=on panic=0 oops=panic
  rdinit=/init log_buf_len=1M initcall_debug
  androidboot.hardware=qcom androidboot.usbcontroller=4e00000.dwc3
- Config: CONFIG_DRM_PANIC=y added. Verified =y in final .config:
  PSTORE, PSTORE_RAM, PSTORE_CONSOLE, PSTORE_PMSG, SYSFB_SIMPLEFB,
  FRAMEBUFFER_CONSOLE, DRM_SIMPLEDRM, QCOM_WDT, SM_GCC_6375.
- Init: writes marker + full dmesg to /dev/pmsg0 immediately at start.
- Neutral dtbo image included.
- Kernel 7.2.0-oscaro-m1.4, clang 23, 0 warnings, header-v3 parse-back
  OK, sha256 in sha256sums-m1.4.txt.

## Where logs appear / how to retrieve

1. **Screen (simplefb console):** console=tty0 + SYSFB_SIMPLEFB +
   FRAMEBUFFER_CONSOLE + DRM_PANIC. Kernel log/panic should draw on
   display over ABL splash framebuffer 0x85200000. Photograph screen.
2. **Pstore/ramoops:** after rollback to _b and Android boot, run
   `./oscaro-backup-and-logs.sh --pstore` BEFORE another _a boot.
   Expect console-ramoops-0 (kernel console), pmsg-ramoops-0 (init
   marker + dmesg dump if init reached), dmesg-ramoops-0 on panic.
3. **USB gadget:** ping/telnet 172.16.42.1, ACM ttyGS0; init prints
   dmesg tail on console.

## Test

```bash
fastboot flash boot_a boot-oscaro-m1.4-7.2-oscaro-m1.4.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m1.4-7.2-oscaro-m1.4.img
fastboot flash dtbo_a dtbo-neutral-oscaro-m1.4.img
fastboot --set-active=a
fastboot reboot
```

Observe: screen text/photo, reboot timing or hang, lsusb, ping.
Rollback: VolDown+Power, `fastboot --set-active=b`, `fastboot reboot`,
then pstore pull immediately.

## Ranked remaining suspects if M1.4 still silent

1. ABL not starting kernel at all (DTB selection/dtbo/vbmeta/os_version).
2. Early crash before console/pstore registration (PSCI/SCM/RPMH/SPMI).
3. simplefb format/stride wrong (screen stays logo despite boot).
4. USB PHY/GDSC/clock path (boots, no gadget; pstore/screen would show).
5. Watchdog bark shorter than probe time.

Tested locally: build 0 warnings, DTB decompile (pmic@6, watchdog,
ramoops), header parse-back, sha256. Unproven: device boot/USB/screen.
