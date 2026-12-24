# M5.24 test — TD4377 identify / IRQ storm

M5.23 device log: fw parse OK (app 102400 cfg 2668 disp 8192),
identify marker `00 00 00 00` (-6), IRQ storm 2727576, reports 0.

Root causes, downstream exact (oplus_touchscreen_v2 TD4377_noflash
synaptics_tcm_core.c + oscar overlay-common synaptics@0):

1. `syna_hw_reset`: reset gpio false, 20 ms, true, **msleep(200)**
   before SPI. Ours read identify immediately after release.
2. ATTN polarity: irq-gpios GPIO_ACTIVE_LOW, logical 1 = asserted
   (physical low; irq_flags_cover 0x2008 = IRQF_TRIGGER_LOW).
   Ours waited while asserted / drained while deasserted — inverted.
3. IRQ enabled during HDL with level-low ATTN + no-op handler =
   storm. Downstream disables IRQ until HDL finished, then
   enable_irq. Ours now same; DTS interrupt LEVEL_LOW.
4. Duplicate upload scheduled at probe + panel_prepared; first ran
   before panel rails. Now panel_prepared only.

Power/CS unchanged (already downstream exact): vcc_1v8 L13A 1.8 V,
reset gpio21 active-low, irq gpio22, CS gpio57 qup02 hardware CS0,
SPI mode 3, 9.6 MHz, reg 0.

## Build / flash (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

Lockscreen photo, slide-up unlock, power wake, vol up/down, then:

```bash
dmesg | grep -i "td4377\|identify"
cat /sys/kernel/debug/td4377/status
cat /proc/interrupts | grep td4377
```

Expect: `first msg code 10`, part name, `touch FW upload ok`,
reports > 0 on touch, IRQ count sane (not millions).
If marker still 00 after 200 ms + correct ATTN wait, fitted IC /
power / CS is next — log irq_asserted/irq_physical in status.
