# M5.25 test — TD4377 whole downstream structure copy

M5.24 device: identify marker `00`, identify -6, irq_asserted=1
physical 0. Read whole official driver (OnePlusOSS
`oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g`,
`vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/`:
TD4377_noflash synaptics_tcm_core.c 4942 lines,
synaptics_tcm_zeroflash.c 1020, synaptics_tcm_core.h,
touchpanel_common_driver.c 4392, util_interface/touch_interfaces.c)
+ oscar overlay-common synaptics@0, diffed vs our 751-line driver.

## Deviations found and fixed (official -> ours was)

1. SPI read TX: `syna_tcm_read` core:274-336 clocks TX=0xff in
   the same transfer as RX. Ours used `spi_read()` (NULL TX,
   MOSI = controller dummy). Now spi_sync tx=0xff + rx.
2. Read retry/status: core:1805-1968 retries once after
   5-10 ms on read/marker error; IDLE/BUSY/CONTINUED payload
   forced 0 and do not complete a command; other status
   <=0x0f except STATUS_ERROR is -EIO; total-1 == read_length
   fakes padding; read_length = max(total,9). Ours: single
   try, IDLE returned as success, continued-read off by one.
3. Command completion: zeroflash/write_message core:2124-2372
   completes only on STATUS_OK (STATUS_ERROR = -EIO),
   unsolicited reports dispatched separately, identify report
   completes ROMBOOT_RUN_BOOTLOADER. Ours returned the first
   message whatever its code (could consume HDL_STATUS /
   identify as a command response). Now td_cmd dispatch loop.
4. HDL config: zeroflash config work downloads app first else
   display, re-checks updated fw_status, repeats until neither
   needed; hdl_version = fw_status bits3-6 (0/1->1, 2->2);
   retry only on STATUS_ERROR, max 10, no sleep. Ours: both
   configs once from initial bits, version hard-coded 1,
   retried any failure 10x with msleep(50).
5. hdl_done core:4389-4422: identify(true) + app/boot info,
   GET_TOUCH_REPORT_CONFIG, SET_TOUCH_REPORT_CONFIG normal
   config (length = max_touch_report_config_size,
   FOREACH_ACTIVE_OBJECT index4/class4/x16/y16/xw8/yw8),
   GET_TOUCH_REPORT_CONFIG again, enable_irq. Ours never set
   report config and sent an invented SET_DYNAMIC_CONFIG.
6. Probe reset: tp_power_init -> syna_hw_reset at probe
   (common:2801-2840, core:3149-3161) releases reset
   (physical low 20 ms, high 200 ms) long before HDL. Ours
   held reset asserted from probe through panel prepare.
   Now hw_reset in probe and again in upload (display
   LCD_CTL_RST_OFF/ON equivalent).
7. Identify wait: downstream level-low IRQ re-enters handler
   while ATTN asserted; one marker 00 does not abort HDL.
   Ours failed the whole upload on one read. Now reads until
   identify report or 3 s deadline, mode must be
   MODE_ROMBOOTLOADER (0x04) or no download (zeroflash).
8. IRQ handler: one read_message per IRQ (common
   tp_irq_thread_fn + syna_trigger_reason), level re-fires.
   Ours looped while asserted. Removed probe enable_irq_wake
   (downstream wake only for gesture suspend).
9. Write chunking: chunk_space = wr_chunk-1, usleep 1 ms
   after each chunk when chunked (core:2238-2320). Ours
   msleep(1) before continuations only.
10. cs-gpio: downstream requests cs-gpio tlmm57 (common:
    1733-1741) as display LCD_CTL_CS bookkeeping; GENI
    hardware CS0 drives the pad. Ours had no cs-gpio prop.
    Added to DTS (singular, NOT cs-gpios) + ASIS request.

Already exact, unchanged: SPI mode 3 / bits 8 / 9.6 MHz /
reg 0, irq level-low (0x2008 = ONESHOT|TRIGGER_LOW),
reset physical low=assert high=release 20/200 ms, ROMBOOT
download 14 reserved + unchunked, fw container parse,
app-config 8-byte pad, IRQ disabled during HDL.

Known deliberate mainline adaptations (not electrical
deviations): irq/reset ACTIVE_LOW logical polarity;
vcc_1v8-supply wired to panel vddio L13A (overlay has no
supply props, downstream regulator_get fails, panel rails
power TDDI); touchscreen pinctrl default includes reset
output-low drive8 (overlay default is int only, pin_set_high
= reset poweron output-low is never selected by touch
driver); spi pinctrl has no sleep state (pins stay qup02);
panel follower replaces lcd_trigger/LCD_CTL events.
Display-side LCD_CTL_CS/RST/TP_LOAD_FW sequence itself is in
the display techpack, not in the touch sources read here.

## Validation (local, no push, no full kernel build)

- Object compile only, replayed saved clang command against
  linux-7.2: `synaptics-td4377-spi.o` rc 0, zero warnings.
- DTS cpp+dtc rc 0, only pre-existing unique_unit_address /
  graph warnings; decompiled touchscreen@0 shows cs-gpio
  tlmm57, irq 22 level-low, reset 21, 9.6 MHz.
- Device behaviour unproven until Hamza builds/tests.

## Build / flash (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

Lockscreen photo, slide-up unlock, power wake, vol up/down, then:

```bash
dmesg | grep -i "td4377\|identify\|hdl\|romboot\|download_config\|report_config"
cat /sys/kernel/debug/td4377/status
cat /proc/interrupts | grep td4377
```

Expect: `identify report mode 04 part ...`, `romboot download
ret ... code 01`, `hdl_status ....`, `download_config type 1/2
fw_status ....`, `set_normal_report_config ret 0`,
`touch FW upload ok`, reports > 0 on touch, IRQ count sane.
If marker still 00: status now also logs cs_physical /
reset_physical and every marker line carries
irq_asserted/irq_physical/reset_logical — send full dmesg
td4377 lines + status.
