# M5.55 BT + brightness

Root causes audited whole chain (OnePlusOSS blair bt_wcn3990 exact:
io=L9A xtal=L16A core=L2A pa=L23A smps=S5A 984mV, gpio69 swctrl
input; panel bl_ctrl_dcs 13..4095 normal-max 3320 default 1801,
on-cmd WRCTRLD 0x53=0x24):

1. BT node had no 32.768kHz sleep clock. Binding qcom,wcn3990-bt
   clocks + hci_qca susclk. Added `clocks = <&sleep_clk>`.
2. Manual Plasma apt line omitted bluez/powerdevil/rfkill/
   maliit-keyboard (--no-install-recommends): no bluetooth.service
   daemon, Plasma brightness slider has no powerdevil backend.
3. Panel bl write now re-asserts WRCTRLD 0x2c (BCTRL+DD+BL, as
   sibling ili7807s/TD4377 panels) before WRDISBV 0x51, and logs
   readback 0x52 + ctrl 0x54. Log verdict: readback follows set
   value = DCS accepted; ret<0/readback stuck = DCS/host path.

Helpers verbose: oscaro-bt, oscaro-brightness,
oscaro-fix-bt-brightness (installs daemons, enables BT).

## Test (PC)
git pull
bash scripts/build-and-flash.sh
# log must show: M5.55 BT sleep-clk + brightness readback OK
#                firmware check OK / LP synthetic test OK

## Test (phone, root)
oscaro-fix-bt-brightness
oscaro-bt --scan
oscaro-brightness
oscaro-brightness 30
oscaro-brightness 80
dmesg | grep -iE "ili7807s: bl|hci|qca|crbtfw|crnv" | tail -30
oscaro-session plasma   # slider retest after powerdevil install

Expect: hci0 present, scan finds devices, brightness visibly
30% then 80%, bl readback matches, slider moves brightness.
Unproven until device test.
