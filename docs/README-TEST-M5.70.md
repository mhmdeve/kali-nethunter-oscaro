# M5.70 BT up + RTC EPERM fallback

Hamza log: hci0 QCA setup completed, firmware downloaded,
but DOWN RAW, no default controller; hwclock RTC_SET_TIME
EPERM despite allow-set-time, raw RTC 1971.

Root causes: bluetoothd never powered hci0 (no AutoEnable);
pmk8350 RTC registers TZ read-only (regmap write EPERM,
not driver gate). No SDAM offset cell guessed (downstream
SDAM usage unknown/TZ-owned risk).

Fix: /etc/bluetooth/main.conf AutoEnable=true,
oscaro-bt-up.service (rfkill unblock + hciconfig hci0 up
retries + bluetoothctl power on), oscaro-bt same retries.
rtc-pm8xxx: on EPERM/EACCES fall back to in-memory offset
(read adds offset) so hwclock -w/-r work; oscaro-clock
saves /var/lib/oscaro/last-clock, init restores it before
systemd, HTTP/NTP refine after network.

Build log must show:
`M5.70 BT hciconfig-up/AutoEnable + RTC EPERM offset fallback + last-clock OK`
`rtc-pm8xxx M5.70 offset fallback assert OK`

Test:
```bash
git pull
bash scripts/build-and-flash.sh
# phone root:
oscaro-bt --scan
oscaro-clock; date -u; hwclock -r
# reboot, before WiFi:
date -u; hwclock -r
```
Expect hci0 UP RUNNING, default controller, scan results;
hwclock = today after oscaro-clock, date near today on
reboot. Device-unproven until flashed.
