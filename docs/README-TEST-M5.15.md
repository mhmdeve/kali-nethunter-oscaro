# M5.15 test — lockscreen color, touch IRQ, power/vol wake

Lockscreen works (M5.14 photo 13:00 slide-to-unlock). Fixes:

1. **Color (magenta, green missing):** DSC/PPS traced exact vs
   OnePlusOSS panel dtsi (bpp24, rgb_swap_rgb=no swap, DSC 540x12,
   slice-per-pkt 2, PPS[4]=0x30 convert_rgb+block_pred, 8bpp).
   Plane XR24 + DPU convert_rgb bit already correct. Missing piece:
   downstream sends PPS via vendor page 0x17 reg 0x20 (5 zero bytes
   + 128B PPS); we only sent standard DSI PPS. Panel driver now
   sends vendor PPS verbatim first, then standard PPS.
2. **Touch IRQ0:** DTS had no pinctrl for gpio22/21/SPI pins.
   Added OnePlusOSS exact ts_int_active (gpio22 input bias-disable
   drive8), reset gpio21, SPI qup02 gpio45/56/57, irq-gpios,
   wakeup-source. Driver: IRQF_TRIGGER_FALLING, enable_irq_wake,
   raw_capture default on for protocol capture.
3. **Power locks, no wake / vol no response:** pon_pwrkey +
   pon_resin (vol-up) wakeup-source in DTS; logind drop-in
   HandlePowerKey=ignore etc. (phosh locks, no suspend-to-no-wake).

## Build + flash (incremental, no clean)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

- Photo lockscreen: colors normal? (not magenta)
- Touch: `cat /proc/interrupts | grep ili7807s` count rises on touch;
  `cat /sys/kernel/debug/ili7807s/raw_report`
- Power: press power (lock), press again (wake). Vol up/down response.
- `grep -a GLYCIN /var/log/oscaro-phosh.log | tail`

Unproven until device test: color fix, touch IRQ, wake.
