# M5.69 test

Fixes: upower `217/USER` user-namespacing failure, RTC
reading 1971 / `hwclock` write failing, clock staying
behind (apt sqv "Not live until").

- UPower drop-in: `DynamicUser=no User=root
  PrivateUsers=false ProtectSystem=false` (+ PrivateTmp/
  ProtectHome/ProtectControlGroups/ProtectHostname/
  LockPersonality off, RestrictNamespaces/SystemCallFilter
  reset) — plain root, no namespaces.
- RTC: `allow-set-time;` on `&pmk8350_rtc`. rtc-pm8xxx
  without it stores an offset in NVMEM/UEFI instead of
  writing RTC registers; no offset cell here, so write
  failed and raw counter read 1971-05-01.
- `oscaro-clock`: HTTP Date via curl/wget/python3 (several
  hosts, validated), `hwclock --systohc --utc --verbose`,
  timesyncd restart. Runs at boot (oscaro-clock.service,
  after network-online) and from oscaro-fix-bt-brightness.

Build (PC):
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show
`M5.69 upower no-namespace + RTC allow-set-time + oscaro-clock OK`.

Phone (root, WiFi connected):
```bash
oscaro-clock
date -u; hwclock -r
systemctl status upower.service --no-pager | head -15
upower -e; upower -d | head -30
oscaro-fix-bt-brightness
oscaro-bt --scan
```
Expect: date = today, `RTC written OK`, hwclock = today
(not 1971), upower active, battery listed. Reboot and
check `date -u; hwclock -r` again — RTC must persist.
