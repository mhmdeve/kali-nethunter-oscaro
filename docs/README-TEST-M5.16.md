# M5.16 test — display color / touch / keys

Batch from OnePlusOSS + Lineage study (docs/HARDWARE-MAP.md):
- Display: verbatim vendor DSC PPS + compression selector 1 (was 0)
- Touch: reset ACTIVE_HIGH (was held in reset), SPI gpio46 mux
- Keys: vol up/down codes swapped to exact 21707 mapping
- Panel prepare/unprepare dmesg logging for power-wake trace

Build/flash (PC, incremental):
```bash
git pull
bash scripts/build-and-flash.sh
```

Test on phone, photo + logs:
1. Lockscreen colors — still pink? Then ssh: `oscaro-color-bars`, photo bands.
2. Touch screen, then:
```bash
cat /proc/interrupts | grep ili7807s
dmesg | grep -i ili7807s
cat /sys/kernel/debug/ili7807s/raw_report
```
3. Vol up/down + power lock/wake, then:
```bash
dmesg | grep -E "ili7807s: (prepare|unprepare)"
evtest  # pick pm8941/gpio-keys, press vol/power
```
Touch may still need firmware upload (AB258_DS_ILI001, noflash) —
IRQ count + raw_report decide next step.
