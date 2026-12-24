# M5.27 test — touch is ILI7807S, not TD4377

Identity read whole from official source, no guessing:

- `tp_judge_ic_match` (msm-5.4
  `drivers/input/touchscreen/touch_custom/touch.c:59-71`)
  registers a touch driver only if its name is a substring of
  `oplus_bsp_tp_custom.dsi_display0`
  (`...oplus21707_dsbj_ili7807s...:tp_nt36672c_tm` here).
- `td4377` absent -> Synaptics driver never registers on this
  unit. M5.22-M5.26 `marker 00 ff` = wrong IC protocol.
- `ili7807s` matches + overlay-common `ilitek@1` node
  (reg 1, driver forces chip_select=0). `nt36672c` matches
  but oscar has no novatek DT node, so it never probes.
- Fitted touch = ILI7807S TDDI, same IC as display.

Power sequence official whole: probe `power_control` holds
reset gpio21 low; display `dsi_panel_power_on` (dsjm
ili7807s) = LCD bias +-5.5V, panel regulators skipped, panel
reset, `LCD_CTL_CS_ON` (cs gpio57 high), `LCD_CTL_TP_LOAD_FW`
(reset pulse 1/1ms/0/5ms/1/10ms + ICE + IRAM upload).
Mainline follower mirrors it after panel prepare, enabling
L13 `vcc_1v8` 1.8V first (panel vddio rail; unused-regulator
disable killed touch in M5.17). GENI hardware CS0 idle high
= CS_ON; cs-gpio never requested.

Firmware: `ilitek@1` firmware-data-0, AB258_DS_ILI001,
139520 bytes, extracted/verified at build, never committed.

## Build (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

Lockscreen photo, slide-up unlock, power wake, volume, and:

```bash
dmesg | grep -iE "ili7807s|chip PID|touch FW|vcc_1v8"
cat /sys/kernel/debug/ili7807s/status
cat /proc/interrupts | grep ili7807s
```

Expect `chip PID=... id=7807`, `touch FW uploaded and
running`, reports > 0 after touching. If still pink:
`oscaro-color-bars` photo.

Unproven until device test: ICE dummy/PID answer with L13
on, upload, report orientation, colors.
