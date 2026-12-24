# M5.34 test — revert 60Hz noise, DFPS 90Hz porch, wake kept

## Device evidence (M5.33)

Noise/static screen at boot (fbcon edges visible, middle
static). The M5.33 60Hz change (FR_sel `0x1b=0x02`,
vfp 2532/vtotal 4984) is the bad change; M5.32 was clean
colors + touch, flicker only on update.

## Change (one variable vs M5.32 proven)

- FR_sel back to `0x00` exact (proven M5.32 value).
- 90Hz via official DFPS porch: panel dtsi
  `qcom,mdss-dsi-pan-fps-update =
  "dfps_immediate_porch_mode_vfp"`,
  `qcom,dsi-supported-dfps-list = <120 90 60 50 48 30>`
  (:330-331). FR_sel has no 90 code
  (`00:120 01:144 02:60`, :156), so 90Hz is vfp-only:
  vfp 40 -> 871, vtotal 2492 -> 3323, clock 399816kHz and
  h-timings unchanged = 89.99Hz. llvmpipe frame budget
  11.1ms vs 8.33ms at 120Hz.
- CABC `0x55` unchanged.

All M5.33 wake work kept whole: panel `.enable` brightness
log/restore-1801, bridge + host_enable ctrl/status
instrumentation, dsi_pll_7nm bias unwind (patch + setup
transform), explicit soc@0 display PM hold, logind overlay
parity. Version m5.34.

If noise persists at 90Hz, next step is exact proven
120Hz (vfp 40) — no other variable changes.

## Build (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test (exact)

1. Boot: lockscreen photo — normal colors, no noise?
   Settings > Displays refresh rate should read ~90Hz.
2. Flicker: slide-up unlock, scroll Settings/app list
   continuously ~10s, then static ~10s. Still flickering
   on update, or smooth now?
3. Wake: power lock, wait 30s, power wake. Repeat 3x.
   Note each: image back, black with backlight glow, or
   fully dark.
4. Capture after wake attempts:

```bash
uname -a
dmesg | grep -iE "ili7807s|prepare|unprepare|pll|lucid|dsi_err|pm hold|M5.33 bridge|host_enable|ESD"
cat /sys/kernel/debug/ili7807s/status
cat /sys/class/backlight/*/brightness /sys/class/backlight/*/actual_brightness /sys/class/backlight/*/bl_power
tail -n 80 /var/log/oscaro-phosh.log
```

Unproven until device test: 90Hz clean image, flicker, wake.
