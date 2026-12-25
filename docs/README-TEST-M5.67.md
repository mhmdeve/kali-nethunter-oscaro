# M5.67 BT UART alias

Root cause: no `serial` alias -> qcom_geni_serial probe
"Invalid line -19", serdev empty, no hci0. Downstream
blair.dtsi hsuart0=&qupv3_se1_4uart (4a84000) = mainline
uart1. Added aliases serial1/hsuart0 = &uart1.
Fix helper also installs util-linux-extra (hwclock).

```bash
git pull
bash scripts/build-and-flash.sh
date; ls -l /dev/rtc* /sys/bus/serial/devices/
oscaro-fix-bt-brightness
oscaro-bt --scan
```
Expect ttyHS1/serdev device, hci0, scan results.
Brightness already fine (Hamza 2026-12-25), unchanged.
