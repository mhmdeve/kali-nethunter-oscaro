# M5.56 — BT sleep_clk assert fix (build was false-failing)

Hamza build stopped at:

```
ERROR M5.55 BT sleep_clk missing in DTS
```

DTS was correct: `clocks = <&sleep_clk>;` is in the bluetooth
node, 4 lines after `swctrl-gpios` (3-line comment between).
The assert used `grep -A3`, window ended one line early —
same bug class as M5.52 S5A. Fixed: parse whole bluetooth
block with awk, check compatible + swctrl-gpios + clocks.
Audited: no `grep -A/-B/-C` window asserts left in scripts/.

## Test (PC)

```bash
git pull
bash scripts/build-and-flash.sh
```

Build log must show `M5.56 BT sleep_clk assert block-parse OK`,
`M5.55 BT sleep-clk + brightness readback OK`,
`firmware check OK`, `LP synthetic test OK`.

Then phone root (M5.55 test):

```bash
oscaro-fix-bt-brightness
oscaro-bt --scan
oscaro-brightness 30
oscaro-brightness 80
dmesg | grep -iE "ili7807s: bl|hci|qca|crbtfw|crnv" | tail -30
```
