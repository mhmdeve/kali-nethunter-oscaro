# M5.52 test — S5A build assert fix (DTS was correct)

Hamza build stopped:
`ERROR M5.50 S5A BT SMPS not always-on in DTS`

Root cause: setup assert used `grep -A6 "pm6125_s5: s5"`,
but `regulator-always-on` is 8 lines below the node
(5-line comment + min/max voltage first). Window ended
before it, so assert false-failed. DTS itself is correct:
S5A 984000 min=max, always-on, boot-on.

Fix: parse whole s5 block with awk, check all four
properties (min, max, always-on, boot-on) fail-loud.
Validated locally: assert passes on real DTS, fails on
block with always-on removed. Only -A/-B/-C grep assert
in setup; audited, no other same-class window.

Also added `docs/ROOTFS-CHANGES.md`: full list of every
change made to Kali rootfs (baked + rewritten every boot).

## Build (PC)
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show:
`M5.50 BT swctrl+S5A OK`,
`M5.52 S5A assert block-parse OK`,
`M5.51 userdata grow OK`, `firmware check OK`,
`LP synthetic test OK`.

## Phone test
```bash
df -h /
ls /sys/class/bluetooth/; oscaro-bt
oscaro-brightness; oscaro-brightness 30; oscaro-brightness 80
dmesg | grep -iE "M5.51|resize2fs|hci|bluetooth|qca"
```
Expect: `/` ~117G, hci0 + BT scan, brightness changes,
power lock→wait 10s→wake visible x3, status icons clear
of camera. Escape: `OSCARO_GPU=0 bash scripts/build-and-flash.sh`
