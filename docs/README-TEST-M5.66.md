# M5.66 RTC + bluez clock
OnePlusOSS: pmk8350_rtc (SID6, irq 0x62) is the RTC; mainline ships it disabled, PM6125 rtc ctrl write TZ-blocked (probe -1). Enable pmk8350, disable pm6125. Fix helper sets clock from HTTP Date + hwclock -w before apt (sqv Not-live), dpkg dirs ensured.
Test:
```bash
git pull
bash scripts/build-and-flash.sh
date; hwclock -r; ls -l /dev/rtc*
oscaro-fix-bt-brightness
oscaro-bt --scan
```
