# M5.26 test — TD4377 cs-gpio probe failure fix

M5.25 device: probe failed `error -EINVAL: cs gpio`, no
td4377 debugfs. M5.25 added `devm_gpiod_get_optional(dev,
"cs", GPIOD_ASIS)` for downstream cs-gpio tlmm57.

Official structure (oscar overlay-common): gpio57 is muxed
`qup02` in qupv3_se2_spi_active (:428-441) and GENI hardware
CS0 (reg 0) drives the pad. Downstream common driver parses
cs-gpio (common:1733-1741) only as display LCD_CTL_CS
bookkeeping. Mainline pinctrl rejects requesting a pin
already muxed to qup02 as a GPIO (-EINVAL, proven on
device), so the request is removed; DTS cs-gpio prop stays
for downstream parity, never spi cs-gpios. No other change
from M5.25 (display PPS position, TD4377 structure copy).

## Build / flash (Hamza, incremental)

```bash
git pull
bash scripts/build-and-flash.sh
```

## Test

Lockscreen photo (colors), slide-up unlock, power wake,
vol up/down, then:

```bash
dmesg | grep -i "td4377\|identify\|hdl\|romboot\|download_config\|report_config"
cat /sys/kernel/debug/td4377/status
cat /proc/interrupts | grep td4377
```

Expect probe ok (no cs gpio error), `identify report
mode 04`, `touch FW upload ok`, reports > 0 on touch.
