# OSCARO M1 — first test (mainline kernel + initramfs, no Kali rootfs yet)

Device: OnePlus Nord CE 2 Lite 5G, CPH2409 (OP535DL1), Android 14
`CPH2409_14.0.0.3000(EX01)`, kernel 5.4.254-qgki.
Confirmed 2026-12-23: Android is on slot **_b**, so the M1 test slot is **_a**
and **_b is the rollback slot**. Bootloader was locked at first check;
**Hamza unlocked it himself 2026-12-23 08:40 PKT** ("Unlocked already").

## Verify before flashing

```
fastboot getvar unlocked        # expect: unlocked: yes
fastboot getvar current-slot    # expect: b  (Android). If not b, STOP.
# in Android: getprop ro.boot.flash.locked   # expect 0 after unlock
```

Unlocking wipes userdata — that already happened on Hamza's side; he has a
backup. If `unlocked` is not `yes`, do not flash; unlocking is Hamza's call.

Do NOT flash userdata. Do NOT erase persist / modemst1 / modemst2 / fsg / fsc.
This first test does NOT install a Kali rootfs. It only proves (or disproves)
that a mainline kernel boots to an initramfs with USB gadget console/network
on the inactive slot. Android on _b stays untouched.

## Files

- `boot-oscaro-m1-*.img` — header v3, mainline Image + initramfs ramdisk
- `vendor_boot-oscaro-m1-*.img` — header v3, minimal vendor ramdisk + oscaro DTB
- raw `Image-*`, `sm6375-oneplus-nord-ce2-lite-*.dtb`, `initramfs-*.cpio.gz`
- `sha256sums.txt` — verify before flashing: `sha256sum -c sha256sums.txt`

## Flash to test slot _a only

```
fastboot getvar current-slot        # expect: b  (Android). If not b, STOP and re-check.
fastboot flash boot_a boot-oscaro-m1-*.img
fastboot flash vendor_boot_a vendor_boot-oscaro-m1-*.img
fastboot erase dtbo_a
fastboot --set-active=a
fastboot reboot
```

Why erase `dtbo_a`: the stock Android DTBO overlay is written for the
downstream 5.4 kernel; applying it on top of a mainline DTB is known to break
mainline boots on SM6375 devices (Kali NetHunter Pro QCOM install notes and
the rhodep/pdx225 mainline ports both erase/ignore dtbo). Only the test
slot's dtbo is erased; `dtbo_b` (Android) is untouched. To restore _a fully
later, reflash stock `dtbo_a` from the CPH2409_14.0.0.3000(EX01) firmware.

Note on slot syntax: modern fastboot uses `fastboot --set-active=a`.
Older builds use `fastboot set_active a`. Use whichever yours accepts.

vbmeta: not flashed in this test. With an unlocked bootloader, AVB
verification is not enforced for boot/vendor_boot on this class of device,
but this is **unproven on oscaro** — if the bootloader refuses or bootloops
with a vbmeta/verity error, roll back (below) and report the exact screen.

## What success looks like

1. Phone leaves fastboot, screen may stay on the OnePlus logo / go dark —
   M1 does not promise a working display (simplefb is included only if the
   framebuffer could be sourced; see PORTING.md). Judge by USB, not screen.
2. On the Linux PC, a new USB device appears:
   ```
   lsusb            # new device, "OSCARO M1" product string
   ip addr          # new usb0/enx* interface
   dmesg | tail     # RNDIS + CDC ACM (ttyACM0) enumerated
   ```
3. Network: the phone is `172.16.42.1` and runs a DHCP server, so the PC
   interface should get `172.16.42.2`. If not, set it manually:
   ```
   sudo ip addr add 172.16.42.2/24 dev <usb-iface>
   ping 172.16.42.1
   telnet 172.16.42.1     # root shell, no password (M1 USB-only test)
   ```
4. Serial: `screen /dev/ttyACM0 115200` (or minicom) shows a shell.
5. In the shell, `dmesg` shows `OSCARO M1 INITRAMFS BOOTED` and
   `OSCARO M1 READY` markers. Send back: full `dmesg`, `cat /proc/cmdline`,
   `ls /sys/class/udc`, `ls /sys/class/net`, `ls /dev/mmcblk* /dev/sd*`.

## What failure looks like

- Bootloop / back to fastboot / stuck logo with no USB enumeration after
  60 s: kernel or DTB did not reach initramfs, or USB gadget failed.
- USB enumerates but no `usb0`/no ping: gadget bound but RNDIS failed;
  try the ACM serial (`/dev/ttyACM0`) and report `lsusb -v` output.
- Any vbmeta/verity error screen: report exact text, then roll back.

## Rollback to Android (_b)

Hold Power + Volume Down to enter fastboot (or `adb reboot bootloader` if
Android is up), then:

```
fastboot getvar current-slot
fastboot --set-active=b
fastboot reboot
```

Android on _b was never modified, so this returns to stock. If _a ever needs
full restoration, reflash stock `boot_a`, `vendor_boot_a`, `dtbo_a` from the
CPH2409_14.0.0.3000(EX01) firmware package.

## Proven locally vs unproven on device

Proven in the build VM: kernel compiles, DTB compiles with dtc, boot and
vendor_boot headers parse back (magic/version/sizes/offsets), initramfs
contains an arm64 static BusyBox, sha256sums generated.
Unproven until Hamza's test: bootloader accepts these images, mainline
kernel boots on oscaro hardware, USB DWC3 gadget enumerates, simplefb
display, UFS/SD access. Nothing here has been flashed by the agent.
